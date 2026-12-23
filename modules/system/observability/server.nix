# VictoriaLogs + VictoriaMetrics + source-restricted firewall (proxmox VM).
{
  config,
  lib,
  pkgs,
  ...
}:

let
  sources = import ./sources.nix;
  inherit (sources)
    containers
    hosts
    ports
    retention
    ;

  # Locks VM's delete_series (/api/v1/admin/tsdb/delete_series), otherwise
  # open to the whole tailnet. Minted per start in the unit's 0700 runtime
  # dir (never the store); root reads it if a deletion is ever needed.
  vmDeleteKey = "/run/victoriametrics/delete-auth-key";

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

  # PVE nodes + HA: journal upload / Alloy push to VL, PVE metric server to
  # VM, and HA's Kuma JSON checks query both.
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
      # Cannot be combined with -retention.maxDiskSpaceUsageBytes (VL
      # refuses to start); see sources.nix for why it is a percentage.
      "-retention.maxDiskUsagePercent=${toString retention.victorialogsMaxDiskPercent}"
      "-syslog.listenAddr.udp=:${toString ports.syslog}"
      "-syslog.listenAddr.tcp=:${toString ports.syslog}"
      "-syslog.timezone=${config.time.timeZone}"
    ];
  };

  # Metric store; scrapes the existing nixarr node exporter plus the stack's
  # own metrics (VL, VM and Grafana's default /metrics), so Grafana can watch
  # retention/ingestion/disk usage instead of the stack being blind to itself.
  services.victoriametrics = {
    enable = true;
    listenAddress = ":${toString ports.victoriametrics}";
    retentionPeriod = retention.victoriametricsPeriod;
    extraOptions = [
      # TrueNAS's reporting exporter pushes Graphite plaintext here; the
      # listener only accepts writes.
      "-graphiteListenAddr=:${toString ports.graphite}"
      # Read lazily: until the file exists VM uses a random key (fails closed).
      "-deleteAuthKey=file://${vmDeleteKey}"
    ];
    prometheusConfig.scrape_configs =
      lib.mapAttrsToList
        (job_name: port: {
          inherit job_name;
          static_configs = [ { targets = [ "127.0.0.1:${toString port}" ]; } ];
        })
        {
          inherit (ports)
            node
            victorialogs
            victoriametrics
            grafana
            ;
        };
  };

  # openssl uses getrandom(): the unit's DevicePolicy=strict hides /dev/urandom.
  # "-": a failure must not stop VM; without the file it keeps a random key.
  systemd.services.victoriametrics.serviceConfig.ExecStartPre =
    "-${lib.getExe pkgs.openssl} rand -hex 32 -out ${vmDeleteKey}";

  networking.firewall.extraCommands = lib.concatLines [
    (allow "tcp" ports.victorialogs ([ hosts.truenas ] ++ pveAndHa))
    (allow "tcp" ports.victoriametrics pveAndHa)
    # UniFi syslog
    (allow "tcp" ports.syslog [ hosts.unifi ])
    (allow "udp" ports.syslog [ hosts.unifi ])
    # TrueNAS syslog + reporting exporter
    (allow "tcp" ports.syslog [ hosts.truenas ])
    (allow "udp" ports.syslog [ hosts.truenas ])
    (allow "tcp" ports.graphite [ hosts.truenas ])
    # Grafana for Kuma monitors and the Hermes container (anonymous Viewer).
    (allow "tcp" ports.grafana [
      hosts.homeassistant
      containers.podman
    ])
  ];
  # No extraStopCommands: stop/reload flush the nixos-fw chain (after
  # removing the INPUT jump), so the -A rules need no explicit cleanup.
}
