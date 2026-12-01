# nixarchy-omatheme

NixOS integration for an Omarchy-compatible runtime theme engine.

`nixarchy-omatheme` packages [Omarchroma](https://github.com/NobleDoodle/omarchroma)
for NixOS and exposes its live theme switching through a small NixOS module.
The Omarchy palette remains the runtime source of truth: selecting a theme
updates the running desktop immediately, while NixOS and Home Manager still
declare the packages, hooks, service, and application defaults.

## Why this exists

Stylix is excellent at declaring a consistent theme during a NixOS rebuild.
Omarchy is excellent at changing a running desktop in one action. Stylix is
optional; this project connects both models when it is available and provides
the same runtime path when it is not:

- Stylix remains the declarative template for supported application targets.
- Omarchy's theme engine owns the active palette and live reload event.
- The NixOS module installs the engine, daemon, Omarchy plugin, and hooks.
- Applications that cannot reload still receive their declarative Stylix
  configuration on the next rebuild or through their normal reload mechanism.
- Nixarchy's offline ISO works without importing or installing Stylix.

This is intentionally a NixOS module, not a second desktop configuration
system.

## Add it to a flake

```nix
{
  inputs.nixarchy-omatheme.url = "github:olafkfreund/nixarchy-omatheme/v0.1.0";

  outputs = { self, nixpkgs, home-manager, nixarchy-omatheme, ... }:
    nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        home-manager.nixosModules.home-manager
        nixarchy-omatheme.nixosModules.default
        {
          programs.nixarchyThemeEngine = {
            enable = true;
            user = "olafkfreund";
          };
        }
      ];
    };
}
```

For Nixarchy installations, use the dedicated module. It imports the generic
engine and enables it when the Nixarchy desktop is enabled, using
`programs.nixarchy.user` when set:

```nix
{
  imports = [ nixarchy-omatheme.nixosModules.nixarchy ];

  programs.nixarchy.enable = true;
  programs.nixarchy.user = "olafkfreund";
}
```

This path does not import or install Stylix. It is suitable for the Nixarchy
offline ISO.

The module installs `hyprchromad` as a user service and places the Omarchy
plugin and theme hooks under the selected user's Home Manager configuration.
At graphical-session startup it rescans and enables the Omarchroma bar widget
through Omarchy Shell's plugin registry, preserving the user's existing bar
layout.
Apply it with the normal NixOS workflow:

```sh
nixos-rebuild switch --flake .
omarchy theme set nord
```

The theme command is runtime-only. It does not require a rebuild or a second
declarative theme definition.

## Omarchroma 4.2.0

The package tracks Omarchroma 4.2.0. What it changes on NixOS:

- **Thunderbird:** a new runtime target. Set `programs.nixarchyThemeEngine.targets.thunderbird`
  to `false` to turn it off. It is on by default.
- **Vesktop (Discord):** a runtime target, on by default
  (`programs.nixarchyThemeEngine.targets.vesktop`). It keeps one block in
  Vesktop's `quickCss.css`. If Home Manager manages that file, the write fails
  and the target reports `failed`.
- **Qt/KDE:** `programs.nixarchyThemeEngine.targets.qtKde` now defaults to
  `false`. Omarchy 4.6 and later (current Nixarchy) theme Qt themselves, and
  Omarchroma refuses the target there; setting it to `true` gives an evaluation
  warning, and `hyprchromad` still starts. Turning it off reverts earlier
  Qt/KDE changes at the next service start. Set it to `true` only on an older
  Omarchy.
- **GTK4/libadwaita:** apps restyle live, without a restart.
- **Theme packages:** the GTK target installs `adw-gtk3`. The Qt/KDE target,
  when on, installs Breeze icons.
- **Theme hook:** it hands the sync to the `hyprchromad` service and returns
  at once. The terminal, shell, and editor renderers run inside that sync.
- **Stale apps:** Omarchroma lists apps that need a restart, with a Dismiss
  button. `restartMode` stays at upstream's default, `off`.
- **Service limits:** `hyprchromad` runs with memory, task, and CPU weight limits.
- **Icons:** opt in with `programs.nixarchyThemeEngine.icons.enable = true`.
  That installs the Yaru icon theme and builds the engine with Pillow, NumPy
  and librsvg. The default set is Adwaita, and Yaru is available. For the
  Reversal set (about 1.1 GiB), also set
  `programs.nixarchyThemeEngine.icons.reversal.enable = true`; without it, a
  stored Reversal choice falls back to Adwaita. The option only makes Icons
  available; turn it on in the panel's Icons page. It is off until you do.
  Icons treats
  `/nix/store` as a trusted source for app covers. Removing the option
  reverts Icons by itself at the next `hyprchromad` start. Before going back
  to an omatheme version from before Icons, switch Icons off in the panel:
  those versions cannot undo it.

Not packaged:

- **Arch setup installer and uninstaller:** the NixOS module replaces them.
- **File manager choice (Folio or Nautilus):** not supported on NixOS yet; the
  panel does not show it.

## First release

`v0.1.0` is the first versioned release. Pin it in production flakes for a
reproducible runtime engine:

```sh
nix flake lock --update-input nixarchy-omatheme
nixos-rebuild switch --flake .
```

The release is verified through the flake checks and runtime tests for both
module paths:

- Stylix imported and detected automatically.
- Stylix absent, including the Nixarchy offline-ISO path.
- Live palette switching without a NixOS rebuild.
- GTK, Qt, shell, terminal, browser, Electron, Vim, and Neovim targets where
  the target matrix marks runtime support.

Alacritty is handled at the ownership boundary: if Home Manager or Stylix
created `~/.config/alacritty/alacritty.toml` as a symlink, activation copies
its generated contents to a regular user-owned file before Omarchy theme hooks
run. Runtime imports continue to point at mutable files under
`~/.config/omarchy/runtime/`, so a theme switch does not try to write into the
Nix store.

## Theme integration modes

The default mode detects whether the Stylix NixOS module is imported:

```nix
programs.nixarchyThemeEngine.stylix.mode = "auto";
```

Use `runtime` to ignore Stylix, or `stylix` to require it explicitly:

```nix
programs.nixarchyThemeEngine.stylix.mode = "runtime";
```

Detection happens during Nix evaluation through the presence of Stylix's module
options. It does not depend on a Stylix executable or an installed package.

## Editors

Neovim (including LazyVim) and Vim follow live theme switches in a running
session, usually within a second. The module installs a small watcher under
`~/.local/share/nvim/site` and `~/.vim/pack`; it never writes to your editor
config.

- **Startup:** your config wins. The desktop theme is applied at startup only
  when your config sets no colorscheme and no `Normal` colours (LazyVim's
  `habamax` fallback for a missing theme plugin counts as unset).
- **Live switch:** when the theme's Neovim plugin is installed, LazyVim
  reloads it with the new options; otherwise the palette-derived `omarchy`
  colorscheme is used. Nothing is installed or fetched.
- **Palette-only changes** (the palette changes but the theme's
  `neovim.lua` does not) use `omarchy`.
- **Vim** needs `+timers` to follow live, and only applies colours where it
  can show them: a GUI, `set termguicolors`, or a terminal that sets
  `COLORTERM=truecolor`.
- `:OmarchyThemeReload` re-applies the current theme by hand.
- Home Manager `programs.neovim` is checked; NixVim and nvf are best-effort.
- Restart open editors once after the first deploy so the watcher loads.

## Stylix boundary

Keep Stylix enabled for its supported targets and generated application
configuration. Use the runtime engine for palette changes and live reloads.
The intended ownership split is documented in
[`docs/target-matrix.md`](docs/target-matrix.md) and
[`docs/stylix-integration.md`](docs/stylix-integration.md).

When a target needs the active runtime palette, import the generated colors
through an explicit file or template boundary rather than duplicating color
values in Nix. This keeps rebuild-time declarations reproducible while letting
the Omarchy engine update runtime files atomically.

When Stylix is absent, the runtime engine renders those files itself from the
active Omarchy palette. The daemon, hooks, menu plugin, and application target
behavior remain the same.

The current runtime integrations include GTK, Qt/KDE (before Omarchy 4.6), Dark
Reader, Pear Desktop, Vesktop, Starship, Bash, Zsh, Fish, Alacritty, Kitty, Foot, Ghostty, and opt-in Flatpak
support. Shell hooks and terminal wrappers preserve
Stylix/Home Manager settings while importing mutable files under
`~/.config/omarchy/runtime/`.

VS Code is available as an opt-in Electron adapter:

```nix
programs.nixarchyThemeEngine.electron.apps.vscode.enable = true;
```

It updates `workbench.colorCustomizations` while preserving the rest of
`settings.json`. Other Electron applications remain unsupported until their
configuration ownership and reload behavior are verified. The runtime status
file records VS Code as unavailable, restart-required, or refused when its
settings boundary cannot be safely used; Discord is explicitly unsupported
and is never modified. The registry also reports Slack and Obsidian as
unsupported because their theme state is workspace- or vault-scoped rather
than a verified global settings boundary.

## Development

```sh
nix flake check
nix fmt
nix build .#hyprchroma
nix build .#omarchroma-plugin
```

The flake check evaluates the NixOS/Home Manager module. The package checks
validate the patched runtime scripts and plugin manifest. Upstream's test
suite remains available in the source repository.

## Status

The package and module boundary are stable for the `v0.1.0` release. The
application target matrix will grow as each runtime integration is verified.

## License

The integration code is provided under the project license. The packaged
Omarchroma assets retain their upstream license and attribution.
