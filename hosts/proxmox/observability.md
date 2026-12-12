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

VL cap sized for ~66 GiB free VM root. NAS (10 TB) TODO: move `stateDir` off
`/var/lib` before raising the cap in `sources.nix`.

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
- Reset: `grafana cli admin reset-admin-password --homepath /var/lib/grafana`
- Dashboards: import 16060 (Proxmox metrics), 1860 (node exporter) →
  `VictoriaMetrics` datasource (provisioned, don't hand-edit)
- Secrets: `/var/lib/grafana/secrets/{secret-key,initial-admin-password}`
  (made by `grafana-init-secrets`; if `grafana.db` exists without a key the
  init refuses — delete the DB and restart both units)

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
