# Observability on proxmox

VictoriaLogs (`:9428`, logs + syslog `:5514`) + VictoriaMetrics (`:8428`) +
Grafana (`:3000`) on this VM (10.30.0.23, tailnet `proxmox`, 100.87.46.109).
Data: `/var/lib` (local disk, never NAS). Config: `modules/system/observability/`.

## Sources

| Source           | IP          | Sends                       | Target               |
| ---------------- | ----------- | --------------------------- | -------------------- |
| UniFi gateway    | 10.30.0.1   | syslog (tcp+udp, CEF)       | VL `:5514`           |
| proxmini (PVE 9) | 10.30.0.5   | journal upload, PVE metrics | VL `:9428`, VM `:8428` |
| proxmax (PVE 9)  | 10.30.0.20  | journal upload, PVE metrics | VL `:9428`, VM `:8428` |
| Home Assistant   | 10.30.0.8   | Alloy Loki push, Kuma       | VL `:9428`, Grafana `:3000` |
| proxmox (self)   | —           | journal, node exporter `:9100` | VL/VM local        |
| TrueNAS          | 10.30.0.22  | syslog (tcp), Graphite exporter | VL `:5514`, VM `:2003` |

Firewall: `server.nix` `extraCommands` restrict every port to these sources;
`allowedTCPPorts` unused. Tailnet allowed via trusted `tailscale0`.

The laptop (framework) does not ship its journal: its logs are sensitive and
stay local (`services.journald.upload.enable = false` in
`hosts/framework/hardening.nix`). Frigate/go2rtc logs are not collected.

## Ports and retention

| Service         | Port | Retention          |
| --------------- | ---- | ------------------ |
| VictoriaLogs    | 9428 | 30 d, or less if root passes 80 % used |
| syslog receiver | 5514 | — (tcp+udp)        |
| VictoriaMetrics | 8428 | 90d                |
| Graphite (VM)   | 2003 | — (write-only, TrueNAS) |
| Grafana         | 3000 | — (DB disposable)  |

Root is shared with Jellyfin, nixarr and Crafty, so VL's cap is
`-retention.maxDiskUsagePercent=80`: past 80 % used, VL drops its oldest day
partitions (keeping the last two days), so logs never push root past the
85 %-used Kuma alert. Data stays on local disk, never NFS; if space runs
short, grow the VM disk (or add a virtual disk on proxmax storage).

## Health

```bash
curl http://127.0.0.1:9428/health       # VictoriaLogs
curl http://127.0.0.1:8428/health       # VictoriaMetrics
curl http://127.0.0.1:3000/api/health   # Grafana
ss -ltn 'sport = :2003'                 # VictoriaMetrics Graphite listener
```

VM scrapes jobs `node`, `victorialogs`, `victoriametrics` and `grafana`
(check with `up` in Grafana Explore).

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
  (proxmox, proxmini, proxmax); syslog (UniFi, TrueNAS) and Loki pushes
  (HA) → `hostname`. framework's old rows age out by mid-January 2027. Filter both: `(_HOSTNAME:x OR hostname:x)`.
- Put the time range inside the query (`_time:7d`) so it works in Grafana,
  the JSON APIs and MCP clients alike.
- `stats` needs a function: `* | stats count() by (level)`; the count column
  is `count(*)` — alias it: `| stats by (_HOSTNAME) count() rows`.
- Drive health: `_time:7d _HOSTNAME:in(proxmini, proxmax) SYSLOG_IDENTIFIER:in(smartd, zed)`
- JSON APIs: `/select/logsql/query` and `/select/logsql/field_values` (needs
  `query=*`) on 9428; `/api/v1/query` on 8428. UIs: `/select/vmui`, `/vmui`.

- UniFi (CEF) rows have no real `_msg` (VL shows `missing _msg field`; VL's
  syslog listener has no flag to pick the field); the event text is in
  `cef.extension.msg`, the title in `cef.name`. Read them as:
  `_time:1d hostname:"Home-UDM" | copy cef.extension.msg as _msg | fields _time, cef.name, _msg`

