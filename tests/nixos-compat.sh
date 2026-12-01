#!/usr/bin/env bash
set -euo pipefail

: "${HYPRCHROMA_PACKAGE:?HYPRCHROMA_PACKAGE must point to a built hyprchroma package}"
lib="$HYPRCHROMA_PACKAGE/lib/hyprchroma"
bin="$HYPRCHROMA_PACKAGE/bin/hyprchroma"

# The Icons sync lane has room for a first apply on a slower host (#66, D6).
grep -qx 'ICONS_SECONDS=180' "$bin" || { echo "ICONS_SECONDS is not 180" >&2; exit 1; }

# a. -wrapped names normalise to the real program name (readlink is mocked).
LIB="$lib" python3 -I - <<'PY'
import os, sys

def load(name):
    src = open(os.path.join(os.environ["LIB"], name)).read().split('\nif __name__ == "__main__":')[0]
    ns = {"__name__": name}
    exec(compile(src, name, "exec"), ns)
    return ns

def check(fn, cases):
    for link, want in cases:
        os.readlink = lambda path, link=link: link
        got = fn("1")
        assert got == want, f"{link!r}: got {got!r}, want {want!r}"

check(load("hyprchroma-state")["window_executable"], [
    ("/nix/store/x/bin/.kitty-wrapped", "kitty"),
    ("/nix/store/x/bin/.kitty-wrapped (deleted)", "kitty"),
    ("/nix/store/x/bin/foot", "foot"),
])
# running_executables feeds the stale-app exclusion of re-themed terminals.
state = load("hyprchroma-state")
os.readlink = lambda path: "/nix/store/x/bin/.kitty-wrapped (deleted)"
names = state["running_executables"]()
assert "kitty" in names and ".kitty-wrapped" not in names, f"running_executables: {sorted(names)[:5]}"
check(load("hyprchroma-dark-reader")["running_executable"], [
    ("/nix/store/x/bin/.chromium-wrapped", "chromium"),
    ("/nix/store/x/bin/.chromium-wrapped (deleted)", "chromium"),
    ("/nix/store/x/bin/chromium", "chromium"),
])
PY

# b. The default build ships the real Icons helper without Pillow: status and revert
# work, and an apply that has an app icon to draw stops with the helper's own message.
tmp=$(mktemp -d)
# (k) makes a directory read-only; give it back so the cleanup can remove it.
trap 'chmod -R u+w "$tmp"; rm -rf "$tmp"' EXIT
mkdir -p "$tmp/home/.local/share/applications" "$tmp/share/icons/Reversal/places/scalable" \
  "$tmp/share/icons/Reversal-dark" "$tmp/share/icons/hicolor/48x48/apps"
printf '[Icon Theme]\nName=Reversal\n' > "$tmp/share/icons/Reversal/index.theme"
cp "$tmp/share/icons/Reversal/index.theme" "$tmp/share/icons/Reversal-dark/index.theme"
printf '<svg><path fill="#f5aa1e"/></svg>' > "$tmp/share/icons/Reversal/places/scalable/folder.svg"
printf '[Desktop Entry]\nName=x\nIcon=x\nExec=true\n' > "$tmp/home/.local/share/applications/x.desktop"
printf '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48"><rect width="48" height="48"/></svg>' \
  > "$tmp/share/icons/hicolor/48x48/apps/x.svg"
icons() {
  env -i HOME="$tmp/home" XDG_DATA_DIRS="$tmp/share" HYPRCHROMA_ICONS_ISOLATED=1 \
    "$lib/hyprchroma-icons" "$@"
}
# Only Reversal is installed here, so choose it: the default set is Adwaita.
mkdir -p "$tmp/home/.local/state/hyprchroma/icons"
printf '{"icon_set": "reversal"}' > "$tmp/home/.local/state/hyprchroma/icons/settings.json"
out=$(icons status 2>&1) || { echo "icons status failed: $out" >&2; exit 1; }
printf '%s' "$out" | python3 -I -c 'import json, sys; assert json.load(sys.stdin)["theme"] == "Omarchroma-Icons"' ||
  { echo "icons status is not JSON: $out" >&2; exit 1; }
rc=0
out=$(icons apply 2>&1) || rc=$?
[[ $rc -ne 0 && $out == *"python-pillow is not installed"* ]] || { echo "icons apply exited $rc: $out" >&2; exit 1; }
icons revert >/dev/null 2>&1 || { echo "icons revert failed" >&2; exit 1; }

# c. Profile lookups must survive an unset USER (set -u).
for f in sync-gtk-theme sync-qt-kde-theme; do
  grep -qF '${USER:-}' "$lib/$f"
  if grep -E '\$USER([^A-Za-z_]|$)|\$\{USER\}' "$lib/$f"; then
    echo "$f has a bare USER reference" >&2
    exit 1
  fi
done

# d. framework_apps forces its Thunderbird and Pear calls.
for app in thunderbird pear; do
  for state in true false; do
    grep -qF -- "--target=$app --set-enabled=$state --quiet --force" "$bin"
  done
done

# e. A recorded off browsers/thunderbird exits early: running their revert at every
# service start marked a theme change and listed every window as stale.
# qt-kde joins them only where Omarchy themes Qt itself (4.6).
grep -qF 'elif [[ $target != dark-reader && ( $target != qt-kde || -e /run/current-system/sw/share/omarchy/bin/omarchy-theme-set-qt ) ]]; then' "$bin" ||
  { echo "the qt-kde early exit is not the expected one" >&2; exit 1; }

