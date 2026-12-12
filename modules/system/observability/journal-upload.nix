# Ship this host's journal to VictoriaLogs on the proxmox VM. The default
# URL uses the VM's tailnet address: the MagicDNS name `proxmox` is not
# usable here because mDNS resolves it to the LAN IP, whose firewall blocks
# 9428 from this host. The tailnet IP is stable for the VM's node identity.
# Hosts override the URL (the VM points at 127.0.0.1) or disable upload
# with lib.mkForce false.
{ lib, ... }:

let
  sources = import ./sources.nix;
  inherit (sources) ports;
in
{
  services.journald.upload = {
    enable = true;
    settings.Upload.URL = lib.mkDefault "http://100.87.46.109:${toString ports.victorialogs}/insert/journald";
  };
}
