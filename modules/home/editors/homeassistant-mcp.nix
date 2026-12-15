# Read-only Home Assistant MCP server for OpenCode, over the HTTPS Home
# Assistant Cloud URL (HA's OAuth token endpoint must be HTTPS). The URL is a
# secret (sops, secrets/framework.yaml) and is read at config load time with
# OpenCode's `{file:path}` substitution. Imported on framework only (home.nix
# isLinux): no other host's sops file carries the URL.
{
  config,
  ...
}:

{
  sops.secrets.homeassistant-mcp-url = { };

  programs.opencode.settings.mcp.servers.homeassistant = {
    type = "remote";
    url = "{file:${config.sops.secrets.homeassistant-mcp-url.path}}";
  };
}
