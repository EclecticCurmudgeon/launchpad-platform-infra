import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { APP_CHART_VERSION, applicationDir, buildApplication } from "./render.mjs";

const a = buildApplication({
  app: "orders-service",
  env: "qa",
  acrLoginServer: "launchpadacr.azurecr.io",
  gitopsRepoUrl: "https://github.com/example/launchpad-gitops.git",
});

test("same name, namespace, project and destination as the ApplicationSet", () => {
  assert.equal(a.metadata.name, "orders-service-qa");
  assert.equal(a.metadata.namespace, "argocd");
  assert.equal(a.spec.project, "default");
  assert.deepEqual(a.spec.destination, { server: "https://kubernetes.default.svc", namespace: "orders-service-qa" });
});

test("same chart source: scheme-less registry, chart name, release's chart version", () => {
  const chart = a.spec.sources[0];
  assert.equal(chart.repoURL, "launchpadacr.azurecr.io/helm");
  assert.ok(!chart.repoURL.includes("://"));
  assert.equal(chart.chart, "launchpad-app-chart");
  assert.equal(chart.targetRevision, APP_CHART_VERSION);
});

test("values: the instance's values.yaml, between optional app defaults and overrides", () => {
  const files = a.spec.sources[0].helm.valueFiles;
  assert.deepEqual(files, [
    "$values/applications/orders-service/shared/defaults.yaml",
    "$values/applications/orders-service/qa/values.yaml",
    "$values/applications/orders-service/qa/overrides/values.yaml",
  ]);
  assert.equal(a.spec.sources[0].helm.ignoreMissingValueFiles, true);
  assert.deepEqual(a.spec.sources[1], { repoURL: "https://github.com/example/launchpad-gitops.git", targetRevision: "main", ref: "values" });
});

test("same sync policy, and deleting the folder deletes the workloads", () => {
  assert.deepEqual(a.spec.syncPolicy, { automated: { prune: true, selfHeal: true }, syncOptions: ["CreateNamespace=true"] });
  assert.deepEqual(a.metadata.finalizers, ["resources-finalizer.argocd.argoproj.io"]);
});

test("chart version can be overridden", () => {
  assert.equal(buildApplication({ app: "x", env: "ci", acrLoginServer: "r.io", gitopsRepoUrl: "u", chartVersion: "9.9.9" }).spec.sources[0].targetRevision, "9.9.9");
});

test("applicationDir", () => assert.equal(applicationDir("shop", "ci"), "applications/shop/ci"));

test("the release's chart version equals the cluster's app_chart_version (until G5)", () => {
  const tf = readFileSync(new URL("../../cluster/variables.tf", import.meta.url), "utf8");
  const m = tf.match(/variable "app_chart_version"[\s\S]*?default\s*=\s*"([^"]+)"/);
  assert.equal(m?.[1], APP_CHART_VERSION);
});
