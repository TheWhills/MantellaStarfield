#!/usr/bin/env bash
# Fixes NPC replies to the player being logged as "(talking to: <other NPC>)".
# processor/chat.php streams the reply without saying who it's aimed at, so the
# log formatter guesses "the only other NPC present" - which skips the player.
# This passes the person who spoke (the player) as the reply's listener.
# Safe to run more than once.
set -euo pipefail
ROOT="${1:-/var/www/html/UNITYServer}"
F="$ROOT/processor/chat.php"
[ -f "$F" ] || { echo "ERROR: $F not found"; exit 1; }
if grep -q "'stream_listener' => \$speaker," "$F"; then
    echo "Already patched: $F"; exit 0
fi
n=$(grep -c "'stream_event_type' => 'chat'," "$F" || true)
[ "$n" = "1" ] || { echo "ERROR: expected 1 anchor line in $F, found $n - server code changed, patch by hand"; exit 1; }
cp "$F" "$F.bak"
sed -i "s/^\(\s*\)'stream_event_type' => 'chat',/&\n\1'stream_listener' => \$speaker,/" "$F"
if ! php -l "$F" >/dev/null; then
    cp "$F.bak" "$F"; echo "ERROR: patched file failed php -l, restored original"; exit 1
fi
echo "Patched: $F (backup at chat.php.bak)"
