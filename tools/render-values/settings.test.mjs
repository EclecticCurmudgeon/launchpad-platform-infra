import { test } from "node:test";
import assert from "node:assert/strict";
import { buildChartValues, buildInstanceMetadata, flattenTerraformOutputs } from "./render.mjs";
import { validateSettings } from "./settings.mjs";

const tf = flattenTerraformOutputs({ identity_client_id: { value: "id" }, keyvault_name: { value: "kv" } });
const base = {
  descriptor: { app: "orders-service", resources: ["keyvault"], port: 8080 },
  env: "qa",
  tf,
  acrLoginServer: "acr.azurecr.io",
  imageTag: "abc",
  tenantId: "t",
  baseDomain: "launchpad.grot.io",
};

test("no settings: one replica, default /healthz readiness and liveness probes", () => {
  const c = buildChartValues(base).components[0];
  assert.equal(c.replicas, 1);
  assert.deepEqual(c.probes, { readiness: { path: "/healthz" }, liveness: { path: "/healthz" } });
  assert.equal(c.autoscaling, undefined);
});

test("settings are merged: replicas, resources, probe override and disable, autoscaling, env", () => {
  const c = buildChartValues({
    ...base,
    settings: {
      replicas: 2,
      resources: { requests: { cpu: "100m", memory: "128Mi" }, limits: { cpu: "500m", memory: "512Mi" } },
      probes: { liveness: { path: "/live", initialDelaySeconds: 30 }, readiness: { enabled: false } },
      autoscaling: { enabled: true, maxReplicas: 3 },
      env: [{ name: "FEATURE_X", value: "on" }],
    },
  }).components[0];
  assert.equal(c.replicas, 2);
  assert.equal(c.resources.limits.memory, "512Mi");
  assert.deepEqual(c.probes, { readiness: { enabled: false }, liveness: { path: "/live", initialDelaySeconds: 30 } });
  assert.deepEqual(c.autoscaling, { enabled: true, minReplicas: 1, maxReplicas: 3, cpuPercent: 70 });
  assert.deepEqual(c.env.at(-1), { name: "FEATURE_X", value: "on" });
});

test("settings outside the cluster's caps or unknown are refused with a clear message", () => {
  assert.throws(() => validateSettings({ replicas: 5 }), /replicas must be a whole number from 1 to 3/);
  assert.throws(() => validateSettings({ resources: { limits: { memory: "2Gi" } } }), /at most 1Gi/);
  assert.throws(() => validateSettings({ resources: { limits: { cpu: "2" } } }), /at most 1 CPU/);
  assert.throws(() => validateSettings({ resources: { requests: { cpu: "600m" }, limits: { cpu: "500m" } } }), /more than resources.limits.cpu/);
  assert.throws(() => validateSettings({ autoscaling: { enabled: true, maxReplicas: 10 } }), /maxReplicas must be a whole number from 1 to 3/);
  assert.throws(() => validateSettings({ privileged: true }), /unknown setting "privileged"/);
  assert.throws(() => validateSettings({ env: [{ name: "KEYVAULT_URI", value: "x" }] }), /set by the platform/);
  assert.throws(() => validateSettings({ probes: { liveness: { path: "healthz" } } }), /URL path/);
});

test("named secrets become files next to the platform placeholder, and need keyvault", () => {
  const d = { ...base.descriptor, secrets: ["stripe-api-key"] };
  const v = buildChartValues({ ...base, descriptor: d });
  assert.deepEqual(v.secretProviderClass.secrets, [{ objectName: "db-connection-string" }, { objectName: "stripe-api-key" }]);
  assert.deepEqual(buildInstanceMetadata({ descriptor: d, env: "qa", tf }).secrets, ["stripe-api-key"]);
  assert.throws(() => buildChartValues({ ...base, descriptor: { ...d, resources: [] } }), /add keyvault/);
  assert.throws(() => buildChartValues({ ...base, descriptor: { ...d, secrets: ["Bad_Name"] } }), /isn't a valid name/);
});
