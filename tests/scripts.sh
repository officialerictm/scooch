#!/bin/bash
# Tries install.sh and uninstall.sh in throwaway home folders, with stand-ins for the
# Mac's own commands. Runs anywhere:  bash tests/scripts.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

ROOT="$(mktemp -d)"
mkdir "$ROOT/bin"
stand_in() { printf '#!/bin/bash\n%s\n' "$2" > "$ROOT/bin/$1"; chmod +x "$ROOT/bin/$1"; }
# shellcheck disable=SC2016 # each stand-in fills in its own variables
{
stand_in uname 'echo "${FAKE_SYSTEM:-Darwin}"'
stand_in open '[ "$1" != "-Ra" ] || [ -z "${NO_HAMMERSPOON:-}" ]'
stand_in pkill 'exit 1'
stand_in sleep ''
stand_in defaults '[ "$1" = read ] && [ -n "${ELSEWHERE:-}" ]'
}
export PATH="$ROOT/bin:$PATH"

count=0
new_home() { count=$((count + 1)); HOME="$ROOT/home$count"; export HOME; mkdir "$HOME"; CONFIG="$HOME/.hammerspoon"; }
fail() { echo "FAIL: $1"; exit 1; }
lines() { grep -c 'loadSpoon("Scooch")' "$CONFIG/init.lua" || true; }

new_home # a Mac that has never seen Hammerspoon's folder
bash install.sh > /dev/null
cmp Scooch.spoon/init.lua "$CONFIG/Spoons/Scooch.spoon/init.lua" || fail "the Spoon wasn't copied"
[ "$(lines)" = 1 ] || fail "the line wasn't added"
echo "old" > "$CONFIG/Spoons/Scooch.spoon/init.lua"
bash install.sh > /dev/null
[ "$(lines)" = 1 ] || fail "the line was added twice"
cmp Scooch.spoon/init.lua "$CONFIG/Spoons/Scooch.spoon/init.lua" || fail "running it again didn't update"
bash uninstall.sh > /dev/null
[ ! -e "$CONFIG/Spoons/Scooch.spoon" ] && [ ! -s "$CONFIG/init.lua" ] || fail "something was left behind"
[[ "$(bash uninstall.sh)" == *"isn't installed"* ]] || fail "taking it off twice"

new_home # an existing setup, whose last line has no line break
mkdir -p "$CONFIG/Spoons/Other.spoon"
printf 'hs.alert.show("mine")\n-- the end' > "$CONFIG/init.lua"
bash install.sh > /dev/null
[ "$(sed -n 2p "$CONFIG/init.lua")" = "-- the end" ] && [ "$(lines)" = 1 ] || fail "the line ran into the one above"
bash uninstall.sh > /dev/null
[ "$(cat "$CONFIG/init.lua")" = "$(printf 'hs.alert.show("mine")\n-- the end')" ] || fail "your own lines changed"
[ -d "$CONFIG/Spoons/Other.spoon" ] || fail "another Spoon was touched"

new_home # you load it yourself, from a folder of your own
mkdir -p "$CONFIG/Spoons" "$HOME/dev"
echo "yours" > "$HOME/dev/init.lua"
ln -s "$HOME/dev" "$CONFIG/Spoons/Scooch.spoon"
echo 'hs.loadSpoon("Scooch"):start()' > "$CONFIG/init.lua"
bash install.sh > /dev/null
[ "$(lines)" = 1 ] && [ "$(cat "$HOME/dev/init.lua")" = "yours" ] || fail "your own copy was changed"
[[ "$(bash uninstall.sh)" == *"still mentions Scooch"* ]] || fail "it didn't mention your own line"
[ -f "$HOME/dev/init.lua" ] || fail "your own folder was emptied"

for reason in NO_HAMMERSPOON=1 ELSEWHERE=1 FAKE_SYSTEM=Linux; do # it stops before touching anything
    new_home
    if env "$reason" bash install.sh > /dev/null 2>&1; then fail "it went ahead with $reason"; fi
    [ ! -e "$CONFIG" ] || fail "it changed something with $reason"
done

echo "ok: install and uninstall in $count homes"
