# Network inventory for the observability stack (proxmox VM).
# Plain attrset, imported with `import` (never via `imports`) from the other
# observability modules, hosts/proxmox/default.nix and the home MCP clients
# (grafana-mcp.nix, victorialogs-mcp.nix), so IPs, ports and retention
# cannot drift between firewall, services, scrapers and clients.
{
  # The VM running the stack. The only off-LAN clients are the MCP clients
  # on framework (plus Grafana's own links, see grafana.nix); they must use
  # the tailnet IP: the MagicDNS name `proxmox` resolves to the LAN IP via
  # mDNS there, and the LAN firewall blocks them.
  vm = {
    lan = "10.30.0.23";
    tailnet = "100.87.46.109";
  };

  # Static LAN addresses; only these sources may reach the stack (tailnet
  # access comes via the trusted tailscale0 interface instead).
  hosts = {
    unifi = "10.30.0.1"; # syslog -> victorialogs :5514
    proxmini = "10.30.0.5"; # PVE 9: journal upload + cluster metric server
    homeassistant = "10.30.0.8"; # HA: Alloy add-on + Kuma monitors
    proxmax = "10.30.0.20"; # PVE 9: journal upload + cluster metric server
    truenas = "10.30.0.22"; # syslog -> victorialogs, reporting exporter -> graphite
  };

  # Container bridge networks allowed to reach Grafana (anonymous Viewer via
  # the datasource proxy, see grafana.nix for what that can still write);
  # VictoriaLogs/VictoriaMetrics are not directly reachable from it.
  containers = {
    podman = "10.88.0.0/16"; # rootful Podman default network (Hermes agent)
  };

  ports = {
    victorialogs = 9428;
    syslog = 5514;
    victoriametrics = 8428;
    grafana = 3000;
    node = 9100; # nixarr's node exporter (media.nix), scraped by VM
    graphite = 2003; # VM's write-only Graphite listener (TrueNAS exporter)
  };

  # Root is shared with Jellyfin, nixarr and Crafty, so VL's cap is a
  # percentage, not bytes: once the filesystem holding its data passes 80 %
  # used, VL drops its oldest day partitions (always keeping the last two
  # days). Logs therefore yield space to the rest of root and never push it
  # past the 85 %-used Kuma alert. Data stays on the VM's own disk, never NFS.
  retention = {
    victorialogsPeriod = "30d";
    victorialogsMaxDiskPercent = 80;
    victoriametricsPeriod = "90d";
  };
}
