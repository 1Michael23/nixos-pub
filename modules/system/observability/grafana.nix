# Grafana + first-boot secret bootstrap (proxmox VM, see observability.md).
{ config, pkgs, ... }:

let
  cfg = config.services.grafana;
  # Generated at first boot by grafana-init-secrets below; never in the
  # store or sops (the Grafana DB is disposable bootstrap state). Keep the
  # $__file{} paths in sync with that unit.
  secretsDir = "${cfg.dataDir}/secrets";
in
{
  services.grafana = {
    enable = true;
    # The only plugin; with declarativePlugins set this list is Grafana's
    # entire plugin directory.
    declarativePlugins = with pkgs.grafanaPlugins; [
      prometheus
      victoriametrics-logs-datasource
    ];
    provision = {
      enable = true;
      datasources.settings.datasources = [
        {
          name = "VictoriaMetrics";
          type = "prometheus"; # native type, no extra plugin needed
          url = "http://127.0.0.1:8428";
          uid = "victoriametrics";
          isDefault = true;
        }
        {
          name = "VictoriaLogs";
          type = "victoriametrics-logs-datasource";
          url = "http://127.0.0.1:9428";
          uid = "victorialogs";
        }
      ];
    };

    settings = {
      server = {
        # Wide bind so tailnet users can reach it; server.nix restricts
        # actual access by source address.
        http_addr = "0.0.0.0";
        domain = "proxmox";
      };
      security = {
        secret_key = "$__file{${secretsDir}/secret-key}";
        admin_password = "$__file{${secretsDir}/initial-admin-password}";
      };
      analytics = {
        reporting_enabled = false;
        check_for_updates = false;
      };
    };
  };

  # Mint secret_key + initial admin password (see ./grafana-init-secrets.sh).
  systemd.services.grafana-init-secrets = {
    description = "Generate Grafana secret_key and initial admin password";
    requiredBy = [ "grafana.service" ];
    before = [ "grafana.service" ];
    path = [
      pkgs.coreutils
      pkgs.openssl
    ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      UMask = "0077";
      User = "grafana";
      Group = "grafana";
    };
    script =
      builtins.replaceStrings
        [ "@dataDir@" "@db@" "@secretsDir@" ]
        [ cfg.dataDir cfg.settings.database.path secretsDir ]
        (builtins.readFile ./grafana-init-secrets.sh);
  };
}
