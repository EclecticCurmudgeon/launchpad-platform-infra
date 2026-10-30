import { test } from "node:test";
import assert from "node:assert/strict";
import { buildChartValues, buildInstanceMetadata, flattenTerraformOutputs, instanceName, resourceEnv } from "./render.mjs";

const tf = flattenTerraformOutputs({
  namespace: { value: "orders-service-ci" },
  identity_client_id: { value: "00000000-0000-0000-0000-000000000000" },
  keyvault_name: { value: "orders-ci-kv-abc123" },
  storage_account_name: { value: null },
});
const base = {
  descriptor: { app: "orders-service", resources: ["keyvault"], port: 8080 },
  env: "ci",
  tf,
  acrLoginServer: "launchpadacr.azurecr.io",
  imageTag: "7fe178a",
  tenantId: "tenant",
  baseDomain: "launchpad.grot.io",
};

test("image is the source repo name, which build-push pushes", () => {
  const v = buildChartValues(base);
  assert.equal(v.components[0].image.repository, "launchpadacr.azurecr.io/orders-service-src");
  assert.equal(v.components[0].image.tag, "7fe178a");
});

test("each environment gets its own hostname and names", () => {
  assert.equal(instanceName("orders-service", "qa"), "orders-service-qa");
  assert.equal(buildChartValues(base).ingress.host, "orders-service-ci.launchpad.grot.io");
  assert.equal(buildChartValues({ ...base, env: "qa" }).ingress.host, "orders-service-qa.launchpad.grot.io");
  assert.equal(buildChartValues(base).secretProviderClass.name, "orders-service-ci-secrets");
});

test("keyvault wires the CSI mount; no keyvault means no SecretProviderClass", () => {
  const v = buildChartValues(base);
  assert.equal(v.secretProviderClass.keyvaultName, "orders-ci-kv-abc123");
  assert.equal(v.components[0].secretProviderClassName, "orders-service-ci-secrets");
  const none = buildChartValues({ ...base, descriptor: { app: "orders-service", resources: [] } });
  assert.deepEqual(none.secretProviderClass, { enabled: false });
  assert.equal(none.components[0].secretProviderClassName, undefined);
  assert.equal(none.components[0].port, 8080);
});

test("instance metadata records app, env, resources and namespace", () => {
  assert.deepEqual(buildInstanceMetadata(base), {
    app: "orders-service",
    env: "ci",
    resources: ["keyvault"],
    namespace: "orders-service-ci",
  });
});

test("each resource type adds its endpoint settings, and nothing else", () => {
  const all = flattenTerraformOutputs({
    sql_server_fqdn: { value: "x-sql-abc.database.windows.net" },
    sql_database_name: { value: "app" },
    servicebus_namespace_fqdn: { value: "x-sb-abc.servicebus.windows.net" },
    servicebus_queue_name: { value: "default" },
    redis_hostname: { value: "x-redis-abc.eastus.redis.azure.net" },
    redis_port: { value: 10000 },
    keyvault_uri: { value: null },
    storage_primary_blob_endpoint: { value: null },
  });
  assert.deepEqual(resourceEnv(all), [
    { name: "SQL_SERVER", value: "x-sql-abc.database.windows.net" },
    { name: "SQL_DATABASE", value: "app" },
    { name: "SERVICEBUS_NAMESPACE", value: "x-sb-abc.servicebus.windows.net" },
    { name: "SERVICEBUS_QUEUE", value: "default" },
    { name: "REDIS_HOST", value: "x-redis-abc.eastus.redis.azure.net" },
    { name: "REDIS_PORT", value: "10000" },
  ]);
  assert.deepEqual(resourceEnv(flattenTerraformOutputs({})), []);
  assert.deepEqual(buildChartValues({ ...base, tf: all }).components[0].env.map((e) => e.name).slice(0, 2), ["SQL_SERVER", "SQL_DATABASE"]);
});
