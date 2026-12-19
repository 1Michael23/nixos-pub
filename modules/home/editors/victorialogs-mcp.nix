# Log access to the proxmox observability stack for Claude Code and OpenCode.
# Goes through Grafana's datasource proxy for VictoriaLogs, using the same
# agent-mcp Viewer token as grafana-mcp.nix (sops, secrets/framework.yaml).
# Grafana enforces read-only and VictoriaLogs stays reachable only from the
# host plus the tailnet, never directly from Hermes' Podman network.
# Imported on framework only (home.nix isLinux).
{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (import ../../system/observability/sources.nix) ports vm;

  mcpPackage = pkgs.callPackage ../../../pkgs/mcp-victorialogs.nix { };
  # mcp-victorialogs takes the bearer token as a value, not a file path.
  command = lib.getExe (
    pkgs.writeShellApplication {
      name = "mcp-victorialogs";
      runtimeInputs = [ pkgs.coreutils ];
      text = ''
        VL_INSTANCE_BEARER_TOKEN="$(cat ${config.sops.secrets.grafana-mcp-token.path})"
        export VL_INSTANCE_BEARER_TOKEN
        exec ${lib.getExe mcpPackage} "$@"
      '';
    }
  );
  env = {
    VL_INSTANCE_ENTRYPOINT = "http://${vm.tailnet}:${toString ports.grafana}/api/datasources/proxy/uid/victorialogs";
    # The documentation tool embeds a vector index and is the reason the
    # server's memory use is called out upstream; the rest is read-only.
    MCP_DISABLED_TOOLS = "documentation";
  };
in
{
  programs.claude-code.mcpServers.victorialogs = {
    type = "stdio";
    inherit command env;
  };

  programs.opencode.settings.mcp.servers.victorialogs = {
    type = "local";
    command = [ command ];
    environment = env;
  };
}
