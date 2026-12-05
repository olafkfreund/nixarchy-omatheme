#!/usr/bin/env bash
set -euo pipefail

: "${HYPRCHROMA_PACKAGE:?HYPRCHROMA_PACKAGE must point to a built hyprchroma package}"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

lib="$tmp/lib"
config="$tmp/config"
state="$tmp/state"
home="$tmp/home"
bin="$tmp/bin"
mkdir -p "$lib" "$config/omarchy/runtime" "$state" "$home" "$bin"

cp "$HYPRCHROMA_PACKAGE/lib/hyprchroma/hyprchroma-shell" "$lib/"
cp "$HYPRCHROMA_PACKAGE/lib/hyprchroma/hyprchroma-terminals" "$lib/"
cp "$HYPRCHROMA_PACKAGE/lib/hyprchroma/hyprchroma-state" "$lib/"
bash_bin=$(command -v bash)
python_bin=$(command -v python3)
sed -i "1c#!$python_bin" "$lib/hyprchroma-shell" "$lib/hyprchroma-state"
sed -i "1c#!$bash_bin" "$lib/hyprchroma-terminals"

cat > "$lib/hyprchroma-palette" <<'EOF'
#!/bin/sh
set -euo pipefail
cat "$HYPRCHROMA_FIXTURE"
EOF
chmod 755 "$lib/hyprchroma-palette"

for command in starship bash zsh fish; do
  printf '#!/bin/sh\nexit 0\n' > "$bin/$command"
  chmod 755 "$bin/$command"