## TrueNAS

- **Logs:** TrueNAS remote syslog (System › Advanced › Syslog) → VL `:5514`
  over TCP. Rows carry `hostname` (TrueNAS's own hostname, "Use FQDN" off).
- **Metrics:** the built-in reporting exporter (Netdata-based Graphite,
  names `prefix.hostname.chart.dimension`) pushes to VictoriaMetrics'
  write-only Graphite listener `:2003` with prefix `truenas`. No exporter
  apps run on TrueNAS.
- **Human steps:** see Device setup below (syslog, then exporter). Afterwards
  raise the Kuma sources check to `>= 6`.
- **Finding metric names:** Grafana Explore → VictoriaMetrics:
  `{__name__=~"truenas.*"}` (or `count({__name__=~"truenas.*"})`).
  TODO(human): note the useful metric names here once data arrives.
- Graphite names are not a stable interface: check panels after TrueNAS
  updates (risk 8).
- Frigate's logs are not collected: catalog apps use Docker's json-file
  driver, so they never reach TrueNAS syslog (risk 6).

## Notification paths

Set up outside this repo (13 Dec 2026). Every alert goes to one Home
Assistant automation, "Homelab alerts to iphone16pro": a webhook trigger
(`local_only`, POST; the webhook ID lives only in HA and the senders, never
in this repo) that sends with `notify.send_message` to the iPhone 16 Pro.

| Sender | How | Covers | Status |
|---|---|---|---|
| Proxmox (cluster-wide) | Webhook target `mobile-notification`, body `{title, message, severity, host}`; matcher `to-phone` (mode any: severity `error`, or field `type=system-mail`); backup job notification mode "Notification system" | Failed backups, fencing, replication; smartd and ZED mails to root (through postfix and `proxmox-mail-forward`) | Done, tested 13 Dec |
| TrueNAS | Alert service of type Slack (sends `{"text": …}`) pointed at the webhook, level Warning | Pool, SMART-test, capacity and system alerts | Configured 13 Dec; confirm a test alert arrived |
| Scrutiny (TrueNAS app) | `SCRUTINY_NOTIFY_URLS=generic://10.30.0.8:8123/api/webhook/<id>?template=json&disabletls=yes` | SMART attribute failures and wear on all six drives | Done, test notify succeeded 13 Dec |
| Uptime Kuma (HA add-on) | Kuma's built-in Home Assistant notification to the iPhone 16 Pro | Service up/down, plus the JSON-query checks below | Up/down monitors done |
| UniFi Alarm Manager | UniFi app | WAN down; proxmini, proxmax or HA offline (covers HA itself being down) | Existing |

TrueNAS SMART tests (25.10+ only runs scheduled ones): root cron jobs with
stdout hidden — weekly `midclt call disk.smart_test SHORT '["*"]'` (Sundays
03:00) and monthly `midclt call disk.smart_test LONG '["*"]'` (the 15th,
03:00). Confirm results with `smartctl -l selftest`.

## Kuma checks

HTTP(s) – JSON Query, expected value `true`, interval 300 s.

| Check | URL | Expression |
|---|---|---|
| nixos-server root above 15 % free | `http://10.30.0.23:8428/api/v1/query?query=node_filesystem_avail_bytes%7Bmountpoint%3D%22%2F%22%7D%20%2F%20node_filesystem_size_bytes%7Bmountpoint%3D%22%2F%22%7D` | `$number(data.result[0].value[1]) > 0.15` |
| All log sources reported in 2 h | `http://10.30.0.23:9428/select/logsql/query?query=_time%3A2h%20-_HOSTNAME%3Aframework%20%7C%20stats%20count_uniq%28_HOSTNAME%2C%20hostname%29%20hosts` | `$number(hosts) >= 5` (6 once TrueNAS ships) |
| Scrutiny up | `http://10.30.0.22:31054` | HTTP monitor |
| TrueNAS metrics arriving (after stage 1c) | `http://10.30.0.23:8428/api/v1/query?query=count%28%7B__name__%3D~%22truenas.%2A%22%7D%29` | `$number(data.result[0].value[1]) > 0` |

Why 2 hours: proxmini is quiet for about 55 minutes of every hour and
UniFi's longest gap so far was 53 minutes; a 1-hour window would flap and a
30-minute one would fire every hour. Re-check the gaps after a week (HA and
UniFi had under a day of history at validation on 13 Dec).

## Accepted risks and trust boundaries

1. **One notification hub.** Every alert path runs through Home Assistant on
   proxmini. If proxmini or HA is down, nothing alerts except UniFi's
   offline alarms, which cover that case. The webhook ID is the only thing
   guarding the alert endpoint (`local_only`).
2. **LAN transport is plaintext and unauthenticated**, limited by source IP
   on a flat network with cameras and IoT. UDP syslog source addresses can
   be spoofed, so fake log lines are possible. That matters for the future
   AI agent.
3. **The tailnet has full access to the stack.** VictoriaLogs and
   VictoriaMetrics have no authentication and `tailscale0` is trusted. Any
   tailnet device can query everything and write fake entries. Metric
   deletion (`delete_series`) needs VM's `-deleteAuthKey`, minted per start
   at `/run/victoriametrics/delete-auth-key` (root only; pass it as
   `authKey=`); log deletion stays off unless `-delete.enable` is set.
   Mitigation if needed: a Tailscale ACL on :9428, :8428 and :3000.
4. **The Grafana database is "disposable" but holds** the admin password
   change, the hand-imported dashboards and the `agent-mcp` service account.
   Rebuilding it means re-importing dashboards and re-issuing the token
   (sops on framework). The key and database are backed up together by the
   nightly 21:00 PVE backup.
5. **The laptop's existing logs** (up to 30 days) stay on the server until
   retention expires, unless purged manually (below).
6. **Frigate and go2rtc logs are not collected.** Kuma still reports Frigate
   down.
7. **The fast pool's Samsung 840 EVO** (TrueNAS system dataset and apps, no
   redundancy) is heavily worn: wear leveling 1/100, about 87k hours.
   Scrutiny watches it; replacement is the real fix.
