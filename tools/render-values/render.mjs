// Pure rendering for one app environment: descriptor + Terraform outputs +
// image -> the shared chart's values (chart/values.yaml schema) and the
// instance metadata. No I/O here, so it's unit-tested directly.
// Moved from launchpad-platform-api/src/gitops/renderer.ts (Phase 3).

import { applySettings, validateSettings } from "./settings.mjs";

/** Names an app may give its own Key Vault secrets (descriptor.yaml `secrets`). */
export const SECRET_NAME = /^[a-z0-9][a-z0-9-]{0,62}$/;

/** The secrets an environment's vault holds and its pods get as files: the
 *  platform's placeholder plus the app's named secrets (Phase 8 item 8.3). */
export function secretNames(descriptor) {
  const named = descriptor.secrets ?? [];
  for (const n of named) {
    if (typeof n !== "string" || !SECRET_NAME.test(n)) {
      throw new Error(`descriptor.yaml secrets: "${n}" isn't a valid name (lowercase letters, digits, hyphens; up to 63)`);
    }
  }
  if (named.length && !descriptor.resources.includes("keyvault")) {
    throw new Error("descriptor.yaml lists secrets but not the keyvault resource; add keyvault");
  }
  return [...new Set(["db-connection-string", ...named])];
}

/** Name of an app's source repo; the image is pushed under the same name. */
export const sourceRepoName = (app) => `${app}-src`;

/** An environment instance's name: namespace, ArgoCD Application, Helm release. */
export const instanceName = (app, env) => `${app}-${env}`;

/** Flattens `terraform output -json` ({name: {value}}) to {name: value}. */
export function flattenTerraformOutputs(raw) {
  return Object.fromEntries(Object.entries(raw).map(([k, v]) => [k, v?.value ?? null]));
}

/**
 * Connection settings the app reads from its environment, one group per
 * resource type the environment has. Endpoints only, never secrets: every
 * resource is reached passwordless as the environment's managed identity
 * (AZURE_CLIENT_ID etc. are injected by the AKS workload identity webhook).
 */
export function resourceEnv(tf) {
  const env = [];
  const add = (name, value) => value != null && value !== "" && env.push({ name, value: String(value) });
  add("STORAGE_BLOB_ENDPOINT", tf.storage_primary_blob_endpoint);
  add("KEYVAULT_URI", tf.keyvault_uri);
  add("SQL_SERVER", tf.sql_server_fqdn);
  add("SQL_DATABASE", tf.sql_database_name);
  add("SERVICEBUS_NAMESPACE", tf.servicebus_namespace_fqdn);
  add("SERVICEBUS_QUEUE", tf.servicebus_queue_name);
  add("REDIS_HOST", tf.redis_hostname);
  add("REDIS_PORT", tf.redis_port);
  return env;
}

/**
 * @param {object} p
 * @param {{app: string, resources: string[], port?: number}} p.descriptor
 * @param {string} p.env
 * @param {Record<string, any>} p.tf  flattened Terraform outputs
 * @param {string} p.acrLoginServer
 * @param {string} p.imageTag
 * @param {string} p.tenantId
 * @param {string} p.baseDomain  e.g. launchpad.grot.io
 * @param {object} [p.settings]  parsed environments/<env>.k8s.yaml (validated here)
 */
export function buildChartValues({ descriptor, env, tf, acrLoginServer, imageTag, tenantId, baseDomain, settings }) {
  const name = instanceName(descriptor.app, env);
  const k8s = validateSettings(settings);
  const secrets = secretNames(descriptor); // validates names, and that keyvault is declared
  const needsKeyVault = descriptor.resources.includes("keyvault");
  const spcName = needsKeyVault ? `${name}-secrets` : undefined;

  return {
    components: [
      applySettings(
        {
          name: "web",
          image: { repository: `${acrLoginServer}/${sourceRepoName(descriptor.app)}`, tag: imageTag },
          port: descriptor.port ?? 8080,
          replicas: 1,
          env: resourceEnv(tf),
          ...(spcName ? { secretProviderClassName: spcName, secretMountPath: "/mnt/secrets" } : {}),
        },
        k8s,
      ),
    ],
    workloadIdentity: { clientId: tf.identity_client_id },
    secretProviderClass: needsKeyVault
      ? {
          enabled: true,
          name: spcName,
          keyvaultName: tf.keyvault_name,
          tenantId,
          // Each becomes a file /mnt/secrets/<name> in the pods; the vault
          // gets a placeholder for each (modules/keyvault), values are set
          // with set_secret.
          secrets: secrets.map((objectName) => ({ objectName })),
        }
      : { enabled: false },
    ingress: { enabled: true, host: `${name}.${baseDomain}` },
    extraManifests: [],
  };
}

/** What launchpad-gitops/applications/<app>/<env>/instance.yaml records. */
export function buildInstanceMetadata({ descriptor, env, tf }) {
  return {
    app: descriptor.app,
    env,
    resources: descriptor.resources,
    ...(descriptor.secrets?.length ? { secrets: [...descriptor.secrets] } : {}),
    namespace: tf.namespace ?? instanceName(descriptor.app, env),
  };
}

// --- App-of-Apps (evolution Phase 4, docs/archive/evolution/08-phase4-plan.md) ---

/** launchpad-app-chart version this platform release deploys. Keep equal to
 *  cluster/variables.tf app_chart_version (it is the version new instances get, and what platform-api reports). */
export const APP_CHART_VERSION = "0.4.0";

/** Where an instance's files live in launchpad-gitops after Phase 4. */
export const applicationDir = (app, env) => `applications/${app}/${env}`;

/**
 * The ArgoCD Application for one instance, as launchpad-gitops
 * applications/<app>/<env>/application.yaml. Mirrors the ApplicationSet's
 * template in cluster/argocd.tf field by field (so moving to the root app
 * changes nothing a pod can see), plus optional app-wide and per-instance
 * values files.
 */
export function buildApplication({ app, env, acrLoginServer, gitopsRepoUrl, chartVersion = APP_CHART_VERSION }) {
  const name = instanceName(app, env);
  const dir = applicationDir(app, env);
  return {
    apiVersion: "argoproj.io/v1alpha1",
    kind: "Application",
    metadata: {
      name,
      namespace: "argocd",
      labels: { "app.kubernetes.io/part-of": "launchpad", "app.kubernetes.io/name": app, "app.kubernetes.io/instance": name },
      // Deleting the instance folder deletes the workloads (as the
      // ApplicationSet does); the root app itself has no finalizer.
      finalizers: ["resources-finalizer.argocd.argoproj.io"],
    },
    spec: {
      project: "default",
      sources: [
        {
          // Scheme-less on purpose (OCI mode in ArgoCD 2.x; see cluster/argocd.tf).
          repoURL: `${acrLoginServer}/helm`,
          chart: "launchpad-app-chart",
          targetRevision: chartVersion,
          helm: {
            valueFiles: [
              `$values/applications/${app}/shared/defaults.yaml`,
              `$values/${dir}/values.yaml`,
              `$values/${dir}/overrides/values.yaml`,
            ],
            ignoreMissingValueFiles: true,
          },
        },
        { repoURL: gitopsRepoUrl, targetRevision: "main", ref: "values" },
      ],
      destination: { server: "https://kubernetes.default.svc", namespace: name },
      syncPolicy: { automated: { prune: true, selfHeal: true }, syncOptions: ["CreateNamespace=true"] },
    },
  };
}
