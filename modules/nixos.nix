{
  config,
  lib,
  options,
  pkgs,
  themeEngineSrc,
  ...
}:
let
  enginePackage = pkgs.callPackage ../pkgs/hyprchroma.nix {
    src = themeEngineSrc;
  };
  defaultPluginPackage = pkgs.callPackage ../pkgs/omarchroma-plugin.nix {
    src = themeEngineSrc;
    engine = cfg.package;
  };
  cfg = config.programs.nixarchyThemeEngine;
  stylixModuleImported = options ? stylix;
  resolvedThemeMode =
    if cfg.stylix.mode == "runtime" then
      "runtime"
    else if cfg.stylix.mode == "stylix" then
      "stylix"
    else if stylixModuleImported then
      "stylix"
    else
      "runtime";
  runtimeTargets = [
    {
      name = "gtk";
      enabled = cfg.targets.gtk;
    }
    {
      name = "qt-kde";
      enabled = cfg.targets.qtKde;
    }
    {
      name = "dark-reader";
      enabled = cfg.targets.darkReader;
    }
    {
      name = "pear";
      enabled = cfg.targets.pear;
    }
    {
      name = "flatpak";
      enabled = cfg.targets.flatpak;
    }
    {
      name = "browsers";
      enabled = cfg.targets.browsers;
    }
    {
      name = "thunderbird";
      enabled = cfg.targets.thunderbird;
    }
    {
      name = "vesktop";
      enabled = cfg.targets.vesktop;
    }
  ];
  targetCommands = map (
    target:
    # Omarchy 4.6 refuses an enabled qt-kde; that must not stop hyprchromad.
    lib.optionalString (target.name == "qt-kde" && target.enabled) "-"
    + "${cfg.package}/bin/hyprchroma --target=${target.name} --set-enabled=${lib.boolToString target.enabled} --quiet"
  ) runtimeTargets;
  shellTargetsEnabled =
    cfg.targets.starship || cfg.targets.bash || cfg.targets.zsh || cfg.targets.fish;
  editorTargetsEnabled = cfg.targets.neovim || cfg.targets.vim;
  # A plugin-heavy shell answers IPC slower than omarchy-shell's 2 s default
  # right after a switch, and every rescan makes it slower still, so the old
  # 30 x (rescan + 2 s call) loop could hold Home Manager for minutes (#45).
  pluginEnableScript = pkgs.writeShellScript "nixarchy-theme-engine-enable-plugin" ''
    set -u
    export OMARCHY_SHELL_IPC_TIMEOUT=15s

    plugin_id=io.github.nobledoodle.omarchroma
    placement='{"section":"right"}'

    if ! command -v omarchy-shell >/dev/null 2>&1; then
      echo "nixarchyThemeEngine: omarchy-shell not found" >&2
      exit 1
    fi

    if ${pkgs.jq}/bin/jq -e --arg id "$plugin_id" \
      '((.disabledPlugins // []) | index($id) | not) and ([.bar.layout[]?[]? | if type == "object" then .id else . end] | index($id) != null)' \
      "$HOME/.config/omarchy/shell.json" >/dev/null 2>&1; then
      exit 0
    fi

    omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
    delay=1
    for attempt in 1 2 3 4 5; do
      reply=$(omarchy-shell shell enablePlugin "$plugin_id" "$placement" 2>/dev/null || true)
      if [ "$reply" = ok ]; then
        exit 0
      fi
      if [ "$attempt" != 5 ]; then
        ${pkgs.coreutils}/bin/sleep "$delay"
        delay=$((delay * 2))
      fi
    done

    echo "nixarchyThemeEngine: Omarchy Shell did not enable $plugin_id after 5 attempts" >&2
    exit 1
  '';