8. **TrueNAS Graphite metric names are not a stable interface.** Check
   panels after TrueNAS updates.

## Laptop log purge (manual, optional)

framework's old rows age out with the 30-day retention (gone by mid-January
2027). To purge them sooner:

1. Add `"-delete.enable"` to `services.victorialogs.extraOptions` in
   `server.nix` and deploy.
2. `curl -X POST 'http://127.0.0.1:9428/delete/run_task' --data-urlencode 'filter=_HOSTNAME:framework'`
3. Wait until `curl http://127.0.0.1:9428/delete/active_tasks` is empty.
4. Check `_time:30d _HOSTNAME:framework | stats count() n` returns 0.
5. Remove the flag and deploy again.

While the flag is on, any tailnet device can delete logs: keep the window
short.

## Device setup (once)

- PVE nodes — metric server: InfluxDB → `http://10.30.0.23:8428`, HTTP,
  port 8428, no token, Organization+Bucket non-empty, disable → re-enable.
- PVE nodes — journal: `apt install systemd-journal-remote`;
  `/etc/systemd/journal-upload.conf`
  `URL=http://10.30.0.23:9428/insert/journald`; enable `systemd-journal-upload`.
- UniFi: CyberSecure SIEM syslog → `10.30.0.23:5514`.
- HA: Alloy add-on (`github.com/ecohash-co/ha-addon-alloy`) Loki URL
  `http://10.30.0.23:9428/insert/loki/api/v1/push`; Kuma monitors.
- TrueNAS syslog (after the firewall rule is deployed): System › Advanced ›
  Syslog: server `10.30.0.23:5514`, transport TCP, "Use FQDN" off.
- TrueNAS exporter: Reporting › Exporters › Add: Graphite, `10.30.0.23`,
  port 2003, prefix `truenas`, other fields default.
- TrueNAS alerts, Scrutiny and SMART cron jobs: see Notification paths.
