{
  lib,
  pkgs,
  ...
}:

{
  #Source: https://saylesss88.github.io/nix/hardening_NixOS.html

  users.groups.netdev = { };
  services = {
    dbus.implementation = "broker";
    logrotate.enable = true;
    journald = {
      settings.Journal = {
        Storage = "persistent";
        SystemMaxUse = "1G";
      };
      # Laptop logs are sensitive and stay local (agents read them here). A
      # plain false, not mkForce, so any future import of a module that
      # enables upload fails evaluation with a conflict instead of shipping.
      upload.enable = false;
    };
  };

  nix-mineral = {
    enable = true;
    settings = {
      system.multilib = true; # NOTE disable when/if steam no longer needs it
      debug.quiet-boot = false;
      debug.coredump = false;
    };
    filesystems.enable = false;
    # The secureblue "unused-filesystems" combo blocks the CIFS client, which
    # hosts/framework/storage.nix needs for the /mnt/nas automount. Re-enable
    # only cifs and its MD4 helper (NTLM auth); everything else stays blocked.
    kernel-modules.disable = {
      cifs = false;
      cifs_md4 = false;
    };
  };

  # nix-mineral dropped its generic-machine-id default (now deprecated),
  # which silently removed /etc/machine-id and broke tpm2-setup, machined,
  # and libvirtd. Restore the previous id to keep secrets intact.
  environment.etc.machine-id.text = "b08dfa6083e7567a1921a715000001fb";

  # jitterentropy-rngd package ships a broken service unit:
  # 1. SystemCallFilter blocks @clock syscalls its own daemon needs (killed by SIGSYS).
  # 2. LimitMEMLOCK=0 but the jitterentropy library now calls mlock() on allocations.
  #    nix-mineral already provides system-wide hardening, so the extra seccomp is
  #    redundant. Fix both by clearing the filter and allowing memory locking.
  systemd.services.jitterentropy.serviceConfig = {
    # Use [ "" ] rather than [ ] to produce an empty SystemCallFilter= directive,
    # which is the systemd way to clear a list setting from upstream.
    SystemCallFilter = lib.mkForce [ "" ];
    # jitterentropy library 3.7+ calls mlock() in jent_zalloc().
    # Upstream package sets LimitMEMLOCK=0 for the old 1.2.x library that didn't need it.
    LimitMEMLOCK = lib.mkForce "8M";
  };

  # af_packet is a module (CONFIG_PACKET=m), not built in, and is only loaded
  # on demand when wpa_supplicant first calls socket(PF_PACKET). security.
  # lockKernelModules disables module loading ~30s after boot, so if that on-demand
  # load races past the lock, wpa_supplicant gets EAFNOSUPPORT for the whole boot.
  # Preload it explicitly so WiFi never depends on boot timing.
  boot.kernelModules = [
    "tun"
    "af_packet"
  ];

  environment.systemPackages = with pkgs; [
    kernel-hardening-checker
  ];

  security = {
    # Blocks kexec and other in-kernel image replacement. Hibernation used to
    # require this off; hibernation is gone, so enforce it.
    protectKernelImage = true;
    # Intentional: required for SD cards/removable media.
    lockKernelModules = false;

    forcePageTableIsolation = true;

    allowUserNamespaces = true;
    # Chromium uses the user-namespace sandbox; enable the SUID fallback only
    # if chrome://sandbox reports it is not sandboxed.

    allowSimultaneousMultithreading = true;
  };

}
