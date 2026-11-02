// Per-environment Kubernetes settings (Phase 8 item 8.9):
// <app>-infra/environments/<env>.k8s.yaml, validated here and merged into
// the environment's chart values. Caps fit the POC cluster (2 small nodes).
// Invalid settings throw an Error whose message is shown to the user as is.

export const CAPS = { replicas: 3, cpuMilli: 1000, memoryMi: 1024 };

/** Environment variable names the platform sets; settings can't override them. */
const RESERVED_ENV = /^(AZURE_|STORAGE_BLOB_ENDPOINT$|KEYVAULT_URI$|SQL_|SERVICEBUS_|REDIS_|ASPNETCORE_URLS$)/;

/** Health checks every template app gets unless its settings say otherwise (decision E2). */
export const DEFAULT_PROBES = {
  readiness: { path: "/healthz" },
  liveness: { path: "/healthz" },
};

const fail = (msg) => {
  throw new Error(`Kubernetes settings: ${msg}`);
};
const isObj = (v) => v !== null && typeof v === "object" && !Array.isArray(v);
const onlyKeys = (obj, allowed, where) => {
  for (const k of Object.keys(obj)) if (!allowed.includes(k)) fail(`unknown setting "${where}${k}" (allowed: ${allowed.join(", ")})`);
};
const intIn = (v, lo, hi, where) => {
  if (!Number.isInteger(v) || v < lo || v > hi) fail(`${where} must be a whole number from ${lo} to ${hi} (got ${JSON.stringify(v)})`);
  return v;
};

/** "250m" / "0.5" / "1" -> millicores. */
export function cpuMilli(q, where) {
  const s = String(q);
  const m = /^(\d+)m$/.exec(s);
  if (m) return Number(m[1]);
  if (/^\d+(\.\d+)?$/.test(s)) return Math.round(Number(s) * 1000);
  return fail(`${where} must be like "250m" or "0.5" (got ${JSON.stringify(q)})`);
}

/** "512Mi" / "1Gi" -> MiB. */
export function memoryMi(q, where) {
  const m = /^(\d+)(Mi|Gi)$/.exec(String(q));
  if (!m) return fail(`${where} must be like "256Mi" or "1Gi" (got ${JSON.stringify(q)})`);
  return Number(m[1]) * (m[2] === "Gi" ? 1024 : 1);
}

function checkResources(r) {
  if (!isObj(r)) fail("resources must be { requests: {cpu, memory}, limits: {cpu, memory} }");
  onlyKeys(r, ["requests", "limits"], "resources.");
  const out = {};
  for (const part of ["requests", "limits"]) {
    const p = r[part];
    if (p === undefined) continue;
    if (!isObj(p)) fail(`resources.${part} must be { cpu, memory }`);
    onlyKeys(p, ["cpu", "memory"], `resources.${part}.`);
    out[part] = {};
    if (p.cpu !== undefined) {
      if (cpuMilli(p.cpu, `resources.${part}.cpu`) > CAPS.cpuMilli) fail(`resources.${part}.cpu is at most 1 CPU on this cluster`);
      out[part].cpu = String(p.cpu);
    }
    if (p.memory !== undefined) {
      if (memoryMi(p.memory, `resources.${part}.memory`) > CAPS.memoryMi) fail(`resources.${part}.memory is at most 1Gi on this cluster`);
      out[part].memory = String(p.memory);
    }
  }
  for (const k of ["cpu", "memory"]) {
    const req = out.requests?.[k];
    const lim = out.limits?.[k];
    if (req && lim) {
      const conv = k === "cpu" ? cpuMilli : memoryMi;
      if (conv(req, k) > conv(lim, k)) fail(`resources.requests.${k} (${req}) is more than resources.limits.${k} (${lim})`);
    }
  }
  return out;
}

const PROBE_KEYS = ["enabled", "path", "port", "initialDelaySeconds", "periodSeconds", "timeoutSeconds", "failureThreshold"];

