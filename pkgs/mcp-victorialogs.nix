# Not in nixpkgs (checked 2026-12), so vendored here. The Grafana MCP server
# cannot query the VictoriaLogs datasource: its only log tools speak Loki and
# return an empty result, not an error. This one speaks LogsQL to VL directly
# and only calls VL's read-only query APIs.
{
  lib,
  buildGoModule,
  fetchFromGitHub,
}:

buildGoModule rec {
  pname = "mcp-victorialogs";
  version = "1.9.0";

  src = fetchFromGitHub {
    owner = "VictoriaMetrics";
    repo = "mcp-victorialogs";
    tag = "v${version}";
    hash = "sha256-esfd6Eg1j2BCgee1T5tiIdSPWVEBqhI4UGDKRFYyn3s=";
  };

  # Upstream commits its vendor/ tree.
  vendorHash = null;

  ldflags = [
    "-s"
    "-w"
  ];

  meta = {
    description = "Model Context Protocol server for VictoriaLogs";
    homepage = "https://github.com/VictoriaMetrics/mcp-victorialogs";
    license = lib.licenses.asl20;
    mainProgram = "mcp-victorialogs";
    platforms = lib.platforms.unix;
  };
}
