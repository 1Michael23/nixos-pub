{
  config,
  pkgs,
  ...
}:

let
  dataDir = "/var/lib/hermes";
  inherit (import ../observability/sources.nix) ports vm;
  grafanaUrl = "http://${vm.lan}:${toString ports.grafana}";

  # Tailscale Serve terminates HTTPS on the tailnet and proxies to the
  # loopback-published container port. The Webapp is bound to 0.0.0.0 inside
  # the container's own network namespace, so the published port can reach it.
  publicUrl = "https://proxmox.tailde6ff6.ts.net";

  # Seed only once: Hermes owns config.yaml afterwards, so this must never
  # overwrite runtime changes made through the Webapp/CLI.
  initialConfig = pkgs.writeText "hermes-config.yaml" ''
    _config_version: 59

    model:
      default: deepseek-v4.1-flash
      provider: opencode-go

    fallback_providers:
      - provider: deepseek
        model: deepseek-flash

    webapp:
      enabled: true
      host: 0.0.0.0
      port: 9120
      public_url: "${publicUrl}"
  '';

  initialSkill = pkgs.writeText "SKILL.md" ''
    ---
    name: observability
    description: "Query proxmox logs and metrics through Grafana's read-only datasource proxy."
    ---

    Grafana base: `${grafanaUrl}`. Do not use `:9428` or `:8428`
    (blocked from this container).

    Logs (LogsQL): `/api/datasources/proxy/uid/victorialogs/select/logsql/query`
    with `query` and `limit` params. Put `_time:1h` in the query; journald
    hosts use `_HOSTNAME`, syslog/HA use `hostname`.

    ```bash
    curl -sS --get \
      --data-urlencode 'query=_time:1h _HOSTNAME:proxmox' \
      --data-urlencode 'limit=100' \
      '${grafanaUrl}/api/datasources/proxy/uid/victorialogs/select/logsql/query'
    ```

    Metrics (PromQL): `/api/datasources/proxy/uid/victoriametrics/api/v1/query`
    with `query` param. Read-only (Grafana Viewer).
  '';
in
{
  # API keys and the deployment session token are injected from sops through
  # an environment file. Hermes reads env vars, and the file is never in the
  # Nix store. Rotating a secret restarts the container.
  sops.templates."hermes-env" = {
    content = ''
      OPENCODE_GO_API_KEY=${config.sops.placeholder.opencode-go-api-key}
      DEEPSEEK_API_KEY=${config.sops.placeholder.deepseek-api-key}
      HERMES_DASHBOARD_SESSION_TOKEN=${config.sops.placeholder.hermes-dashboard-session-token}
    '';
    restartUnits = [ "podman-hermes.service" ];
  };

  systemd = {
    # The image runs its runtime as UID/GID 10000. Keep the state directory
    # owner-only and on local disk; only this directory is visible to the
    # container.
    tmpfiles.rules = [
      "d ${dataDir} 0700 10000 10000 -"
    ];

    services.hermes-seed = {
      description = "Seed initial Hermes Agent config";
      wantedBy = [ "multi-user.target" ];
      before = [ "podman-hermes.service" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        set -eu
        if [ ! -e ${dataDir}/config.yaml ]; then
          ${pkgs.coreutils}/bin/install -o 10000 -g 10000 -m 0600 ${initialConfig} ${dataDir}/config.yaml
        fi
        if [ ! -e ${dataDir}/skills/observability/SKILL.md ]; then
          ${pkgs.coreutils}/bin/install -d -o 10000 -g 10000 -m 0755 ${dataDir}/skills
          ${pkgs.coreutils}/bin/install -d -o 10000 -g 10000 -m 0755 ${dataDir}/skills/observability
          ${pkgs.coreutils}/bin/install -o 10000 -g 10000 -m 0644 ${initialSkill} ${dataDir}/skills/observability/SKILL.md
        fi
      '';
    };

    services.podman-hermes = {
      after = [ "hermes-seed.service" ];
      requires = [ "hermes-seed.service" ];
    };
  };

  # Do not rely on crafty.nix to bring up Podman.
  virtualisation = {
    podman.enable = true;
    oci-containers.containers.hermes = {
      # Pinned upstream image; bump deliberately after backing up /var/lib/hermes.
      image = "docker.io/nousresearch/hermes-agent:v1.0.7@sha256:23c880e74ba785f7a6a39455a712bf2a1d4c798d63aa29034919a1464383c68f";
      autoStart = true;
      cmd = [
        "gateway"
        "run"
      ];
      ports = [ "127.0.0.1:9120:9120" ];
      volumes = [ "${dataDir}:/opt/data" ];
      environment = {
        TZ = config.time.timeZone;
        # Fresh volumes need this so the first boot starts the supervised
        # gateway instead of leaving its s6 slot down.
        HERMES_GATEWAY_BOOTSTRAP_STATE = "running";
      };
      environmentFiles = [ config.sops.templates."hermes-env".path ];
      extraOptions = [
        "--memory=3g"
        "--cpus=2"
        "--pids-limit=512"
        "--shm-size=1g"
      ];
    };
  };
}