in
{
  options.programs.nixarchyThemeEngine = {
    enable = lib.mkEnableOption "the Omarchy runtime theme engine";

    user = lib.mkOption {
      type = lib.types.str;
      default = "olafkfreund";
      description = "User whose Omarchy graphical session owns the theme engine.";
    };

    icons.enable = lib.mkEnableOption "icon recoloring (Adwaita, plus Yaru; builds the engine with its image helpers)";

    icons.reversal.enable = lib.mkEnableOption "the Reversal icon set for Icons (about 1.1 GiB)";

    package = lib.mkOption {
      type = lib.types.package;
      default = enginePackage;
      description = "Package providing the hyprchroma runtime engine.";
    };

    pluginPackage = lib.mkOption {
      type = lib.types.package;
      default = defaultPluginPackage;
      description = "Omarchy bar plugin for the runtime theme engine.";
    };

    managePlugin = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Install the Omarchroma plugin files through this module. Set to false
        when another declarative owner, such as Nixarchy's default plugin set,
        installs the same manifest. The runtime enablement service remains
        active when this is false.
      '';
    };

    stylix.mode = lib.mkOption {
      type = lib.types.enum [
        "auto"
        "runtime"
        "stylix"
      ];
      default = "auto";
      description = ''
        Theme integration mode. "auto" uses Stylix when its NixOS module is
        imported and otherwise uses the runtime engine. "runtime" ignores
        Stylix. "stylix" requires the Stylix NixOS module to be imported.
      '';
    };

    targets = {
      gtk = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Synchronize GTK and GNOME colors at runtime.";
      };

      qtKde = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Synchronize Qt and KDE colors at runtime. Omarchy 4.6 and later (current Nixarchy) theme Qt themselves, and Omarchroma refuses this there.";
      };

      darkReader = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Synchronize installed Dark Reader browser extensions.";
      };

      pear = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Synchronize Pear Desktop when it is installed.";
      };

      flatpak = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Synchronize Flatpak applications using the portal.";
      };

      browsers = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Synchronize supported browser profiles at next launch.";
      };

      thunderbird = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Synchronize Thunderbird profiles at runtime.";
      };

      vesktop = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Synchronize Vesktop (Discord) QuickCSS at runtime.";
      };

      kitty = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Render and reload Kitty's runtime theme file.";
      };

      foot = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Render Foot's runtime theme file.";
      };

      ghostty = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Render and reload Ghostty's runtime theme file.";
      };

      starship = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Point Starship at the themed runtime config. Needs a shell target (bash, zsh or fish) to load it. When false, shells keep their own STARSHIP_CONFIG.";
      };

      bash = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Load runtime theme colors in Bash prompts.";
      };

      zsh = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Load runtime theme colors in Zsh prompts.";
      };

      fish = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Load runtime theme colors in Fish prompts.";
      };

      neovim = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Follow live desktop theme changes in Neovim and LazyVim; applies at startup only when no colorscheme is set.";
      };

      vim = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Synchronize Vim highlight groups at runtime.";
      };
    };

    electron = {
      apps.vscode.enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Synchronize VS Code color customizations at theme changes.";
      };
    };
  };

  # Home Manager owns every user-facing file and user service in this module.
  # Keep the NixOS option surface importable on its own; Nixarchy evaluates its
  # system module independently before a host adds Home Manager.
  config = lib.mkIf (cfg.enable && options ? home-manager) {
    # A host module (nixarchy) sets `package` with mkDefault, which outranks an
    # option default, so withIcons is set here one step above it. A user's own
    # `package` still wins. Why: plan/2026-11-17-66-icons.md, deviation D4.
    programs.nixarchyThemeEngine.package = lib.mkIf cfg.icons.enable (
      lib.mkOverride 999 (enginePackage.override { withIcons = true; })
    );

    assertions = [
      {
        assertion = cfg.stylix.mode != "stylix" || stylixModuleImported;
        message = "programs.nixarchyThemeEngine.stylix.mode = \"stylix\" requires the Stylix NixOS module to be imported";
      }
    ];

    warnings = lib.optional cfg.targets.qtKde "programs.nixarchyThemeEngine.targets.qtKde: Omarchy 4.6 and later theme Qt themselves; Omarchroma refuses this target there.";

    home-manager.users.${cfg.user} = {
      home.packages = [
        cfg.package
        pkgs.coreutils
        pkgs.gnugrep
        pkgs.gnused
      ]
      ++ lib.optional cfg.targets.gtk pkgs.adw-gtk3
      ++ lib.optional cfg.targets.qtKde pkgs.kdePackages.breeze-icons
      ++ lib.optional (cfg.icons.enable && cfg.icons.reversal.enable) (
        pkgs.reversal-icon-theme.override { colorVariants = [ "all" ]; }
      )
      ++ lib.optional cfg.icons.enable pkgs.yaru-theme;

      xdg.dataFile = lib.mkIf cfg.targets.neovim {
        "nvim/site/plugin/nixarchy-theme.lua".source =
          "${cfg.package}/share/hyprchroma/editors/nixarchy-theme.lua";
        "nvim/site/colors/omarchy.lua".source = "${cfg.package}/share/hyprchroma/editors/omarchy.lua";
      };

      home.file = {
        ".config/omarchy/hooks/theme-set.d/hyprchroma" = {
          source = "${cfg.package}/share/hyprchroma/hooks/hyprchroma";
          executable = true;
        };
        ".config/omarchy/hooks/font-set.d/hyprchroma" = {
          source = "${cfg.package}/share/hyprchroma/hooks/hyprchroma";
          executable = true;
        };
      }
      // lib.optionalAttrs cfg.targets.vim {
        ".vim/pack/nixarchy/start/nixarchy-theme/plugin/nixarchy-theme.vim" = {
          source = "${cfg.package}/share/hyprchroma/editors/nixarchy-theme.vim";
        };
        ".vim/pack/nixarchy/start/nixarchy-theme/colors/omarchy.vim" = {
          source = "${cfg.package}/share/hyprchroma/editors/omarchy.vim";
        };
      }
      // lib.optionalAttrs cfg.electron.apps.vscode.enable {
        ".config/omarchy/hooks/theme-set.d/hyprchroma-electron-vscode" = {
          text = ''
            #!/bin/sh
            exec ${cfg.package}/lib/hyprchroma/hyprchroma-electron vscode
          '';
          executable = true;
        };
      };

      programs.bash.bashrcExtra = lib.mkIf cfg.targets.bash (
        lib.mkAfter ''
          _hyprchroma_shell_refresh() {
            local file="$HOME/.config/omarchy/runtime/shell-theme.sh"
            local stamp
            [ -r "$file" ] || return 0
            stamp=$(${pkgs.coreutils}/bin/stat -c %Y -- "$file" 2>/dev/null) || return 0
            if [ "''${HYPRCHROMA_SHELL_STAMP:-}" != "$stamp" ]; then
              ${
                if cfg.targets.starship then
                  ''. "$file"''
                else
                  "local starship_set=\${STARSHIP_CONFIG+x} starship_saved=\${STARSHIP_CONFIG-}\n    . \"$file\"\n    if [ -n \"$starship_set\" ]; then STARSHIP_CONFIG=$starship_saved; else unset STARSHIP_CONFIG; fi"
              }
              HYPRCHROMA_SHELL_STAMP="$stamp"
            fi
          }
          case ";''${PROMPT_COMMAND:-};" in
            *";_hyprchroma_shell_refresh;"*) ;;
            *) PROMPT_COMMAND="_hyprchroma_shell_refresh''${PROMPT_COMMAND:+;$PROMPT_COMMAND}" ;;
          esac
        ''
      );

      programs.zsh.initContent = lib.mkIf cfg.targets.zsh (
        lib.mkAfter ''
          function _hyprchroma_shell_refresh() {
            local file="$HOME/.config/omarchy/runtime/shell-theme.sh"
            local stamp
            [[ -r "$file" ]] || return 0
            stamp=$(${pkgs.coreutils}/bin/stat -c %Y -- "$file" 2>/dev/null) || return 0
            if [[ "''${HYPRCHROMA_SHELL_STAMP:-}" != "$stamp" ]]; then
              ${
                if cfg.targets.starship then
                  ''source "$file"''
                else
                  "local starship_set=\${STARSHIP_CONFIG+x} starship_saved=\${STARSHIP_CONFIG-}\n    source \"$file\"\n    if [ -n \"$starship_set\" ]; then STARSHIP_CONFIG=$starship_saved; else unset STARSHIP_CONFIG; fi"
              }
              HYPRCHROMA_SHELL_STAMP="$stamp"
            fi
          }
          autoload -Uz add-zsh-hook
          add-zsh-hook -d precmd _hyprchroma_shell_refresh 2>/dev/null
          add-zsh-hook precmd _hyprchroma_shell_refresh
        ''
      );

      programs.fish.interactiveShellInit = lib.mkIf cfg.targets.fish (
        lib.mkAfter ''
          function _hyprchroma_shell_refresh --on-event fish_prompt
            set -l file "$HOME/.config/omarchy/runtime/shell-theme.fish"
            test -r "$file"; or return
            ${
              if cfg.targets.starship then
                ''source "$file"''
              else
                "set -l starship_saved $STARSHIP_CONFIG\n  set -q STARSHIP_CONFIG; and set -l starship_set 1\n  source \"$file\"\n  if set -q starship_set; set -gx STARSHIP_CONFIG $starship_saved; else; set -e STARSHIP_CONFIG; end"
            }
          end
        ''
      );

      home.activation.nixarchyThemeEnginePluginKick = lib.mkIf cfg.managePlugin {
        after = [ "reloadSystemd" ];
        before = [ ];
        data = ''
          if systemctl --user is-active --quiet graphical-session.target; then
            run systemctl --user start --no-block nixarchyThemeEnginePlugin.service || true
          fi
        '';
      };

      home.activation.nixarchyThemeEnginePlugin = lib.mkIf cfg.managePlugin {
        after = [ "linkGeneration" ];
        before = [ ];
        data = ''
          plugin_dir="$HOME/.config/omarchy/plugins/io.github.nobledoodle.omarchroma"
          run ${pkgs.coreutils}/bin/mkdir -p "$plugin_dir"
          for file in manifest.json BarWidget.qml Panel.qml README.md; do
            target="$plugin_dir/$file"
            if [ -L "$target" ]; then
              run ${pkgs.coreutils}/bin/rm -- "$target"
            fi
            run ${pkgs.coreutils}/bin/install -Dm644 "${cfg.pluginPackage}/$file" "$target"
          done
        '';
      };

      home.activation.nixarchyThemeEngineAlacritty = {
        after = [ "linkGeneration" ];
        before = [ ];
        data = ''
          alacritty_config="$HOME/.config/alacritty/alacritty.toml"
          if [ -L "$alacritty_config" ]; then
            generated_config=$(${pkgs.coreutils}/bin/readlink -f -- "$alacritty_config")
            if [ -f "$generated_config" ]; then
              temporary_config="$alacritty_config.nixarchy-tmp"
              run ${pkgs.coreutils}/bin/rm -f -- "$temporary_config"
              run ${pkgs.coreutils}/bin/install -Dm644 "$generated_config" "$temporary_config"
              run ${pkgs.coreutils}/bin/mv -f -- "$temporary_config" "$alacritty_config"
            fi
          fi
        '';
      };

      home.activation.nixarchyThemeEngineShell = lib.mkIf shellTargetsEnabled {
        after = [ "linkGeneration" ];
        before = [ "reloadSystemd" ];
        data = ''
          runtime_dir="$HOME/.config/omarchy/runtime"
          starship_config="$HOME/.config/starship.toml"
          starship_base="$runtime_dir/starship.base.toml"
          run ${pkgs.coreutils}/bin/mkdir -p "$runtime_dir"
          if [ -f "$starship_config" ]; then
            run ${pkgs.coreutils}/bin/install -Dm644 "$starship_config" "$starship_base"
          else
            run ${pkgs.coreutils}/bin/rm -f -- "$starship_base"
          fi
          if [[ ! -v DRY_RUN ]] \
            && ${cfg.package}/lib/hyprchroma/hyprchroma-palette --all >/dev/null 2>&1; then
            ${cfg.package}/bin/hyprchroma shell >/dev/null \
              || echo "nixarchy-omatheme: prompt render failed; it runs again at the next theme change" >&2
          fi
        '';
      };

      home.activation.nixarchyThemeEngineTerminals = {
        after = [ "linkGeneration" ];
        before = [ ];
        data = ''
          bridge_terminal_config() (
            config_path="$1"
            kind="$2"

            if [ -L "$config_path" ] || [ -e "$config_path" ]; then
              return 0
            fi
            if [ ! -x "${config.system.path}/bin/$kind" ] && [ ! -x "$newGenPath/home-path/bin/$kind" ]; then
              return 0
            fi

            ${pkgs.coreutils}/bin/mkdir -p -- "''${config_path%/*}"
            temporary_config=$(${pkgs.coreutils}/bin/mktemp -- "$config_path.XXXXXXXX")
            trap '${pkgs.coreutils}/bin/rm -f -- "$temporary_config"' EXIT
            case "$kind" in
              kitty) printf '%s\n' 'include ~/.config/omarchy/runtime/kitty.conf' ;;
              foot) printf '%s\n' '[main]' 'include=~/.config/omarchy/runtime/foot.ini' ;;
              ghostty) printf '%s\n' 'config-file = ~/.config/omarchy/runtime/ghostty.conf' ;;
            esac > "$temporary_config"
            ${pkgs.coreutils}/bin/chmod 0644 -- "$temporary_config"
            # Publish the complete file only if the destination is still absent.
            ${pkgs.coreutils}/bin/ln -T -- "$temporary_config" "$config_path" || [ -L "$config_path" ] || [ -e "$config_path" ]
          )

          ${lib.optionalString cfg.targets.kitty ''run bridge_terminal_config "$HOME/.config/kitty/kitty.conf" kitty''}
          ${lib.optionalString cfg.targets.foot ''run bridge_terminal_config "$HOME/.config/foot/foot.ini" foot''}
          ${lib.optionalString cfg.targets.ghostty ''run bridge_terminal_config "$HOME/.config/ghostty/config" ghostty''}
        '';
      };

      systemd.user.services.hyprchromad = {
        Unit = {
          Description = "Omarchy runtime theme synchronization";
          PartOf = [ "graphical-session.target" ];
          After = [ "graphical-session.target" ];
        };

        Service = {
          ExecStart = "${cfg.package}/bin/hyprchroma daemon";
          ExecStartPre =
            targetCommands
            ++ lib.optional shellTargetsEnabled "${cfg.package}/bin/hyprchroma shell"
            ++ lib.optional editorTargetsEnabled "${cfg.package}/bin/hyprchroma editors"
            ++ [ "${cfg.package}/bin/hyprchroma electron status" ]
            ++ lib.optional cfg.electron.apps.vscode.enable "${cfg.package}/lib/hyprchroma/hyprchroma-electron vscode"
            ++ lib.optional (
              !cfg.icons.enable
            ) "-${cfg.package}/bin/hyprchroma --target=icons --set-enabled=false --quiet --force";
          Environment = [ "NIXARCHY_THEME_ENGINE_MODE=${resolvedThemeMode}" ];
          Restart = "always";
          RestartSec = 2;
          RestartPreventExitStatus = 78;
          MemoryHigh = "1G";
          MemoryMax = "1536M";
          TasksMax = 128;
          CPUWeight = 1000;
          NoNewPrivileges = true;
          PrivateTmp = true;
          PrivateDevices = true;
          ProtectKernelTunables = true;
          ProtectKernelModules = true;
          ProtectControlGroups = true;
          ProtectHostname = true;
          ProtectClock = true;
          RestrictSUIDSGID = true;
          RestrictRealtime = true;
          RestrictNamespaces = true;
          RestrictAddressFamilies = [ "AF_UNIX" ];
          SystemCallArchitectures = "native";
          SystemCallFilter = [ "@system-service" ];
          LockPersonality = true;
        };

        Install.WantedBy = [ "graphical-session.target" ];
      };

      systemd.user.services.nixarchyThemeEnginePlugin = {
        Unit = {
          Description = "Enable the Omarchroma theme plugin";
          PartOf = [ "graphical-session.target" ];
          After = [ "graphical-session.target" ];
          # sd-switch must not start and wait for this oneshot during Home
          # Manager activation; the activation kick below queues it instead.
          X-SwitchMethod = "keep-old";
        };

        Service = {
          Type = "oneshot";
          ExecStart = pluginEnableScript;
          TimeoutStartSec = 90;
          Environment = [
            "PATH=/run/current-system/sw/bin:/etc/profiles/per-user/${cfg.user}/bin:${pkgs.coreutils}/bin"
          ];
        };

        Install.WantedBy = [ "graphical-session.target" ];
      };
    };
  };
}
