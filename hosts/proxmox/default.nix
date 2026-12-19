{
  pkgs,
  lib,
  inputs,
  ...
}:

let
  # Shared observability inventory; the VM also uploads its own journal to
  # the local VictoriaLogs (127.0.0.1 below).
  sources = import ../../modules/system/observability/sources.nix;
in
{
  imports = [
    ./disko.nix

    ./hardware-configuration.nix
    ./networking.nix
    ./secrets.nix
    ./storage.nix
    ./nvidia.nix
    ../../modules/system/services/media.nix
    ../../modules/system/services/crafty.nix
    ../../modules/system/services/hermes.nix
    ../../modules/system/observability/server.nix
    ../../modules/system/observability/grafana.nix

    inputs.disko.nixosModules.disko
    inputs.nixarr.nixosModules.default
  ];

  home-manager.users.michael = import ../../users/michael/home-server.nix;

  home-manager.extraSpecialArgs = {
    inherit inputs;
    vscodeExtensions = inputs.nix-vscode-extensions.extensions.${pkgs.stdenv.hostPlatform.system};
  };

  system.stateVersion = "25.05";

  boot = {
    # Pin the 6.12 LTS series for the NVIDIA legacy 580 driver.
    kernelPackages = lib.mkForce pkgs.linuxPackages_6_12;
    kernelModules = [ "virtio_balloon" ];
    loader.systemd-boot.enable = true;
    loader.efi.canTouchEfiVariables = true;
  };

  services = {
    qemuGuest.enable = true;
    spice-vdagentd.enable = true;
    fstrim = {
      enable = true;
      interval = "weekly";
    };
    tailscale.extraSetFlags = [
      "--advertise-exit-node"
      "--advertise-routes=10.30.0.0/24"
    ];
    iperf3 = {
      enable = true;
      openFirewall = true;
    };
    journald = {
      # Persist the journal so upload keeps history across reboots.
      settings.Journal.Storage = "persistent";
      # The stack runs here: upload straight to the local VictoriaLogs.
      upload = {
        enable = true;
        settings.Upload.URL = "http://127.0.0.1:${toString sources.ports.victorialogs}/insert/journald";
      };
    };
  };

  # Order upload after the log store it feeds; upstream RestartSec is 3s.
  systemd.services.systemd-journal-upload = {
    wants = [ "victorialogs.service" ];
    after = [ "victorialogs.service" ];
  };

  nix = {
    settings = {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      auto-optimise-store = true;
      trusted-users = [
        "root"
        "michael"
      ];

    };

    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
      persistent = true;
    };
  };

  users.mutableUsers = true;
  users.users.michael = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    shell = pkgs.fish;
    hashedPassword = "$6$NqzAOzKU/.yVE4Px$E85F4VjIXf66i7s47xT14iodJg0vhNuNZac/RUU8HWPpy1Zvby3u8.bdI/aGpYWFiknhzCLwoReopOPqjXYI1/";
  };

}
