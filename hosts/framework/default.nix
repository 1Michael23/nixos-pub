{
  config,
  pkgs,
  lib,
  inputs,
  options,
  ...
}:

let
  # nixpkgs signs every module with a per-module certificate (kmodigest) and
  # aggregates them into modules.cer, but the plain kernel output never has
  # them inserted, so lockdown rejects every module load -- including the
  # initrd's dm_crypt, which makes the machine unbootable. rebuildImage runs
  # scripts/insert-sys-cert and relinks the boot image; it does not recompile
  # the kernel.
  signedKernel = config.boot.kernelPackages.rebuildImage {
    target = config.system.boot.loader.kernelFile;
    inherit (config.system) modulesTree;
  };

  # The stock bgrt theme puts the password dialog at 38.2% of the screen,
  # which overlaps the firmware Framework wordmark. Keep the firmware
  # background and NixOS spinner, but move the dialog below the logo.
  plymouthFrameworkTheme = pkgs.runCommand "plymouth-bgrt-framework" { } ''
    mkdir -p $out/share/plymouth/themes/bgrt-framework
    sed 's/^DialogVerticalAlignment=.*/DialogVerticalAlignment=.65/' \
      ${config.boot.plymouth.package}/share/plymouth/themes/bgrt/bgrt.plymouth \
      > $out/share/plymouth/themes/bgrt-framework/bgrt-framework.plymouth
  '';