# f. Icons stays off even when settings record it on (an earlier Arch install).
grep -qF '[[ $key == icons ]] && return 1' "$bin"

# g. A stored set that is not installed falls back to Adwaita.
mkdir -p "$tmp/bare/.local/state/hyprchroma/icons" "$tmp/bare-share"
printf '{"icon_set": "reversal"}' > "$tmp/bare/.local/state/hyprchroma/icons/settings.json"
out=$(env -i HOME="$tmp/bare" XDG_DATA_DIRS="$tmp/bare-share" HYPRCHROMA_ICONS_ISOLATED=1 \
  "$lib/hyprchroma-icons" status 2>&1) || { echo "icons status failed: $out" >&2; exit 1; }
printf '%s' "$out" | python3 -I -c 'import json, sys; assert json.load(sys.stdin)["icon_set"] == "adwaita"' ||
  { echo "icon set did not fall back to adwaita: $out" >&2; exit 1; }

# h. install_hooks leaves a Home Manager link to the shipped hook alone. A text
# check: in the sandbox install-hooks returns before it touches any hook.
for line in 'resolved=$(readlink -f -- "$destination"' 'cmp -s "$source" "$resolved"'; do
  grep -qF -- "$line" "$bin" || { echo "hook skip is missing: $line" >&2; exit 1; }
done

# i. Files the 4.2.0 runtime refuses to start, or to recognise its hooks, without.
share="$HYPRCHROMA_PACKAGE/share/hyprchroma"
for file in "$share/hooks/hyprchroma.sha256" "$share/vesktop-theme.css.template"; do
  [[ -f $file ]] || { echo "missing $file" >&2; exit 1; }
done
[[ -x $lib/hyprchroma-filemanager ]] || { echo "missing $lib/hyprchroma-filemanager" >&2; exit 1; }

# j. With nothing stored and both sets installed, the default is Adwaita.
mkdir -p "$tmp/fresh" "$tmp/both-share/icons/Reversal" "$tmp/both-share/icons/Adwaita"
for name in Reversal Adwaita; do
  printf '[Icon Theme]\nName=%s\n' "$name" > "$tmp/both-share/icons/$name/index.theme"
done
out=$(env -i HOME="$tmp/fresh" XDG_DATA_DIRS="$tmp/both-share" HYPRCHROMA_ICONS_ISOLATED=1 \
  "$lib/hyprchroma-icons" status 2>&1) || { echo "icons status failed: $out" >&2; exit 1; }
printf '%s' "$out" | python3 -I -c 'import json, sys
s = json.load(sys.stdin)
assert s["sets"]["reversal"]["installed"] and s["sets"]["adwaita"]["installed"] and s["icon_set"] == "adwaita"' ||
  { echo "default icon set is not adwaita: $out" >&2; exit 1; }

# k. A read-only quickCss.css (a Home Manager store link) is reported, not fatal.
vesktop="$tmp/vesktop"
mkdir -p "$vesktop/home/.config/vesktop/settings" "$vesktop/ro" "$vesktop/state" "$vesktop/data"
printf '.mine { color: red; }\n' > "$vesktop/ro/quickCss.css"
cp "$vesktop/ro/quickCss.css" "$vesktop/before.css"
ln -s "$vesktop/ro/quickCss.css" "$vesktop/home/.config/vesktop/settings/quickCss.css"
chmod 555 "$vesktop/ro"
printf ':root { --om: #000; }\n' > "$vesktop/data/vesktop-theme.css"
sync_vesktop() {
  env -i HOME="$vesktop/home" XDG_CONFIG_HOME="$vesktop/home/.config" \
    "$lib/hyprchroma-state" --state-dir "$vesktop/state" --data-dir "$vesktop/data" sync-vesktop "$@" 2>&1
}
out=$(sync_vesktop) || { echo "sync-vesktop failed on a read-only quickCss.css: $out" >&2; exit 1; }
[[ ${out%%$'\n'*} == failed ]] || { echo "sync-vesktop did not report failed: $out" >&2; exit 1; }
cmp -s "$vesktop/before.css" "$vesktop/ro/quickCss.css" || { echo "the read-only quickCss.css changed" >&2; exit 1; }
# A block written while writable, then locked: the revert cannot take it out.
chmod 755 "$vesktop/ro"
out=$(sync_vesktop) && [[ ${out%%$'\n'*} == synchronized ]] && grep -qF 'Omarchroma: begin' "$vesktop/ro/quickCss.css" ||
  { echo "sync-vesktop did not write its block: $out" >&2; exit 1; }
cp "$vesktop/ro/quickCss.css" "$vesktop/before.css"
chmod 555 "$vesktop/ro"
out=$(sync_vesktop --revert) || { echo "sync-vesktop --revert failed on a read-only quickCss.css: $out" >&2; exit 1; }
[[ ${out%%$'\n'*} == failed ]] || { echo "sync-vesktop --revert did not report failed: $out" >&2; exit 1; }
cmp -s "$vesktop/before.css" "$vesktop/ro/quickCss.css" || { echo "the revert changed the read-only quickCss.css" >&2; exit 1; }

# l. The 4.6 refusal runs before the cached-success exit.
refusal=$(grep -nF '[[ $target == qt-kde && $set_enabled == true ]] && omarchy_themes_qt' "$bin" | cut -d: -f1) || true
cached=$(grep -nF 'recorded=$(jq' "$bin" | cut -d: -f1) || true
[[ -n $refusal && -n $cached ]] && (( refusal < cached )) ||
  { echo "qt-kde refusal (line ${refusal:-none}) is not before the cached exit (line ${cached:-none})" >&2; exit 1; }
