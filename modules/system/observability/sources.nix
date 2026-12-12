# Network inventory for the observability stack (proxmox VM).
# Plain attrset, imported with `import` (never via `imports`) from the other
# observability modules and hosts/proxmox/default.nix, so IPs, ports and
# retention cannot drift between firewall, scrapers and the runbook.
{
  # Static LAN addresses; only these sources may reach the stack (tailnet
  # access comes via the trusted tailscale0 interface instead).
  hosts = {
    unifi = "10.30.0.1"; # syslog -> victorialogs :5514
    proxmini = "10.30.0.5"; # PVE 8.4: journal upload + cluster metric server
    homeassistant = "10.30.0.8"; # HA: Alloy add-on + Grafana users
    proxmax = "10.30.0.20"; # PVE 9.2: journal upload + cluster metric server
    truenas = "10.30.0.22"; # out of scope (see observability.md)
  };

  ports = {
    victorialogs = 9428;
    syslog = 5514;
    victoriametrics = 8428;
    grafana = 3000;
  };

  # Sized for ~66 GiB free VM root: the VL cap leaves roughly a third for
  # the OS and VictoriaMetrics. TODO(human): the ~10 TB NAS could back a
  # larger cap once VL data moves off /var/lib (observability.md section 5).
  retention = {
    victorialogsPeriod = "30d";
    victorialogsMaxBytes = "44GiB";
    victoriametricsPeriod = "90d";
  };
}
