#!/usr/bin/env node
// application-cli: writes one instance's application.yaml (evolution Phase 4),
// for instances that already have values.yaml (backfill, promote to a new
// instance folder). See docs/archive/evolution/08-phase4-plan.md.
//
//   node application-cli.mjs --app shop --env qa \
//     --acr-login-server <acr>.azurecr.io \
//     --gitops-repo-url https://github.com/<owner>/launchpad-gitops.git \
//     --out applications/shop/qa/application.yaml [--chart-version 0.4.0]
import { mkdirSync, writeFileSync } from "node:fs";
import { dirname } from "node:path";
import { parseArgs } from "node:util";
import * as yaml from "js-yaml";
import { buildApplication } from "./render.mjs";

const required = ["app", "env", "acr-login-server", "gitops-repo-url", "out"];
const { values: a } = parseArgs({ options: Object.fromEntries([...required, "chart-version"].map((k) => [k, { type: "string" }])) });
const missing = required.filter((k) => !a[k]);
if (missing.length) {
  console.error(`application-cli: missing --${missing.join(", --")}`);
  process.exit(2);
}
const application = buildApplication({
  app: a.app,
  env: a.env,
  acrLoginServer: a["acr-login-server"],
  gitopsRepoUrl: a["gitops-repo-url"],
  ...(a["chart-version"] ? { chartVersion: a["chart-version"] } : {}),
});
mkdirSync(dirname(a.out), { recursive: true });
writeFileSync(a.out, yaml.dump(application, { noRefs: true, lineWidth: 120 }));
console.log(`application-cli: wrote ${a.out}`);
