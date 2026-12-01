# Stylix integration

Stylix is optional. The runtime engine is the base integration and works on
plain NixOS and on the Nixarchy offline image without importing Stylix at all.
When the Stylix NixOS module is present, the engine can use it for declarative
configuration shape and rebuild-only targets, while still owning mutable files
that applications read after a theme switch.

## Module modes

```nix
programs.nixarchyThemeEngine.stylix.mode = "auto";
```

`auto` detects the Stylix NixOS module during evaluation. It selects the
Stylix integration when `options.stylix` exists and selects the runtime-only
integration otherwise. The other modes are explicit:

- `runtime` ignores Stylix, even when it is imported.
- `stylix` requires the Stylix NixOS module and fails evaluation if it is not
  imported.

Detection is based on imported NixOS module options, not on a command or a
package lookup. Stylix is a module, not a runtime executable.

The same declaration therefore works in both environments:

```nix
programs.nixarchyThemeEngine.enable = true;
```

The Nixarchy offline ISO does not need to add Stylix as an input. It receives
the same daemon, Omarchy hooks, plugin, runtime palette, and target adapters.
For that installation, import `nixosModules.nixarchy`; it connects the engine
to `programs.nixarchy.enable` and `programs.nixarchy.user` without adding a
Stylix dependency.

## Runtime targets

Hyprchroma currently synchronizes the targets it actually implements:

```nix
programs.nixarchyThemeEngine.targets = {
  gtk = true;
  qtKde = false;
  darkReader = true;
  pear = true;
  vesktop = true;
  flatpak = false;
  browsers = false;
};
```

`gtk`, `darkReader`, `pear` and `vesktop` are enabled by default. `qtKde` is
off: Omarchy 4.6 and later theme Qt themselves, and Omarchroma refuses the
target there. Vesktop reports `failed` when Home Manager manages its
`quickCss.css`. Flatpak is opt-in because it changes files through the desktop
portal and affects sandboxed applications.
The module applies these settings when the user service starts, then the
daemon follows subsequent Omarchy theme changes.

Browser synchronization is opt-in because it updates browser-owned profile
data. The engine packages Omarchroma's `plyvel` runtime dependency through
Nix, so enabling the browser target does not require pip. Set `browsers = true`
to synchronize supported profiles; open browsers may still report `next launch`
until their profile databases are unlocked.

Starship, Bash, Zsh, and Fish are enabled by default as well. Their shell
structure remains declarative, while mutable palette files under
`~/.config/omarchy/runtime` are refreshed on the next prompt event. Changing a
theme therefore does not require a rebuild.

GTK, and Qt/KDE when enabled, are synchronized through their native user
configuration files.
The active palette is also available at:

```text
~/.config/hyprchroma/palette.toml
```

The plugin can capture the current palette or restore the engine's captured or
stock state at runtime. These actions update user-owned state through
Hyprchroma and do not rewrite Stylix or Home Manager source files, so they do
not require a NixOS rebuild.

Kitty, Foot, and Ghostty use runtime include files rendered from the active
palette. Their declarative wrappers are copied to regular user-owned files
after Home Manager links the generation, so Omarchy and Hyprchroma never write
to the Nix store. Kitty can update running windows through remote control;
Ghostty can reload through its user service; Foot reports existing windows as
restart-required for arbitrary palette changes.

VS Code is an opt-in Electron adapter. It updates only generated entries in
`workbench.colorCustomizations`; other Electron applications are not modified
until a verified adapter exists. Electron states for VS Code, Discord, Slack,
and Obsidian are recorded in `~/.local/state/hyprchroma/electron.json`.
Discord, Slack, and Obsidian are explicitly reported as unsupported and remain
inert; Vesktop is covered by `targets.vesktop` instead.

## Import boundary

For an application with a native import option, keep the import in the
Stylix/Home Manager configuration and point it at a user-owned runtime file
created by a separate verified adapter. Hyprchroma does not create an Alacritty
runtime palette file in this release:

```nix
{ config, ... }:
{
  programs.alacritty.settings.general.import = [
    "${config.home.homeDirectory}/.config/omarchy/runtime/alacritty.toml"
  ];
}
```

The runtime engine may replace that file atomically. It must never replace the
Stylix-generated wrapper in the Nix store.

For Alacritty, the module copies a Home Manager/Stylix-generated symlink target
to a regular user-owned file after Home Manager finishes linking the generation.
This preserves the generated settings and imports while allowing an external
Omarchy hook or user-owned adapter to refresh its own imported file without a
permission error. A subsequent Home Manager activation recreates the wrapper
from the declarative source before the bridge copies it again. Existing
Alacritty windows still need the application’s normal restart/reload behavior.

## Ownership rules

- Do not use `home.file` or a Stylix target to generate the mutable runtime file.
- Do not make the runtime engine rewrite a file still owned by Home Manager.
- Prefer an application-native import over a wrapper.
- Use a symlink only when the application follows it reliably.
- Use a launch wrapper when the application accepts a config path or environment
  override.
- Disable the Stylix target when the engine must render the complete config.
- When Stylix is absent, use the runtime renderer for that target instead of
  adding a fake Stylix dependency.
- Keep GRUB, Plymouth, initrd, console, fonts, cursors, and icons rebuild-only.

## Reload semantics

Updating the imported file and updating the visible application are separate
checks. The engine reports the target as synchronized only after a supported
reload succeeds; otherwise it reports that the application must be restarted.
