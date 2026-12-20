{
  config,
  lib,
  pkgs,
  ...
}:

let
  home = config.home.homeDirectory;

  loginBoxSettings = {
    layout = "compact";
    background_color = "surface_container";
    background_opacity = 0.75;
    background_radius = 18.0;
    input_opacity = 1.0;
    input_radius = 6.0;
    center_password_text = false;
    show_caps_lock = true;
    show_keyboard_layout = true;
    show_login_button = true;
    show_media = true;
    show_password_reveal = true;
    show_session_buttons = true;
    show_unlock_hint = true;
    show_weather = true;
  };
in
{
  home = {
    packages = [
      pkgs.adw-gtk3
    ];

    # Seed a valid VS Code theme before Noctalia first renders its own.
    activation.noctaliaVscodeTheme = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      themeDir="${home}/.local/state/noctalia/vscode"
      themeFile="$themeDir/NoctaliaTheme-color-theme.json"
      run mkdir -p "$themeDir"
      if [ ! -s "$themeFile" ]; then
        run rm -f "$themeFile"
        run cp ${./noctalia/templates/vscode-fallback.json} "$themeFile"
      fi
    '';
  };

  programs.noctalia = {
    enable = true;
    systemd.enable = true;
    checkConfig = false;

    settings = {
      hooks =
        let
          ppctl = lib.getExe' pkgs.power-profiles-daemon "powerprofilesctl";
        in
        {
          battery_discharging = "${ppctl} set power-saver";
          battery_charging = "${ppctl} set balanced";
          # Fires when plugged in but not charging, e.g. holding at the 80% cap.
          battery_plugged = "${ppctl} set balanced";
        };

      shell = {
        font_family = "Inter";
        setup_wizard_enabled = false;
        telemetry_enabled = false;
        polkit_agent = true;
        clipboard_enabled = true;
        time_format = "{:%I:%M %p}";
        date_format = "{:%a %d %b}";
        niri_overview_type_to_launch_enabled = true;
        settings_show_advanced = true;
        settings_expand_all_groups = true;
        external_ip_enabled = true;
        corner_radius_scale = 2.0;
        launch_apps_as_systemd_services = true;

        animation = {
          enabled = true;
          speed = 2.0;
        };

        popup_shadows = false;

        screen_corners = {
          enabled = true;
          size = 30;
        };

        shadow.alpha = 0.0;

        session.show_shortcuts = false;

        launcher = {
          compact = true;
          default_view = "pinned";
          show_app_actions = true;
          pinned = [
            "Alacritty"
            "chromium-browser"
            "codium"
            "librewolf"
            "com.spotify.Client"
            "onlyoffice-desktopeditors"
            "com.orcaslicer.OrcaSlicer"
            "org.gnome.Nautilus"
          ];
          width = 800;
          providers.wallpaper = {
            prefix = "wall";
            global = false;
          };
        };

        panel = {
          clipboard_position = "bottom_left";
          control_center_position = "center";
          control_center_placement = "floating";
          floating_offset = 12;
          open_near_click_control_center = true;
          session_position = "center";
          shadow = false;
          transparency_mode = "glass";
          border_color = "primary";
          border_width = 3.0;
          wallpaper_placement = "floating";
          wallpaper_show_names = false;
        };

        screenshot = {
          save_to_file = true;
          directory = "${home}/Pictures/Screenshots";
          filename_pattern = "screenshot_%Y%m%d_%H%M%S";
          copy_to_clipboard = true;
          freeze_screen = true;
          annotate = true;
        };
      };

      theme = {
        mode = "dark";
        shell_mode = "follow";
        source = "wallpaper";
        wallpaper_scheme = "m3-content";
        sync_color_scheme = true;

        templates = {
          enable_builtin_templates = true;
          builtin_ids = [
            "alacritty"
            "gtk3"
            "gtk4"
            "niri"
            "qt"
          ];
          enable_community_templates = true;
          community_ids = [
            "ungoogled-chromium"
            "pywalfox"
          ];

          user.vscode = {
            input_path = "${./noctalia/templates/vscode.json}";
            output_path = "${home}/.local/state/noctalia/vscode/NoctaliaTheme-color-theme.json";
          };
        };
      };

      wallpaper = {
        enabled = true;
        directory = "${home}/Pictures/wallpapers";
        fill_mode = "crop";
        transition = [ ];
        transition_on_startup = false;

        default.path = "${home}/Pictures/wallpapers/film.png";
      };

      location = {
        latitude = -33.8688;
        longitude = 151.2093;
      };

      weather = {
        enabled = true;
        unit = "metric";
      };

      nightlight = {
        enabled = false;
        temperature_night = 4000;
      };

      brightness.enable_ddcutil = true;

      control_center = {
        width = 900;
        shortcuts = [
          { type = "wifi"; }
          { type = "bluetooth"; }
          { type = "caffeine"; }
          { type = "nightlight"; }
          { type = "notification"; }
          { type = "noctalia/screen_recorder:toggle"; }
        ];
      };

      plugins.enabled = [ "noctalia/screen_recorder" ];

      bar = {
        order = [ "default" ];

        default = {
          position = "top";
          enabled = true;
          thickness = 36;
          background_opacity = 0.5;
          compositor_blur = true;
          capsule = true;
          capsule_opacity = 0.8;
          concave_edge_corners = false;
          margin_edge = 3;
          margin_ends = 30;
          radius = 12;
          shadow = false;
          font_scale = 1.1;

          start = [
            "launcher"
            "workspaces"
          ];
          center = [ "active_window" ];
          end = [
            "media"
            "network"
            "bluetooth"
            "volume"
            "battery"
            "weather"
            "notifications"
            "tray"
            "control-center"
            "clock"
          ];

          dead_zone.actions = {
            left = "panel-toggle launcher";
          };

          # eDP-1 runs at 1.3x output scale; shrink the bar there so its
          # proportions match the 1.0x external monitor.
          monitor."eDP-1" = {
            match = "eDP-1";
            thickness = 30;
            scale = 0.9;
          };
        };
      };

      widget = {
        launcher = {
          glyph = "grid-dots";
        };

        active_window = {
          title_scroll = "on_hover";
          max_length = 220;
        };

        clock = {
          type = "clock";
          format = "{:%-I:%M %p}";
          tooltip_format = "{:%A, %d %B %Y}";
        };

        network = {
          vpn_status = "both";
          show_label = false;
        };

        media = {
          hide_when_idle = true;
          hide_when_no_media = true;
          album_art_only = true;
          art_size = 18;
        };

        volume = {
          peek = true;
        };

        tray = {
          drawer = true;
          drawer_columns = 3;
          drawer_item_size = 20;
        };

        control-center = {
          glyph = "adjustments-horizontal";
        };

        bluetooth = {
          hide_when_no_connected_device = true;
        };

        notifications = {
          hide_when_no_unread = true;
        };

        weather = {
          show_condition = false;
        };

        workspaces = {
          empty_color = "secondary";
          focused_color = "primary";
          urgent_color = "error";
        };
      };

      notification = {
        enable_daemon = true;
        position = "top_right";
        layer = "top";
        background_opacity = 0.75;
        follow_focused_output = true;
        max_visible = 4;
        history_retention_hours = 6;
      };

      osd = {
        enabled = true;
        position = "top_center";
        background_opacity = 0.75;
        follow_focused_output = true;
        kinds = {
          media = false;
          nightlight = false;
        };
      };

      lockscreen = {
        enabled = true;
        lock_before_suspend = true;
        fingerprint = true;
        blur_intensity = 1.0;
        blurred_desktop = true;
        tint_intensity = 0.2;
        transition = [ ];
        transition_duration = 300;
      };

      lockscreen_widgets = {
        enabled = true;
        schema_version = 2;
        widget_order = [
          "lockscreen-login-box@eDP-1"
          "clock_edp"
          "lockscreen-login-box@external"
          "clock_external"
        ];

        grid = {
          visible = true;
          cell_size = 16;
          major_interval = 4;
        };

        widget = {
          "lockscreen-login-box@eDP-1" = {
            type = "login_box";
            output = "eDP-1";
            cx = 867.5;
            cy = 890.0;
            box_width = 400.0;
            box_height = 70.0;
            rotation = 0.0;
            placement_width = 1735.0;
            placement_height = 1157.0;
            settings = loginBoxSettings;
          };

          clock_edp = {
            type = "clock";
            output = "eDP-1";
            cx = 867.5;
            cy = 120.0;
            box_width = 360.0;
            box_height = 120.0;
            settings.format = "{:%-I:%M %p}";
          };

          # Match the external ASUS by model so docking renumbering DP-9..
          # DP-12 does not move or drop its lock-screen widgets.
          "lockscreen-login-box@external" = {
            type = "login_box";
            output = "ASUS VP249";
            cx = 960.0;
            cy = 831.0;
            box_width = 400.0;
            box_height = 70.0;
            rotation = 0.0;
            placement_width = 1920.0;
            placement_height = 1080.0;
            settings = loginBoxSettings;
          };

          clock_external = {
            type = "clock";
            output = "ASUS VP249";
            cx = 960.0;
            cy = 120.0;
            box_width = 360.0;
            box_height = 120.0;
            settings.format = "{:%-I:%M %p}";
          };
        };
      };

      desktop_widgets.enabled = false;

      idle = {
        behavior = {
          lock = {
            enabled = true;
            timeout = 600;
            action = "lock";
          };

          "screen-off" = {
            enabled = true;
            timeout = 660;
            locked_timeout = 30; # after a manual lock, screen off in 30 s
            action = "screen_off";
          };

          # Battery only. Goes through Noctalia's session suspend, so a future
          # shell.session.power.suspend override applies here too.
          sleep = {
            enabled = true;
            timeout = 1200;
            action = "command";
            command = "${lib.getExe' pkgs.gnugrep "grep"} -q 1 /sys/class/power_supply/ACAD/online || ${lib.getExe config.programs.noctalia.package} msg session lock-and-suspend";
          };
        };
      };

      dock.enabled = false;
    };
  };

  # checkConfig only rejects fatal validation errors; Noctalia exits 0 for
  # warnings (unknown keys/enum values), so fail the build on those too.
  xdg.configFile."noctalia/config.toml".source = lib.mkForce (
    pkgs.runCommand "noctalia-config.toml" { } ''
      set -euo pipefail
      raw=${(pkgs.formats.toml { }).generate "noctalia-config.toml" config.programs.noctalia.settings}
      ${lib.getExe config.programs.noctalia.package} config validate "$raw" 2>&1 | tee validate.log
      if grep -q '^WARN' validate.log; then
        echo "Noctalia config validation produced warnings" >&2
        exit 1
      fi
      cp "$raw" "$out"
    ''
  );

  # Issue #4652: Noctalia may not exit on SIGTERM during shutdown.
  # This caps the wait; it does not fix the hang.
  systemd.user.services.noctalia.Service.TimeoutStopSec = "5s";
}
