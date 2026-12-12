# Log access to the proxmox observability stack for Claude Code and OpenCode.
# Grafana's MCP server is metrics-only in practice: its log tools speak Loki and
# return an empty result (not an error) against the VictoriaLogs datasource, and
# the pass-through query tools are dropped under --disable-write. This server
# talks LogsQL to VictoriaLogs directly, unauthenticated and read-only: 9428 is
# firewalled to the known source IPs and the tailnet, so there is no token.
# Imported on framework only (home.nix isLinux).
{
  lib,
  pkgs,
  ...
}:

let
  inherit (import ../../system/observability/sources.nix) ports vm;

  command = lib.getExe (pkgs.callPackage ../../../pkgs/mcp-victorialogs.nix { });
  env = {
    VL_INSTANCE_ENTRYPOINT = "http://${vm.tailnet}:${toString ports.victorialogs}";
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
