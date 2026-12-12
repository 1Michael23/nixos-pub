# Read-only access to the proxmox observability stack for Claude Code and
# OpenCode, through Grafana's provisioned VictoriaMetrics/VictoriaLogs
# datasources. Auth is the `agent-mcp` Viewer service-account token (sops,
# secrets/framework.yaml); --disable-write drops every write tool and
# Grafana enforces read-only. Imported on framework only (home.nix isLinux):
# no other host's sops file carries the token.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (import ../../system/observability/sources.nix) ports vm;

  command = lib.getExe pkgs.mcp-grafana;
  args = [ "--disable-write" ];
  env = {
    GRAFANA_URL = "http://${vm.tailnet}:${toString ports.grafana}";
    GRAFANA_SERVICE_ACCOUNT_TOKEN_FILE = config.sops.secrets.grafana-mcp-token.path;
  };
in
{
  sops.secrets.grafana-mcp-token = { };

  programs.claude-code.mcpServers.grafana = {
    type = "stdio";
    inherit command args env;
  };

  programs.opencode.settings.mcp.servers.grafana = {
    type = "local";
    command = [ command ] ++ args;
    environment = env;
  };
}
