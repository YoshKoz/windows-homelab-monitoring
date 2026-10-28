# windows-homelab-monitoring

Prometheus + Grafana monitoring for my Windows 11 workstation, which doubles as a local LLM server on an RTX 5080. Everything runs natively (no Docker), started by Task Scheduler and bound to 127.0.0.1.

## What it watches

| Source | Exporter | Port |
|---|---|---|
| Windows host: CPU, memory, disks, processes, GPU engines | windows_exporter (service) | 9182 |
| Disk health (SMART) | `smart-exporter.ps1` -> textfile collector | via 9182 |
| NVIDIA GPU: power, clocks, fan, temperature, VRAM | `llm-exporter/exporter.js` (nvidia-smi) | 9401 |
| llama.cpp router: loaded model, tokens/s, requests | `llm-exporter/exporter.js` | 9401 |
| Prometheus and Grafana themselves | built in | 9090 / 3000 |

## Layout

| Path | Purpose |
|---|---|
| `prometheus/prometheus.yml` | Scrape jobs |
| `prometheus/alerts.yml` | Alert and recording rules (host, storage, GPU/LLM, stack health) |
| `grafana/provisioning/` | File-provisioned Prometheus datasource and dashboard folder |
| `grafana/dashboards/` | Dashboards, including `system-overview` and `llm-gpu` |
| `build-dashboard.ps1` | Generates `system-overview.json` from code instead of hand-editing JSON |
| `llm-exporter/exporter.js` | Custom Bun exporter for the GPU and llama-server |
| `smart-exporter.ps1` | Writes SMART attributes as Prometheus textfile metrics |

## LLM exporter

llama-server runs in router mode: one front process on :8028 that starts a child server per model on demand. The router only serves `/metrics` per model (`?model=`), and asking for an unloaded model loads it into VRAM. So the exporter:

1. reads `/models` from the router,
2. takes the `--port` of every model that is loaded or sleeping,
3. scrapes that child's `/metrics` directly and adds a `model` label,
4. adds GPU gauges from `nvidia-smi --query-gpu`.

Child servers need `metrics = true` in the `[*]` section of the router's `models.ini`.

## Running it

- Prometheus: `prometheus.exe --config.file=prometheus/prometheus.yml --web.enable-lifecycle --web.listen-address=127.0.0.1:9090`
- Grafana: point `[paths] provisioning` in `custom.ini` at `grafana/provisioning`.
- Exporter: `bun llm-exporter/exporter.js` (env `EXPORTER_PORT`, `LLAMA_ROUTER`).
- Reload Prometheus after a config change: `promtool check config prometheus/prometheus.yml`, then `POST /-/reload`.

The file paths inside the configs (`C:/Tools/native-stack/...`) match my machine; adjust them for yours.
