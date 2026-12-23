{
  config,
  pkgs,
  lib,
  inputs,
  isLinux ? false,
  isDarwin ? false,
  ...
}:

{
  home = {
    username = "michael";
    homeDirectory = if isDarwin then "/Users/michael" else "/home/michael";
    stateVersion = "25.05";
  };

  sops = {
    age.keyFile = "${config.home.homeDirectory}/.config/sops/age/keys.txt";
    defaultSopsFile = if isDarwin then ../../secrets/mbp.yaml else ../../secrets/framework.yaml;
    secrets = lib.mkIf isLinux {
      grafana-mcp-token = { };
    };
  };

  home.packages =
    with pkgs;
    lib.optionals isLinux [
      imhex
      kicad
      onlyoffice-desktopeditors
      moonlight-qt
      papers
      trayscale
      jq
      bitwarden-cli
      gcr_3 # gcr-prompter: provides org.gnome.keyring.SystemPrompter for gnome-keyring
      wl-clipboard # provider for Neovim's clipboard=unnamedplus
    ];

  imports = [
    ../../roles/home/development.nix
    ../../roles/home/photography.nix
    ../../modules/home/editors/vscodium.nix
    ../../modules/home/editors/antigravity.nix
    ../../modules/home/shell/ssh.nix
    ../../modules/home/shell/gpg-agent.nix
    ../../modules/home/shell/fastfetch.nix

  ]
  ++ lib.optionals isDarwin [
    inputs.mac-app-util.homeManagerModules.default
    ../../modules/home/darwin/aerospace.nix
  ]
  ++ lib.optionals isLinux [
    ../../modules/home/editors/claude.nix
    ../../modules/home/editors/grafana-mcp.nix
    ../../modules/home/editors/victorialogs-mcp.nix
    ../../modules/home/editors/homeassistant-mcp.nix
    ../../modules/home/desktop/xdg.nix
    ../../modules/home/desktop/chromium.nix
    ../../modules/home/desktop/librewolf.nix
    ../../roles/home/pentesting.nix
    ../../roles/home/desktop-niri.nix
    ../../modules/home/personal/tf2-game.nix
  ];

  custom.pgp = {
    enable = true;
    defaultKey = "0xAABE0C32D79DFF9B";
  };

  programs.btop = {
    enable = true;
    settings = {
      color_theme = "TTY";
      theme_background = false;
      truecolor = true;
      proc_sorting = "cpu lazy";
      show_gpu = isLinux;
      update_ms = 500;
    };
  };

  services.gnome-keyring = lib.mkIf isLinux {
    enable = true;
  };

  home.sessionVariables = {
    EDITOR = "nvim";
    LANG = "en_AU.UTF-8";
    NH_FLAKE = "${config.home.homeDirectory}/dev/nixos-pub";
  }
  // lib.optionalAttrs isLinux {
    TERMINAL = "alacritty";

    # Keep these in the login/Home Manager environment rather than niri's
    # `environment {}` block: Noctalia runs as a systemd user unit and launches
    # apps through systemd, which does not inherit niri's child-only env.
    QT_QPA_PLATFORM = "wayland";
    MOZ_ENABLE_WAYLAND = "1";
    NIXOS_OZONE_WL = "1";
    AMD_VULKAN_ICD = "RADV";
    LIBVA_DRIVER_NAME = "radeonsi";
  };
}
