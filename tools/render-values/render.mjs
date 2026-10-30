// Pure rendering for one app environment: descriptor + Terraform outputs +
// image -> the shared chart's values (chart/values.yaml schema) and the
// instance metadata. No I/O here, so it's unit-tested directly.
// Moved from launchpad-platform-api/src/gitops/renderer.ts (Phase 3).

/** Name of an app's source repo; the image is pushed under the same name. */
export const sourceRepoName = (app) => `${app}-src`;

/** An environment instance's name: namespace, ArgoCD Application, Helm release. */
export const instanceName = (app, env) => `${app}-${env}`;

/** Flattens `terraform output -json` ({name: {value}}) to {name: value}. */
export function flattenTerraformOutputs(raw) {
  return Object.fromEntries(Object.entries(raw).map(([k, v]) => [k, v?.value ?? null]));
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
 */
export function buildChartValues({ descriptor, env, tf, acrLoginServer, imageTag, tenantId, baseDomain }) {
  const name = instanceName(descriptor.app, env);
  const needsKeyVault = descriptor.resources.includes("keyvault");
  const spcName = needsKeyVault ? `${name}-secrets` : undefined;

  return {
    components: [
      {
        name: "web",
        image: { repository: `${acrLoginServer}/${sourceRepoName(descriptor.app)}`, tag: imageTag },
        port: descriptor.port ?? 8080,
        replicas: 1,
        ...(spcName ? { secretProviderClassName: spcName, secretMountPath: "/mnt/secrets" } : {}),
      },
    ],
    workloadIdentity: { clientId: tf.identity_client_id },
    secretProviderClass: needsKeyVault
      ? {
          enabled: true,
          name: spcName,
          keyvaultName: tf.keyvault_name,
          tenantId,
          // MVP: one conventionally named secret (created as a placeholder by
          // modules/keyvault). A descriptor schema for named secrets is backlog.
          secrets: [{ objectName: "db-connection-string" }],
        }
      : { enabled: false },
    ingress: { enabled: true, host: `${name}.${baseDomain}` },
    extraManifests: [],
  };
}

/** What launchpad-gitops/manifests/<app>/<env>/instance.yaml records. */
export function buildInstanceMetadata({ descriptor, env, tf }) {
  return {
    app: descriptor.app,
    env,
    resources: descriptor.resources,
    namespace: tf.namespace ?? instanceName(descriptor.app, env),
  };
}
