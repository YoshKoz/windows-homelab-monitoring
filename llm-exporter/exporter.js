// Prometheus exporter for the local RTX 5080 and the llama-server router.
// GET /metrics on 127.0.0.1:9401.
import { execFile } from "node:child_process";

const PORT = Number(process.env.EXPORTER_PORT || 9401);
const ROUTER = process.env.LLAMA_ROUTER || "http://127.0.0.1:8028";

const GPU_FIELDS = [
  ["index", null],
  ["name", null],
  ["memory.used", "nvidia_gpu_memory_used_bytes", 1024 * 1024],
  ["memory.total", "nvidia_gpu_memory_total_bytes", 1024 * 1024],
  ["utilization.gpu", "nvidia_gpu_utilization_ratio", 0.01],
  ["utilization.memory", "nvidia_gpu_memory_utilization_ratio", 0.01],
  ["temperature.gpu", "nvidia_gpu_temperature_celsius", 1],
  ["power.draw", "nvidia_gpu_power_draw_watts", 1],
  ["power.limit", "nvidia_gpu_power_limit_watts", 1],
  ["fan.speed", "nvidia_gpu_fan_speed_ratio", 0.01],
  ["clocks.sm", "nvidia_gpu_clock_sm_hertz", 1e6],
  ["clocks.mem", "nvidia_gpu_clock_mem_hertz", 1e6],
  ["pstate", null],
];

function nvidiaSmi() {
  return new Promise((resolve, reject) => {
    execFile(
      "nvidia-smi",
      [`--query-gpu=${GPU_FIELDS.map((f) => f[0]).join(",")}`, "--format=csv,noheader,nounits"],
      { timeout: 8000, windowsHide: true },
      (err, stdout) => (err ? reject(err) : resolve(stdout)),
    );
  });
}

async function getJSON(url, timeout = 3000) {
  const res = await fetch(url, { signal: AbortSignal.timeout(timeout) });
  if (!res.ok) throw new Error(`${url}: HTTP ${res.status}`);
  return res.json();
}

async function getText(url, timeout = 3000) {
  const res = await fetch(url, { signal: AbortSignal.timeout(timeout) });
  if (!res.ok) throw new Error(`${url}: HTTP ${res.status}`);
  return res.text();
}

const esc = (v) => String(v).replace(/\\/g, "\\\\").replace(/"/g, '\\"');

async function gpuMetrics(out) {
  let csv;
  try {
    csv = await nvidiaSmi();
  } catch {
    out.push("nvidia_smi_up 0");
    return;
  }
  out.push("nvidia_smi_up 1");
  const seen = new Set();
  for (const line of csv.trim().split(/\r?\n/).filter(Boolean)) {
    const f = line.split(",").map((s) => s.trim());
    const labels = `gpu="${f[0]}",name="${esc(f[1])}"`;
    out.push(`nvidia_gpu_info{${labels},pstate="${f[12]}"} 1`);
    GPU_FIELDS.forEach(([, metric, scale], i) => {
      const v = Number(f[i]);
      if (!metric || !Number.isFinite(v)) return;
      if (!seen.has(metric)) {
        out.push(`# TYPE ${metric} gauge`);
        seen.add(metric);
      }
      out.push(`${metric}{${labels}} ${v * scale}`);
    });
  }
}

const STATES = ["loaded", "loading", "sleeping", "unloaded"];

async function llamaMetrics(out) {
  let models;
  try {
    models = (await getJSON(`${ROUTER}/models`)).data || [];
  } catch {
    out.push("llamacpp_router_up 0");
    return;
  }
  out.push("llamacpp_router_up 1");
  out.push("# TYPE llamacpp_model_state gauge");
  const active = [];
  for (const m of models) {
    const state = (m.status && m.status.value) || "unknown";
    for (const s of STATES) {
      out.push(`llamacpp_model_state{model="${esc(m.id)}",state="${s}"} ${state === s ? 1 : 0}`);
    }
    const args = (m.status && m.status.args) || [];
    const i = args.indexOf("--port");
    if (state !== "unloaded" && i >= 0) active.push({ id: m.id, port: args[i + 1] });
  }

  // Scrape model servers directly on their own port: going through the router
  // with ?model= would autoload an unloaded model.
  const typed = new Set();
  for (const { id, port } of active) {
    let text;
    try {
      text = await getText(`http://127.0.0.1:${port}/metrics`);
    } catch {
      out.push(`llamacpp_model_metrics_up{model="${esc(id)}"} 0`);
      continue;
    }
    out.push(`llamacpp_model_metrics_up{model="${esc(id)}"} 1`);
    for (const line of text.split(/\r?\n/)) {
      if (!line) continue;
      if (line.startsWith("#")) {
        if (!typed.has(line)) out.push(line);
        typed.add(line);
        continue;
      }
      const m = line.match(/^([a-zA-Z_:][\w:]*)(\{[^}]*\})?\s+(.+)$/);
      if (!m) continue;
      const inner = m[2] ? m[2].slice(1, -1) : "";
      out.push(`${m[1]}{model="${esc(id)}"${inner ? "," + inner : ""}} ${m[3]}`);
    }
  }
}

Bun.serve({
  hostname: "127.0.0.1",
  port: PORT,
  async fetch(req) {
    if (new URL(req.url).pathname !== "/metrics") return new Response("see /metrics\n", { status: 404 });
    const gpu = [];
    const llama = [];
    await Promise.all([gpuMetrics(gpu), llamaMetrics(llama)]);
    const body = [...gpu, ...llama].join("\n") + "\n";
    return new Response(body, { headers: { "content-type": "text/plain; version=0.0.4" } });
  },
});
