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
in
{
  # Central log store (:9428) + syslog receiver (:5514)
  services.victorialogs = {
    enable = true;
    extraOptions = [
      "-retentionPeriod=${retention.victorialogsPeriod}"
      "-retention.maxDiskSpaceUsageBytes=${retention.victorialogsMaxBytes}"
      "-syslog.listenAddr.udp=:${toString ports.syslog}"
      "-syslog.listenAddr.tcp=:${toString ports.syslog}"
      "-syslog.timezone=${config.time.timeZone}"
    ];
  };

  # Metric store (:8428); scrapes the existing nixarr node exporter plus the
  # stack's own metrics, so Grafana can watch retention/ingestion/disk usage
  # (vl_* / vm_*) instead of the stack being blind to itself.
  services.victoriametrics = {
    enable = true;
    retentionPeriod = retention.victoriametricsPeriod;
    prometheusConfig.scrape_configs = [
      {
        job_name = "node";
        static_configs = [
          {
            targets = [ "127.0.0.1:9100" ]; # nixarr exporter, see media.nix
          }
        ];
      }
      {
        job_name = "victorialogs";
        static_configs = [
          {
            targets = [ "127.0.0.1:9428" ];
          }
        ];
      }
      {
        job_name = "victoriametrics";
        static_configs = [
          {
            targets = [ "127.0.0.1:8428" ];
          }
        ];
      }
    ];
  };

  networking.firewall.extraCommands = lib.concatLines [
    # PVE journal upload (proxmini/proxmax) + HA Alloy Loki push
    (allow "tcp" ports.victorialogs [
      hosts.proxmini
      hosts.proxmax
      hosts.homeassistant
    ])
    # UniFi syslog
    (allow "tcp" ports.syslog [ hosts.unifi ])
    (allow "udp" ports.syslog [ hosts.unifi ])
    # PVE cluster metric server + Kuma monitors
    (allow "tcp" ports.victoriametrics [
      hosts.proxmini
      hosts.proxmax
      hosts.homeassistant
    ])
    # Grafana for Kuma monitors
    (allow "tcp" ports.grafana [ hosts.homeassistant ])
  ];
  # No extraStopCommands: stop/reload flush the nixos-fw chain (after
  # removing the INPUT jump), so the -A rules need no explicit cleanup.
}
