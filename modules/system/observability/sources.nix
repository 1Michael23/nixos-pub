# Network inventory for the observability stack (proxmox VM).
# Plain attrset, imported with `import` (never via `imports`) from the other
# observability modules, hosts/proxmox/default.nix and the home Grafana MCP
# module, so IPs, ports and retention cannot drift between firewall,
# services, scrapers and clients.
{
  # The VM running the stack. Clients off the LAN (framework, the MCP
  # servers) must use the tailnet IP: the MagicDNS name `proxmox` resolves
  # to the LAN IP via mDNS there, and the LAN firewall blocks them.
  vm = {
    lan = "10.30.0.23";
    tailnet = "100.87.46.109";
  };

  # Static LAN addresses; only these sources may reach the stack (tailnet
  # access comes via the trusted tailscale0 interface instead).
  hosts = {
    unifi = "10.30.0.1"; # syslog -> victorialogs :5514
    proxmini = "10.30.0.5"; # PVE 8.4: journal upload + cluster metric server
    homeassistant = "10.30.0.8"; # HA: Alloy add-on + Kuma monitors
    proxmax = "10.30.0.20"; # PVE 9.2: journal upload + cluster metric server
  };

  ports = {
    victorialogs = 9428;
    syslog = 5514;
    victoriametrics = 8428;
    grafana = 3000;
    node = 9100; # nixarr's node exporter (media.nix), scraped by VM
  };

  # Sized for ~66 GiB free VM root: the VL cap leaves roughly a third for
  # the OS and VictoriaMetrics. Data stays on the VM's own disk, never NFS;
  # if space runs short, grow the VM disk (or add a virtual disk on proxmax
  # storage) before raising the cap here.
  retention = {
    victorialogsPeriod = "30d";
    victorialogsMaxBytes = "44GiB";
    victoriametricsPeriod = "90d";
  };
}
