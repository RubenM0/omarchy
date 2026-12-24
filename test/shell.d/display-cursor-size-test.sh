#!/bin/bash

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/base-test.sh"

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT

stub_dir="$tmpdir/bin"
home_dir="$tmpdir/home"
log="$tmpdir/commands.log"
toggles_dir="$home_dir/.local/state/omarchy/toggles/hypr"
mkdir -p "$stub_dir" "$home_dir"

for command in hyprctl gsettings omarchy-restart-shell dbus-update-activation-environment flatpak; do
  printf '#!/bin/bash\nprintf "%%s\\n" "%s $*" >>"%s"\n' "$command" "$log" >"$stub_dir/$command"
done
chmod +x "$stub_dir"/*

cursor_size() {
  HOME="$home_dir" HYPRLAND_INSTANCE_SIGNATURE="${signature-test}" DBUS_SESSION_BUS_ADDRESS=stub DISPLAY="" PATH="$stub_dir:$ROOT/bin:$PATH" omarchy-display-cursor-size "$@"
}

[[ $(cursor_size) == "24" ]] || fail "the cursor starts out at Omarchy's size"
pass "the cursor starts out at Omarchy's size"

cursor_size 48
[[ $(cursor_size) == "48" ]] || fail "a new cursor size is reported"
grep -Fxq 'hyprctl setcursor  48' "$log" || fail "a new cursor size applies now and names no theme" "$(<"$log")"
grep -Fxq 'gsettings set org.gnome.desktop.interface cursor-size 48' "$log" || fail "GTK gets the new cursor size" "$(<"$log")"
grep -Fxq 'hyprctl eval hl.env("XCURSOR_SIZE", "48", true)' "$log" || fail "new apps get the new cursor size" "$(<"$log")"
grep -q '^omarchy-restart-shell' "$log" || fail "the launcher gets the new cursor size" "$(<"$log")"
pass "a new cursor size applies to the running session and keeps the theme"

before=$(<"$log")
for size in 0 15 129 048 32.5 large -32 "" '32")'; do
  if cursor_size "$size" 2>/dev/null; then
    fail "cursor size '$size' is refused"
  fi
done
[[ $(cursor_size) == "48" && $(<"$log") == "$before" ]] || fail "a refused cursor size changes nothing"
pass "a refused cursor size changes nothing"

if command -v lua >/dev/null; then
  loaded=$(ROOT="$ROOT" DIR="$toggles_dir" lua - <<'LUA'
package.path = os.getenv("ROOT") .. "/?.lua;" .. os.getenv("DIR") .. "/?.lua;" .. package.path
local env = { XCURSOR_SIZE = "24", HYPRCURSOR_SIZE = "24" }
hl = { env = function(name, value) env[name] = value end }
require("default.hypr.require_all").files(os.getenv("DIR"), nil, { reload = true })
print(env.XCURSOR_SIZE, env.HYPRCURSOR_SIZE)
LUA
  )
  [[ $loaded == $'48\t48' ]] || fail "the saved cursor size replaces the default when toggles load" "$loaded"
  pass "the saved cursor size replaces the default when toggles load"
else
  skip "lua is not installed"
fi

chmod a-w "$toggles_dir" "$toggles_dir"/*
if cursor_size reset 2>/dev/null || cursor_size 32 2>/dev/null; then
  chmod -R u+w "$toggles_dir"
  fail "a failed save is reported"
fi
chmod -R u+w "$toggles_dir"
[[ $(cursor_size) == "48" && $(<"$log") == "$before" ]] || fail "a failed save changes nothing"
pass "a failed save changes nothing"

cursor_size reset
[[ $(cursor_size) == "24" ]] || fail "reset returns to Omarchy's size"
[[ -z $(ls "$toggles_dir") ]] || fail "reset leaves no override behind"
grep -Fxq 'hyprctl setcursor  24' "$log" || fail "reset applies now" "$(<"$log")"
pass "reset returns to Omarchy's size"

: >"$log"
signature="" cursor_size 64
[[ $(signature="" cursor_size) == "64" ]] || fail "a size set outside the session is saved"
! grep -q hyprctl "$log" || fail "a size set outside the session leaves Hyprland alone" "$(<"$log")"
pass "a size set outside the session waits for the next login"

mkdir -p "$home_dir/.local/state/omarchy/current"
echo adwaita >"$home_dir/.local/state/omarchy/current/cursors.name"
: >"$log"
cursor_size 32
grep -Fxq 'hyprctl setcursor Adwaita 32' "$log" || fail "a picked cursor is applied at the new size" "$(<"$log")"
grep -Fq -- '--env=XCURSOR_SIZE=32' "$log" || fail "Flatpak apps get the new cursor size" "$(<"$log")"
pass "a picked cursor is applied everywhere at the new size"

cursor_size reset
grep -Fxq 'hyprctl setcursor Adwaita 24' "$log" || fail "reset applies to a picked cursor" "$(<"$log")"
pass "reset applies to a picked cursor"

printf '#!/bin/bash\nexit 1\n' >"$stub_dir/hyprctl"
if cursor_size 64 2>/dev/null; then
  fail "a failed live change is reported"
fi
[[ $(cursor_size) == "64" ]] || fail "a failed live change keeps the size for the next login"
pass "a failed live change is reported and keeps the size for the next login"
