{
  lib,
  pkgs,
  inputs,
  ...
}:

{
  environment.systemPackages = with pkgs; [
    pfetch-rs
    duf
    usbutils
    pciutils
    gdu
    screen
    tmux
  ];

  boot.kernelPackages = lib.mkDefault pkgs.linuxPackages_latest;

  imports = [
    inputs.nix-index-database.nixosModules.nix-index
    ../../modules/system/networking/tailscale.nix
    ../../modules/system/networking/ssh-server.nix
    ../../modules/system/users/authorized-keys.nix
  ];

  nix = {
    settings = {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      auto-optimise-store = true;
    };

    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
      persistent = true;
    };
  };

  programs = {
    fish.enable = true;
    nix-ld.enable = true;
    nix-index-database.comma.enable = true;
    nix-index.enable = true;
  };

  security.run0-sudo-shim.enable = true;
  security.allowUserNamespaces = true;

  time.timeZone = "Australia/Sydney";
  i18n.defaultLocale = "en_AU.UTF-8";

}
