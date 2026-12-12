# VictoriaLogs + VictoriaMetrics + source-restricted firewall (proxmox VM).
{ config, lib, ... }:

let
  sources = import ./sources.nix;
  inherit (sources) hosts ports retention;

  # One iptables rule per source address, appended to the nixos-fw chain:
  # the module inserts extraCommands before its final log-refuse rule, so
  # plain -A rules are reachable. allowedTCPPorts is deliberately not used
  # (it cannot restrict by source); tailnet access comes via the trusted
  # tailscale0 interface.
  allow =
    proto: dport: addrs:
    lib.concatMapStringsSep "\n" (
      addr: "iptables -A nixos-fw -p ${proto} --dport ${toString dport} -s ${addr} -j nixos-fw-accept"
    ) addrs;

  # PVE nodes + HA: journal upload / Alloy push to VL, metric server / Kuma
  # monitors to VM.
  pveAndHa = [
    hosts.proxmini
    hosts.proxmax
    hosts.homeassistant
  ];
in
{
  # Central log store + syslog receiver
  services.victorialogs = {
    enable = true;
    listenAddress = ":${toString ports.victorialogs}";
    extraOptions = [
      "-retentionPeriod=${retention.victorialogsPeriod}"
      "-retention.maxDiskSpaceUsageBytes=${retention.victorialogsMaxBytes}"
      "-syslog.listenAddr.udp=:${toString ports.syslog}"
      "-syslog.listenAddr.tcp=:${toString ports.syslog}"
      "-syslog.timezone=${config.time.timeZone}"
    ];
  };

  # Metric store; scrapes the existing nixarr node exporter plus the stack's
  # own metrics, so Grafana can watch retention/ingestion/disk usage
  # (vl_* / vm_*) instead of the stack being blind to itself.
  services.victoriametrics = {
    enable = true;
    listenAddress = ":${toString ports.victoriametrics}";
    retentionPeriod = retention.victoriametricsPeriod;
    prometheusConfig.scrape_configs = lib.mapAttrsToList (job_name: port: {
      inherit job_name;
      static_configs = [ { targets = [ "127.0.0.1:${toString port}" ]; } ];
    }) { inherit (ports) node victorialogs victoriametrics; };
  };

  networking.firewall.extraCommands = lib.concatLines [
    (allow "tcp" ports.victorialogs pveAndHa)
    (allow "tcp" ports.victoriametrics pveAndHa)
    # UniFi syslog
    (allow "tcp" ports.syslog [ hosts.unifi ])
    (allow "udp" ports.syslog [ hosts.unifi ])
    # Grafana for Kuma monitors
    (allow "tcp" ports.grafana [ hosts.homeassistant ])
  ];
  # No extraStopCommands: stop/reload flush the nixos-fw chain (after
  # removing the INPUT jump), so the -A rules need no explicit cleanup.
}
