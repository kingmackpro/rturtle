#!/bin/sh
set -eu
BASE="https://raw.githubusercontent.com/kingmackpro/rturtle/main"
DIR="$HOME/.rturtle"
mkdir -p "$DIR"
echo "rturtle installer"
echo "1) Advanced Computer (remote)"
echo "2) Mining Turtle (agent)"
printf "Select role [1/2]: "
read ROLE
case "$ROLE" in
  1) FILE="remote.lua" ;;
  2) FILE="turtle.lua" ;;
  *) echo "Invalid selection"; exit 1 ;;
esac
command -v wget >/dev/null 2>&1 || { echo "wget required"; exit 1; }
wget -q "$BASE/$FILE" -O "$DIR/$FILE"
if [ ! -f "$DIR/config.lua" ]; then
  printf "Shared token (same on all devices): "
  if command -v stty >/dev/null 2>&1; then stty -echo; fi
  read TOKEN
  if command -v stty >/dev/null 2>&1; then stty echo; fi
  echo
  case "$TOKEN" in ""|CHANGE_THIS*) echo "Set a non-empty custom token"; exit 1 ;; esac
  # Safely encode token as a Lua string using %q-like escaping.
  ESCAPED=$(printf '%s' "$TOKEN" | sed 's/\\/\\\\/g; s/"/\\"/g')
  printf 'return { TOKEN = "%s", PROTOCOL = "remote_system_v2" }\n' "$ESCAPED" > "$DIR/config.lua"
fi
echo "Installed $DIR/$FILE"
echo "Copy config.lua to every peer with the same token."
echo "Launch with: lua $DIR/$FILE"