done
sed -i "1c#!$bash_bin" "$lib/hyprchroma-palette" "$bin"/*

cat > "$tmp/palette.one" <<'EOF'
background	#101820
foreground	#f0f0e0
darker_background	#080c10
bright_foreground	#ffffff
selection	#304050
selection_foreground	#ffffff
accent	#40c0a0
muted	#809090
red	#e06060
green	#60c080
yellow	#d0b060
blue	#6090d0
magenta	#c080d0
bright_red	#ff7070
bright_green	#70e090
bright_yellow	#f0d070
EOF

cat > "$tmp/palette.two" <<'EOF'
background	#201018
foreground	#f8e8f0
darker_background	#10080c
bright_foreground	#ffffff
selection	#503040
selection_foreground	#ffffff
accent	#e080c0
muted	#a090a0
red	#e07080
green	#70c090
yellow	#e0b070
blue	#8090e0
magenta	#e090d0
bright_red	#ff8090
bright_green	#80e0a0
bright_yellow	#f0d080
EOF

cat > "$config/omarchy/runtime/starship.base.toml" <<'EOF'
add_newline = true
format = "$directory"
palette = "user"

[git_status]
style = "red"

[palettes.user]
color_fg0 = "#000000"
EOF

cat > "$config/alacritty.toml" <<'EOF'
[general]
import = ["~/.config/alacritty/theme-active.toml"]
EOF

run_renderers() {
  HYPRCHROMA_FIXTURE="$1" \
    XDG_CONFIG_HOME="$config" \
    XDG_STATE_HOME="$state" \
    HOME="$home" \
    PATH="$bin:$PATH" \
    "$lib/hyprchroma-shell"
  HYPRCHROMA_FIXTURE="$1" \
    XDG_CONFIG_HOME="$config" \
    XDG_STATE_HOME="$state" \
    HOME="$home" \
    PATH="$bin:$PATH" \
    "$lib/hyprchroma-terminals"
}

run_renderers "$tmp/palette.one"

test -f "$config/omarchy/runtime/starship.toml"
test -f "$config/omarchy/runtime/shell-theme.sh"
test -f "$config/omarchy/runtime/shell-theme.fish"
test -f "$config/omarchy/runtime/kitty.conf"
test -f "$config/omarchy/runtime/foot.ini"
test -f "$config/omarchy/runtime/ghostty.conf"
test -f "$state/hyprchroma/shell.json"
test -f "$state/hyprchroma/terminals.json"
foot --check-config --config="$config/omarchy/runtime/foot.ini"
# Slot 8 (bright black, SGR 90) is muted, as in Omarchy's templates; the darker
# background there made dim text, such as eza's `-`, invisible (nixarchy#2142).
grep -Fxq 'color8 #809090' "$config/omarchy/runtime/kitty.conf"
grep -Fxq 'bright0=809090' "$config/omarchy/runtime/foot.ini"
grep -Fxq 'palette = 8=809090' "$config/omarchy/runtime/ghostty.conf"
# foot's cursor is "<text> <cursor>"; swapped, the block is painted in the
# background color and disappears (nixarchy#2071). It must match kitty's pair.
kitty_cursor=$(awk '$1 == "cursor" { print $2 }' "$config/omarchy/runtime/kitty.conf")
kitty_text=$(awk '$1 == "cursor_text_color" { print $2 }' "$config/omarchy/runtime/kitty.conf")
grep -Fxq "cursor=${kitty_text#\#} ${kitty_cursor#\#}" "$config/omarchy/runtime/foot.ini" || {
  echo "foot cursor does not match kitty (text ${kitty_text}, cursor ${kitty_cursor}):" >&2
  grep '^cursor=' "$config/omarchy/runtime/foot.ini" >&2
  exit 1
}

grep -Fq 'palette = "hyprchroma"' "$config/omarchy/runtime/starship.toml"
grep -Fq 'format = "$directory"' "$config/omarchy/runtime/starship.toml"
grep -Fq 'export HYPRCHROMA_COLOR_ACCENT' "$config/omarchy/runtime/shell-theme.sh"
grep -Fq 'set -gx HYPRCHROMA_COLOR_ACCENT' "$config/omarchy/runtime/shell-theme.fish"
grep -Fq '"starship": "prompt-refresh"' "$state/hyprchroma/shell.json"
grep -Fq '"kitty": "new-windows-only"' "$state/hyprchroma/terminals.json"
sh -n "$config/omarchy/runtime/shell-theme.sh"

# The palette table must not capture the base config's root keys (#43).
python3 - "$config/omarchy/runtime/starship.toml" <<'PY'
import sys, tomllib
with open(sys.argv[1], "rb") as f:
    d = tomllib.load(f)
assert d.get("palette") == "hyprchroma", d.get("palette")
assert d.get("add_newline") is True, "add_newline is not a root key"
assert d.get("format") == "$directory", "format is not a root key"
pal = d["palettes"]["hyprchroma"]
expected = {"color_fg0", "color_bg0", "color_bg1", "color_bg3", "color_blue",
            "color_aqua", "color_green", "color_orange", "color_purple",
            "color_red", "color_yellow"}
assert set(pal) == expected, sorted(set(pal) ^ expected)
assert all(isinstance(v, str) for v in pal.values())
assert d["git_status"]["style"] == "red"
assert "user" in d["palettes"]
PY

# Regenerating from the same palette is a no-op, with no duplicated block.
before=$(sha256sum < "$config/omarchy/runtime/starship.toml")
run_renderers "$tmp/palette.one"
test "$before" = "$(sha256sum < "$config/omarchy/runtime/starship.toml")"
test "$(grep -c '^# hyprchroma: palette begin$' "$config/omarchy/runtime/starship.toml")" = 2
cmp -s "$config/alacritty.toml" <(printf '%s\n' '[general]' 'import = ["~/.config/alacritty/theme-active.toml"]')

first=$(sha256sum \
  "$config/omarchy/runtime/starship.toml" \
  "$config/omarchy/runtime/shell-theme.sh" \
  "$config/omarchy/runtime/kitty.conf" | sha256sum)
run_renderers "$tmp/palette.two"
second=$(sha256sum \
  "$config/omarchy/runtime/starship.toml" \
  "$config/omarchy/runtime/shell-theme.sh" \
  "$config/omarchy/runtime/kitty.conf" | sha256sum)
test "$first" != "$second"

# The renderer finds starship without it on PATH (#60).
runtime="$config/omarchy/runtime"
render_shell() {
  HYPRCHROMA_FIXTURE="$tmp/palette.one" \
    XDG_CONFIG_HOME="$config" \
    XDG_STATE_HOME="$state" \
    HOME="$home" \
    PATH="${1:-$bin:$PATH}" \
    "$lib/hyprchroma-shell"
}
status_is() { grep -Fq "\"starship\": \"$1\"" "$state/hyprchroma/shell.json"; }
rm "$bin/starship"
mkdir -p "$home/.nix-profile/bin" "$tmp/cwd"

rm -f "$runtime/starship.toml"
render_shell
status_is unavailable
test ! -e "$runtime/starship.toml"

printf '#!%s\nexit 0\n' "$bash_bin" > "$home/.nix-profile/bin/starship"
chmod 755 "$home/.nix-profile/bin/starship"
rm -f "$runtime/starship.toml"
render_shell
status_is prompt-refresh
test -f "$runtime/starship.toml"

printf 'format = "$time"\n' > "$runtime/starship.base.toml"
render_shell
grep -Fq 'format = "$time"' "$runtime/starship.toml"

rm -f "$runtime/starship.toml" "$runtime/starship.base.toml"
render_shell
status_is prompt-refresh
grep -Fq 'format = "$character"' "$runtime/starship.toml"

rm -f "$runtime/starship.toml"
ln -s "$config/missing.toml" "$config/starship.toml"
render_shell
status_is prompt-refresh
grep -Fq 'format = "$character"' "$runtime/starship.toml"

rm -f "$runtime/starship.toml" "$config/starship.toml"
printf 'format = "$directory"\n' > "$tmp/live.toml"
ln -s "$tmp/live.toml" "$config/starship.toml"
render_shell
status_is unavailable
test ! -e "$runtime/starship.toml"
rm -f "$config/starship.toml"

# An empty PATH entry is the working directory; it must not count.
rm -f "$home/.nix-profile/bin/starship" "$runtime/starship.toml"
printf '#!%s\nexit 0\n' "$bash_bin" > "$tmp/cwd/starship"
chmod 755 "$tmp/cwd/starship"
(cd "$tmp/cwd" && render_shell ":$bin:$PATH")
status_is unavailable
test ! -e "$runtime/starship.toml"

echo "runtime target test passed"