in
{
  imports = [
    ./hardware-configuration.nix
    ./networking.nix
    ./storage.nix
    ./wireguard.nix
    ./hardening.nix
    ./llama.nix
    ./secrets.nix
    ../../roles/system/desktop-niri.nix
    ../../modules/system/virtualization/libvirtd.nix
    ../../modules/system/browsers.nix
    ../../modules/system/services/usbguard.nix
    ../../modules/system/theme/fonts.nix
    ../../modules/system/observability/journal-upload.nix

    inputs.lanzaboote.nixosModules.lanzaboote
    inputs.nix-mineral.nixosModules.nix-mineral
    inputs.nixos-hardware.nixosModules.framework-13-7040-amd
  ];

  home-manager.users.michael = import ../../users/michael/home.nix;

  home-manager.extraSpecialArgs = {
    inherit inputs;
    tf2Nix = inputs.tf2-nix;
    firefox-addons = inputs.firefox-addons.packages.${pkgs.stdenv.hostPlatform.system};
    vscodeExtensions = inputs.nix-vscode-extensions.extensions.${pkgs.stdenv.hostPlatform.system};
  };

  system.stateVersion = "25.05";

  environment.systemPackages = with pkgs; [
    ddcutil
    powertop
    sbctl
  ];

  boot = {
    loader.systemd-boot.enable = lib.mkForce false;

    lanzaboote = {
      enable = true;
      pkiBundle = "/var/lib/sbctl";
    };

    # Graphical boot splash. `bgrt` uses the firmware Framework logo exported
    # via BGRT and draws the NixOS spinner over it. Plymouth also owns the
    # cryptroot passphrase prompt in the systemd initrd.
    plymouth = {
      enable = true;
      theme = "bgrt-framework";
      themePackages = [ plymouthFrameworkTheme ];
    };

    tmp = {
      useTmpfs = true;
      tmpfsSize = "50%";
    };

    initrd.luks.devices = {
      cryptroot = {
        device = "/dev/disk/by-uuid/9d569fca-69ea-4d85-a2f1-ce9a09959d9c";
        allowDiscards = true;
      };
    };

    # nvme0n1p2 (uuid ad86da8e-163e-49b1-a995-c644083b2aba) is still a LUKS
    # container from the old hibernate-on-encrypted-swap setup. It is left
    # untouched and unused so hibernation can be restored without repartitioning.

    # The 760M has only a 512 MiB UMA carveout and the desktop sits near it, so
    # the kernel put some scanout buffers in GTT. Those scanned out as solid
    # white while the cursor plane kept working and screenshots were correct;
    # only a reboot cleared it. Force scanout buffers into visible VRAM.
    kernelParams = [
      "amdgpu.sg_display=0"
      # nixpkgs enables the lockdown LSM but not its Secure Boot trigger, so
      # request the strongest mode explicitly. Requires Secure Boot (lanzaboote
      # signs the kernel) and blocks unsigned modules, /dev/mem, kexec and
      # kernel profiling. Revert if a needed module fails to load at boot.
      "lockdown=confidentiality"
      # gpt-auto sees nvme0n1p2 (still typed "Linux swap") and generates a
      # systemd-cryptsetup@swap unit whose passphrase prompt blocks
      # cryptsetup.target, stalling sysinit and any polkit/run0 switch. Root is
      # unlocked from the initrd and /efi comes from fstab, so nothing needs it.
      "systemd.gpt_auto=0"
      # Hide routine boot chatter behind Plymouth. Keep loglevel=4 so warnings
      # and errors are captured for Plymouth's Esc details view; do not use
      # nix-mineral's quiet-boot option because it also sets
      # boot.initrd.verbose, which was removed.
      "quiet"
      "udev.log_level=3"
    ];
  };

  # The kernel image with the module-signing certificates inserted, otherwise
  # lockdown has no trusted key and refuses every module.
  system.systemBuilderCommands = lib.mkAfter ''
    ln -sf -- ${signedKernel}/${config.system.boot.loader.kernelFile} $out/kernel
  '';

  # Point the bootspec at the same image. lanzaboote builds the UKI from
  # boot.json, and bootspec hardcodes boot.kernelPackages.kernel there, so
  # relinking $out/kernel alone is silently ignored. Reuse the stock writer and
  # rewrite only the kernel field once it has run.
  boot.bootspec.writer = lib.mkForce ''
    ${options.boot.bootspec.writer.default}
    ${lib.getExe pkgs.jq} --arg kernel "${signedKernel}/${config.system.boot.loader.kernelFile}" \
      '."org.nixos.bootspec.v1".kernel = $kernel' $out/boot.json > $out/boot.json.tmp
    mv $out/boot.json.tmp $out/boot.json
  '';

  # No disk swap: hibernation is gone, and suspend to RAM needs none.
  # hardware-configuration.nix still declares the old LUKS swap partition by
  # UUID, so force it off here rather than editing the generated file.
  swapDevices = lib.mkForce [ ];

  # Compressed RAM swap, so short memory spikes are absorbed without touching
  # the disk. This is the only swap on the machine.
  zramSwap = {
    enable = true;
    memoryPercent = 25;
  };

  documentation = {
    enable = true;
    man.enable = true;
    doc.enable = false;
    info.enable = false;
    nixos.enable = false;
  };

  nix = {
    settings = {
      max-jobs = "auto";
      cores = 0;
      keep-outputs = true;
      keep-derivations = true;
      auto-optimise-store = true;
      download-buffer-size = 268435456;

      experimental-features = [
        "nix-command"
        "flakes"
      ];
    };

    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
      persistent = true;
    };

    optimise.automatic = true;
  };

  systemd = {
    # Noctalia launches apps as systemd services, so let oomd kill the
    # offending app slice (e.g. llama.cpp) instead of the whole session.
    oomd.enableUserSlices = true;

    settings.Manager.DefaultTimeoutStopSec = "15s";
    user.settings.Manager.DefaultTimeoutStopSec = "15s";

    services.battery-charge-limit = {
      description = "Cap battery charge at 80%";
      wantedBy = [ "multi-user.target" ];
      after = [ "systemd-modules-load.service" ];
      unitConfig.ConditionPathExists = "/sys/class/power_supply/BAT1/charge_control_end_threshold";
      serviceConfig.Type = "oneshot";
      script = "echo 80 > /sys/class/power_supply/BAT1/charge_control_end_threshold";
    };
  };

  services = {
    logind.settings.Login = {
      HandleLidSwitch = "suspend";
      HandleLidSwitchExternalPower = "suspend";
      HandleLidSwitchDocked = "ignore";
      HandlePowerKey = "suspend";
      HandleSuspendKey = "suspend";
      HandleHibernateKey = "ignore";
      HandlePowerKeyLongPress = "poweroff";
    };

    blueman.enable = true;

    fprintd.enable = true;
    fwupd.enable = true;

    power-profiles-daemon.enable = true;

    # The critical-battery default is HybridSleep, which needs swap space for
    # a hibernation image. There is no swap anymore, so power off instead.
    upower.criticalPowerAction = "PowerOff";

    udev = {
      extraRules = ''
        KERNEL=="renderD*", GROUP="render", MODE="0660"
        KERNEL=="card*",   GROUP="video",  MODE="0660"
        KERNEL=="kfd",     GROUP="render", MODE="0660"

        # Keychron Q1 HE (HID access for WebHID); scope to the vendor so other
        # raw HID devices are not exposed to every user.
        SUBSYSTEM=="hidraw", ATTRS{idVendor}=="3434", TAG+="uaccess"
      '';
      packages = with pkgs; [
        logitech-udev-rules
        keychron-udev-rules
      ];
    };
  };

  environment.etc."libinput/local-overrides.quirks".text = ''
    [Logitech G502 X Plus disable hi-res scroll]
    MatchName=*G502 X PLUS*
    MatchUdevType=mouse
    AttrEventCode=-REL_WHEEL_HI_RES;-REL_HWHEEL_HI_RES;
  '';

  hardware = {
    bluetooth = {
      enable = true;
      powerOnBoot = true;
      settings = {
        General = {
          Experimental = true;
          FastConnectable = true;
        };
        Policy = {
          AutoEnable = true;
        };
      };
    };
    framework = {
      laptop13.audioEnhancement.enable = true;
    };
    # i2c-dev for DDC/CI brightness control of the external monitor.
    i2c.enable = true;
    sane.enable = true; # scanning support
    amdgpu.opencl.enable = true;

    # nixos-hardware disables PSR on Framework AMD as a hang workaround.
    # Testing whether the current BIOS/kernel is stable with it on; revert this
    # commit on display freezes.
    amdgpu.dcDebugMask.disablePsr = false;
  };

  programs = {
    steam = {
      enable = true;
      remotePlay.openFirewall = true;
      dedicatedServer.openFirewall = false;
      localNetworkGameTransfers.openFirewall = true;
    };
    wireshark.enable = true;
    gamescope.enable = true;
    gamemode.enable = true;
    solaar = {
      enable = true;
      userService.enable = true;
    };
  };

  powerManagement = {
    enable = true;
    resumeCommands = ''
      if [ -w /sys/class/power_supply/BAT1/charge_control_end_threshold ]; then
        echo 80 > /sys/class/power_supply/BAT1/charge_control_end_threshold
      fi
    '';
  };

  # Laptop: slow the 3s retry so a dead tailnet link doesn't spin upload
  # constantly; it resumes when the tailnet is back.
  systemd.services.systemd-journal-upload.serviceConfig.RestartSec = lib.mkForce "60s";

  users.mutableUsers = true;
  users.users.michael = {
    isNormalUser = true;
    uid = 1000; # keep the CIFS/NFS mounts below stable across rebuilds
    extraGroups = [
      "wheel"
      "networkmanager"
      "audio"
      "video"
      "render"
      "libvirtd"
      "wireshark"
      "dialout"
      "scanner"
      "lp" # printing stuff
      "i2c" # ddcutil
    ];

    shell = pkgs.fish;
  };

}
