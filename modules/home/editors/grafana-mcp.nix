# Read-only metrics access to the proxmox observability stack for Claude Code
# and OpenCode, through Grafana's provisioned VictoriaMetrics datasource (logs
# go through victorialogs-mcp.nix: this server's Loki tools return nothing
# against VictoriaLogs). Auth is the `agent-mcp` Viewer service-account token (sops,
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
  args = [
    "--disable-write"
    "--disable-incident" # Grafana IRM is not installed; its tools only 404
  ];
  env = {
    GRAFANA_URL = "http://${vm.tailnet}:${toString ports.grafana}";
    GRAFANA_SERVICE_ACCOUNT_TOKEN_FILE = config.sops.secrets.grafana-mcp-token.path;
  };
in
{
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