function checkProbes(p) {
  if (!isObj(p)) fail("probes must be { readiness, liveness, startup }");
  onlyKeys(p, ["readiness", "liveness", "startup"], "probes.");
  const out = {};
  for (const [kind, v] of Object.entries(p)) {
    if (!isObj(v)) fail(`probes.${kind} must be an object, e.g. { path: /healthz } or { enabled: false }`);
    onlyKeys(v, PROBE_KEYS, `probes.${kind}.`);
    if (v.enabled === false) {
      out[kind] = { enabled: false };
      continue;
    }
    const q = {};
    if (v.path !== undefined) {
      if (typeof v.path !== "string" || !/^\/[\w\-./]*$/.test(v.path)) fail(`probes.${kind}.path must be a URL path like /healthz`);
      q.path = v.path;
    }
    if (v.port !== undefined) q.port = intIn(v.port, 1, 65535, `probes.${kind}.port`);
    if (v.initialDelaySeconds !== undefined) q.initialDelaySeconds = intIn(v.initialDelaySeconds, 0, 600, `probes.${kind}.initialDelaySeconds`);
    if (v.periodSeconds !== undefined) q.periodSeconds = intIn(v.periodSeconds, 1, 300, `probes.${kind}.periodSeconds`);
    if (v.timeoutSeconds !== undefined) q.timeoutSeconds = intIn(v.timeoutSeconds, 1, 60, `probes.${kind}.timeoutSeconds`);
    if (v.failureThreshold !== undefined) q.failureThreshold = intIn(v.failureThreshold, 1, 60, `probes.${kind}.failureThreshold`);
    out[kind] = q;
  }
  return out;
}

function checkAutoscaling(a) {
  if (!isObj(a)) fail("autoscaling must be { enabled, minReplicas, maxReplicas, cpuPercent }");
  onlyKeys(a, ["enabled", "minReplicas", "maxReplicas", "cpuPercent"], "autoscaling.");
  if (typeof a.enabled !== "boolean") fail("autoscaling.enabled must be true or false");
  const min = a.minReplicas === undefined ? 1 : intIn(a.minReplicas, 1, CAPS.replicas, "autoscaling.minReplicas");
  const max = a.maxReplicas === undefined ? 2 : intIn(a.maxReplicas, 1, CAPS.replicas, "autoscaling.maxReplicas");
  if (min > max) fail(`autoscaling.minReplicas (${min}) is more than maxReplicas (${max})`);
  const cpu = a.cpuPercent === undefined ? 70 : intIn(a.cpuPercent, 10, 95, "autoscaling.cpuPercent");
  return { enabled: a.enabled, minReplicas: min, maxReplicas: max, cpuPercent: cpu };
}

function checkEnv(e) {
  if (!Array.isArray(e)) fail("env must be a list of { name, value }");
  if (e.length > 30) fail("env has more than 30 entries");
  const seen = new Set();
  return e.map((x, i) => {
    if (!isObj(x)) fail(`env[${i}] must be { name, value }`);
    onlyKeys(x, ["name", "value"], `env[${i}].`);
    if (typeof x.name !== "string" || !/^[A-Za-z_][A-Za-z0-9_]*$/.test(x.name)) fail(`env[${i}].name must be letters, digits and _ (got ${JSON.stringify(x.name)})`);
    if (RESERVED_ENV.test(x.name)) fail(`env ${x.name} is set by the platform and can't be overridden`);
    if (seen.has(x.name)) fail(`env ${x.name} is listed twice`);
    seen.add(x.name);
    if (x.value === undefined || x.value === null || isObj(x.value) || Array.isArray(x.value)) fail(`env ${x.name} needs a plain value`);
    return { name: x.name, value: String(x.value) };
  });
}

/** Validates settings (parsed YAML, or undefined/null for none) and returns the normalized form. */
export function validateSettings(raw) {
  if (raw === undefined || raw === null) return {};
  if (!isObj(raw)) fail("the file must be a YAML mapping (replicas, resources, probes, autoscaling, env)");
  onlyKeys(raw, ["replicas", "resources", "probes", "autoscaling", "env"], "");
  const s = {};
  if (raw.replicas !== undefined) s.replicas = intIn(raw.replicas, 1, CAPS.replicas, "replicas");
  if (raw.resources !== undefined) s.resources = checkResources(raw.resources);
  if (raw.probes !== undefined) s.probes = checkProbes(raw.probes);
  if (raw.autoscaling !== undefined) s.autoscaling = checkAutoscaling(raw.autoscaling);
  if (raw.env !== undefined) s.env = checkEnv(raw.env);
  return s;
}

/** Settings merged onto a chart component (resources env first, then the settings' env). */
export function applySettings(component, settings) {
  const c = { ...component };
  if (settings.replicas !== undefined) c.replicas = settings.replicas;
  if (settings.resources) c.resources = settings.resources;
  c.probes = { ...DEFAULT_PROBES, ...(settings.probes ?? {}) };
  if (settings.autoscaling) c.autoscaling = settings.autoscaling;
  if (settings.env?.length) c.env = [...(c.env ?? []), ...settings.env];
  return c;
}
