#!/usr/bin/env node
// render-values: writes <out-dir>/values.yaml and <out-dir>/instance.yaml
//
//   node cli.mjs --app orders-service --env ci \
//     --descriptor descriptor.yaml --tf-outputs tf-outputs.json \
//     --acr-login-server launchpadacrxxxx.azurecr.io --image-tag <sha> \
//     --tenant-id <guid> --base-domain launchpad.grot.io --out-dir out/
//
// App-of-Apps dual write (evolution Phase 4): with --application-out-dir and
// --gitops-repo-url it also writes values.yaml and instance.yaml there
// (gitops/applications/<app>/<env>), and application.yaml **only if it
// doesn't exist yet**, so hand edits to an instance's Application survive.
// --chart-version overrides the release's chart version for a new file.
import { existsSync, readFileSync, writeFileSync, mkdirSync } from "node:fs";
import { join } from "node:path";
import { parseArgs } from "node:util";
import * as yaml from "js-yaml";
import { buildApplication, buildChartValues, buildInstanceMetadata, flattenTerraformOutputs } from "./render.mjs";

const required = ["app", "env", "descriptor", "tf-outputs", "acr-login-server", "image-tag", "tenant-id", "base-domain", "out-dir"];
// --settings: environments/<env>.k8s.yaml (optional; a missing file = none).
const optional = ["settings", "application-out-dir", "gitops-repo-url", "chart-version"];
const { values: a } = parseArgs({ options: Object.fromEntries([...required, ...optional].map((k) => [k, { type: "string" }])) });
if (a["application-out-dir"] && !a["gitops-repo-url"]) {
  console.error("render-values: --application-out-dir needs --gitops-repo-url");
  process.exit(2);
}
const missing = required.filter((k) => !a[k]);
if (missing.length) {
  console.error(`render-values: missing --${missing.join(", --")}`);
  process.exit(2);
}

const descriptor = yaml.load(readFileSync(a.descriptor, "utf8"));
if (descriptor?.app !== a.app) {
  console.error(`render-values: descriptor app "${descriptor?.app}" doesn't match --app "${a.app}"`);
  process.exit(2);
}
descriptor.resources ??= [];
const tf = flattenTerraformOutputs(JSON.parse(readFileSync(a["tf-outputs"], "utf8")));

const settings = a.settings && existsSync(a.settings) ? yaml.load(readFileSync(a.settings, "utf8")) : undefined;

let values;
try {
  values = buildChartValues({
    descriptor,
    env: a.env,
    tf,
    acrLoginServer: a["acr-login-server"],
    imageTag: a["image-tag"],
    tenantId: a["tenant-id"],
    baseDomain: a["base-domain"],
    settings,
  });
} catch (err) {
  // Shown on the workflow run (and in the portal's job view) as is.
  console.error(`::error::${err.message}`);
  process.exit(1);
}
const instance = buildInstanceMetadata({ descriptor, env: a.env, tf });

mkdirSync(a["out-dir"], { recursive: true });
writeFileSync(join(a["out-dir"], "values.yaml"), yaml.dump(values, { noRefs: true, lineWidth: 100 }));
writeFileSync(join(a["out-dir"], "instance.yaml"), yaml.dump(instance, { noRefs: true }));
console.log(`render-values: wrote ${a["out-dir"]}/values.yaml and instance.yaml for ${a.app}-${a.env}`);

if (a["application-out-dir"]) {
  const dir = a["application-out-dir"];
  const application = buildApplication({
    app: a.app,
    env: a.env,
    acrLoginServer: a["acr-login-server"],
    gitopsRepoUrl: a["gitops-repo-url"],
    ...(a["chart-version"] ? { chartVersion: a["chart-version"] } : {}),
  });
  mkdirSync(dir, { recursive: true });
  writeFileSync(join(dir, "values.yaml"), yaml.dump(values, { noRefs: true, lineWidth: 100 }));
  writeFileSync(join(dir, "instance.yaml"), yaml.dump(instance, { noRefs: true }));
  const appFile = join(dir, "application.yaml");
  const created = !existsSync(appFile);
  if (created) writeFileSync(appFile, yaml.dump(application, { noRefs: true, lineWidth: 120 }));
  console.log(`render-values: wrote ${dir}/values.yaml and instance.yaml; application.yaml ${created ? "created" : "kept (exists)"}`);
}
