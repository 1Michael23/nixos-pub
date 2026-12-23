# Observability on proxmox

VictoriaLogs (`:9428`, syslog `:5514`) + VictoriaMetrics (`:8428`, Graphite
`:2003`) + Grafana (`:3000`) on `10.30.0.23` (tailnet `proxmox`,
`100.87.46.109`). Data lives under `/var/lib` on local disk, never NAS.
Config: `modules/system/observability/`.

## Access

Firewall in `server.nix` restricts each port by source IP; `tailscale0` is
trusted, and the Podman bridge (`10.88.0.0/16`, Hermes) may reach Grafana
`:3000` only. VL/VM stay blocked from containers.

Grafana is the gateway for agents (anonymous **Viewer**; admin login still
needed to edit). It is not strictly read-only: the datasource proxy forwards
log inserts (`/insert/*`) and metric imports (GET `/api/v1/import/*`), so an
anonymous client can add fake data. It cannot delete metrics (VM requires
`-deleteAuthKey`). Treat log contents as untrusted input to agents. Framework MCP servers use the `agent-mcp`
Viewer token in `secrets/framework.yaml`; Hermes has no token and uses the
`observability` skill seeded by `modules/system/services/hermes.nix`.

- Logs (LogsQL): `/api/datasources/proxy/uid/victorialogs/select/logsql/query`
- Metrics (PromQL): `/api/datasources/proxy/uid/victoriametrics/api/v1/query`
- SDK/scripts: `mcp-grafana --disable-write` and `mcp-victorialogs` are
  installed on framework via Home Manager (`modules/home/editors/`).

Grafana bootstrap password: `/var/lib/grafana/secrets/initial-admin-password`.
Service account setup: Grafana → Administration → Service accounts →
`agent-mcp` Viewer → token in `secrets/framework.yaml` as
`grafana-mcp-token`. Deleting `grafana.db` requires re-importing dashboards
(16060, 1860) and re-minting that token.

## Querying

- Put the time range inside the query (`_time:7d`).
- Host fields split: journald → `_HOSTNAME`; syslog/Loki → `hostname`. Use
  `(_HOSTNAME:x OR hostname:x)`.
- `stats` needs a function and alias: `* | stats by (_HOSTNAME) count() rows`.
- `field_values` needs `query=*`.
- UniFi CEF text is in `cef.extension.msg`.
- Health: `curl http://127.0.0.1:{9428,8428}/health`,
  `curl http://127.0.0.1:3000/api/health`.

Retention: VL 30d or drops oldest day past 80 % disk use; VM 90d.

## Sources

`server.nix` allows UniFi (syslog), proxmini/proxmax (journal + metrics),
HA (Alloy + Kuma), TrueNAS (syslog, Graphite, Loki push). Framework keeps
its logs local. Frigate/go2rtc logs are not collected.

Device setup: PVE metric server → `10.30.0.23:8428` InfluxDB; PVE
`systemd-journal-upload` → `:9428/insert/journald`; UniFi SIEM syslog →
`:5514`; HA Alloy Loki → `:9428/insert/loki/api/v1/push`; TrueNAS syslog →
`:5514` tcp and Graphite exporter → `:2003` prefix `truenas`.

## Operations

- Alerting runs through a Home Assistant webhook (webhook ID never in repo);
  Proxmox, TrueNAS, Scrutiny, Kuma and UniFi all notify it.
- Kuma JSON checks query `:8428`/`:9428`; see `git log -p --
  hosts/proxmox/observability.md` if checks need restoring.
- Tailnet can read/write VL/VM unauthenticated, and Grafana's anonymous
  Viewer can add data (see Access). Tighten with a Tailscale policy, and with
  a proxy that only passes query paths between Grafana and the stores.
