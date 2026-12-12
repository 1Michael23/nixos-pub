# Observability on proxmox

VictoriaLogs (`:9428`, logs + syslog `:5514`) + VictoriaMetrics (`:8428`) +
Grafana (`:3000`) on this VM (10.30.0.23, tailnet `proxmox`, 100.87.46.109).
Data: `/var/lib` (local disk, never NAS). Config: `modules/system/observability/`.

## Sources

| Source           | IP          | Sends                       | Target               |
| ---------------- | ----------- | --------------------------- | -------------------- |
| UniFi gateway    | 10.30.0.1   | syslog (tcp+udp, CEF)       | VL `:5514`           |
| proxmini (PVE 8) | 10.30.0.5   | journal upload, PVE metrics | VL `:9428`, VM `:8428` |
| proxmax (PVE 9)  | 10.30.0.20  | journal upload, PVE metrics | VL `:9428`, VM `:8428` |
| Home Assistant   | 10.30.0.8   | Alloy Loki push, Kuma       | VL `:9428`, Grafana `:3000` |
| framework        | tailnet     | journal upload              | VL `:9428`           |
| proxmox (self)   | —           | journal, node exporter `:9100` | VL/VM local        |
| TrueNAS          | 10.30.0.22  | — (out of scope)            | —                    |

Firewall: `server.nix` `extraCommands` restrict every port to these sources;
`allowedTCPPorts` unused. Tailnet allowed via trusted `tailscale0`.

## Ports and retention

| Service         | Port | Retention          |
| --------------- | ---- | ------------------ |
| VictoriaLogs    | 9428 | 30d / 44 GiB cap   |
| syslog receiver | 5514 | — (tcp+udp)        |
| VictoriaMetrics | 8428 | 90d                |
| Grafana         | 3000 | — (DB disposable)  |

VL cap sized for ~66 GiB free VM root. Data stays on local disk, never NFS;
if space runs short, grow the VM disk (or add a virtual disk on proxmax
storage), then raise the cap in `sources.nix`.

## Health

```bash
curl http://127.0.0.1:9428/health       # VictoriaLogs
curl http://127.0.0.1:8428/health       # VictoriaMetrics
curl http://127.0.0.1:3000/api/health   # Grafana
```

## Grafana

- URL: `http://100.87.46.109:3000` (tailnet; `proxmox` resolves to the
  firewalled LAN IP on framework)
- Bootstrap password: `/var/lib/grafana/secrets/initial-admin-password`
- Reset (as the grafana user, with the unit's config; running as root can
  leave root-owned DB files):
  `sudo -u grafana grafana cli admin reset-admin-password --homepath /var/lib/grafana --config "$(systemctl cat grafana | grep -oE '/nix/store/[^ ]*-grafana\.ini')"`
- Dashboards: import 16060 (Proxmox metrics), 1860 (node exporter) →
  `VictoriaMetrics` datasource (provisioned, don't hand-edit)
- Secrets: `/var/lib/grafana/secrets/{secret-key,initial-admin-password}`
  (made by `grafana-init-secrets`; if `grafana.db` exists without a key the
  init refuses — delete the DB and restart both units)

## Agent access

Two read-only MCP servers, both on framework:

- **Metrics** — `mcp-grafana --disable-write`
  (`modules/home/editors/grafana-mcp.nix`), querying the provisioned
  `victoriametrics` datasource with the Prometheus tools (`query_prometheus`
  takes `startTime`/`endTime`; `--disable-write` drops the pass-through query
  tools, so only per-datasource tools remain). Grafana, not the client,
  enforces read-only.
- **Logs** — `mcp-victorialogs` (`modules/home/editors/victorialogs-mcp.nix`,
  packaged in `pkgs/mcp-victorialogs.nix`), talking LogsQL to 9428 directly.
  Its `query`/`hits` tools need `start`/`end`; `stats_query` takes a single
  `time` and keeps `_time:...` inside the LogsQL. `MCP_DISABLED_TOOLS`
  excludes `documentation`, whose embedded vector index is a memory sink.

Grafana's server cannot query VictoriaLogs: its log tools speak Loki and
return an empty result (not an error) against the `victorialogs` datasource,
which is why the second server exists. Metrics — including the stores' own
`vl_*`/`vm_*` self-metrics — are unaffected: they come from the Prometheus
(`victoriametrics`) datasource.

One-time Grafana setup, and again after the DB is deleted:

1. Grafana → Administration → Service accounts → add `agent-mcp`, role
   **Viewer** → add token.
2. `sops secrets/framework.yaml` → `grafana-mcp-token: <token>`.
3. Switch framework; `claude mcp list` should show `grafana` and
   `victorialogs` connected (OpenCode lists them under MCP).

Neither server needs a token for VictoriaLogs: 9428 is firewalled to the
known source IPs and the tailnet.

## Querying

- Host fields split by ingestion path: journald uploads → `_HOSTNAME`
  (proxmox, framework, proxmini, proxmax); syslog (UniFi) and Loki pushes
  (HA) → `hostname`. Filter both: `(_HOSTNAME:x OR hostname:x)`.
- Put the time range inside the query (`_time:7d`) so it works in Grafana,
  the JSON APIs and MCP clients alike.
- `stats` needs a function: `* | stats count() by (level)`; the count column
  is `count(*)` — alias it: `| stats by (_HOSTNAME) count() rows`.
- Drive health: `_time:7d _HOSTNAME:in(proxmini, proxmax) SYSLOG_IDENTIFIER:in(smartd, zed)`
- JSON APIs: `/select/logsql/query` and `/select/logsql/field_values` (needs
  `query=*`) on 9428; `/api/v1/query` on 8428. UIs: `/select/vmui`, `/vmui`.

## Accepted risks

- Endpoints (VL/VM/Grafana) are unauthenticated; the firewall restricts LAN
  sources by IP and the tailnet is trusted via `tailscale0`.
- Any tailnet device can query, write or delete data (VM `delete_series` is
  reachable; VL deletion is off by default).
- Kuma monitors run on Home Assistant (proxmini): HA down = monitors down.
- No disk-full alert until alerting (deferred) is added.

## Device setup (once)

- PVE nodes — metric server: InfluxDB → `http://10.30.0.23:8428`, HTTP,
  port 8428, no token, Organization+Bucket non-empty, disable → re-enable.
- PVE nodes — journal: `apt install systemd-journal-remote`;
  `/etc/systemd/journal-upload.conf`
  `URL=http://10.30.0.23:9428/insert/journald`; enable `systemd-journal-upload`.
- UniFi: CyberSecure SIEM syslog → `10.30.0.23:5514`.
- HA: Alloy add-on (`github.com/ecohash-co/ha-addon-alloy`) Loki URL
  `http://10.30.0.23:9428/insert/loki/api/v1/push`; Kuma monitors.
- TrueNAS: out of scope (TrueNAS alerts + Scrutiny).
