# Grafana + first-boot secret bootstrap (proxmox VM, see observability.md).
{ config, pkgs, ... }:

let
  inherit (import ./sources.nix) ports vm;
  cfg = config.services.grafana;
  # Generated at first boot by grafana-init-secrets below; never in the
  # store or sops (the Grafana DB is disposable bootstrap state). Keep the
  # $__file{} paths in sync with that unit.
  secretsDir = "${cfg.dataDir}/secrets";
in
{
  services.grafana = {
    enable = true;
    # Grafana 13.2+ ships even the Prometheus datasource as a plugin, and
    # declarativePlugins replaces the preinstalled set: both plugins must
    # stay listed or their datasources disappear.
    declarativePlugins = with pkgs.grafanaPlugins; [
      prometheus
      victoriametrics-logs-datasource
    ];
    provision = {
      enable = true;
      datasources.settings.datasources = [
        {
          name = "VictoriaMetrics";
          type = "prometheus"; # provided by the prometheus plugin above
          url = "http://127.0.0.1:${toString ports.victoriametrics}";
          uid = "victoriametrics";
          isDefault = true;
        }
        {
          name = "VictoriaLogs";
          type = "victoriametrics-logs-datasource";
          url = "http://127.0.0.1:${toString ports.victorialogs}";
          uid = "victorialogs";
        }
      ];
    };

    settings = {
      server = {
        # Wide bind so tailnet users can reach it; server.nix restricts
        # actual access by source address.
        http_addr = "0.0.0.0";
        http_port = ports.grafana;
        # Generated links (incl. mcp-grafana's "Open in Grafana" deeplinks)
        # are built from domain; `proxmox` resolves to the firewalled LAN IP
        # on framework, so use the tailnet IP. root_url stays the default,
        # derived from domain and http_port.
        domain = vm.tailnet;
      };
      security = {
        secret_key = "$__file{${secretsDir}/secret-key}";
        admin_password = "$__file{${secretsDir}/initial-admin-password}";
      };
      analytics = {
        reporting_enabled = false;
        check_for_updates = false;
      };
      # Viewer access for agents (Hermes and the framework MCP clients all go
      # through Grafana's datasource proxy). Viewer cannot edit Grafana, but the
      # proxy still forwards writes to the stores (VL /insert/*, VM GET
      # /api/v1/import/*), so any client here can add fake logs and metrics.
      # Firewall keeps this off LAN/public.
      "auth.anonymous" = {
        enabled = true;
        org_name = "Main Org.";
        org_role = "Viewer";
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
