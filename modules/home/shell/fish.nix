{
  lib,
  pkgs,
  ...
}:

{
  home.packages = with pkgs; [
    grc
    lsd
  ];

  programs = {
    fish = {
      enable = true;
      interactiveShellInit = ''
        set fish_greeting
        fish_add_path --path --move $HOME/.local/bin
        ${lib.optionalString pkgs.stdenv.hostPlatform.isDarwin "fish_add_path --path --move /opt/homebrew/bin"}
        set -gx SOPS_AGE_KEY_FILE ~/.config/sops/age/keys.txt
      '';
      shellAliases = {
        ls = "lsd --group-dirs first";
        ll = "lsd -l --group-dirs first";
        la = "lsd -A --group-dirs first";
        ff = "fastfetch";

      };
      plugins = [
        {
          name = "grc";
          inherit (pkgs.fishPlugins.grc) src;
        }
      ];

    };

    zoxide = {
      enable = true;
      enableFishIntegration = true;
    };

    direnv = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
      # NOTE broken on nix-darwin temporarily
      enable = true;
      nix-direnv.enable = true;
    };

    starship = {
      enable = true;
      enableFishIntegration = true;
      settings = {
        add_newline = false;
        format = "$username$hostname$directory$git_branch$nix_shell$cmd_duration$character";

        username = {
          show_always = false;
          format = "\\[[$user@]($style)";
          style_user = "bold green";
          style_root = "bold green";
        };

        hostname = {
          ssh_only = true;
          trim_at = ".";
          format = "[$hostname\\]]($style) ";
          style = "bold green";
        };

        cmd_duration = {
          min_time = 2000;
          format = "[$duration]($style) ";
          style = "dimmed yellow";
        };

        nix_shell = {
          symbol = "";
          format = "(nix) ";
          style = "dimmed blue";
        };

        directory = {
          style = "bold blue";
          truncation_length = 3;
          truncate_to_repo = false;
        };

        git_branch = {
          format = "($branch) ";
          style = "green";
          symbol = "";
        };

        character = {
          success_symbol = "[>](bold green)";
          error_symbol = "[>](bold red)";
        };
      };
    };
  };
}
