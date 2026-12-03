#!/usr/bin/env bash
# Prepares this host to run the Lucky Plans server from releases.
# Safe to run more than once. It creates folders, copies the launcher and
# writes the service unit. It does NOT stop the running server, move any
# data, or start the new service: see README.md, "Moving the live server".
# The data is not moved at all: server.env gets LUCKYPLANS_CACHE_DIR pointing
# at the backend checkout's existing .cache.
#
#   server/install.sh [--home DIR] [--be DIR]
set -euo pipefail

HOME_DIR="${HOME}/luckyplans-server"
BE_DIR="$(cd "$(dirname "$0")/../.." && pwd)/be"
while [ $# -gt 0 ]; do
  case "$1" in
    --home) HOME_DIR="$2"; shift 2 ;;
    --be) BE_DIR="$2"; shift 2 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

NODE_BIN="$(command -v node || true)"
[ -n "$NODE_BIN" ] || { echo "Node.js 18 or newer is needed once, to run the installer." >&2; exit 1; }
NODE_BIN="$(readlink -f "$NODE_BIN")"
LPCTL="$BE_DIR/scripts/server/lpctl.js"
[ -f "$LPCTL" ] || { echo "Cannot find $LPCTL. Pass --be <backend checkout> on a branch that has scripts/server." >&2; exit 1; }

"$NODE_BIN" "$LPCTL" init --home "$HOME_DIR"
# Always take the launcher from the checkout given: this is how a fix to the
# launcher itself reaches a host before the next release is confirmed.
cp "$BE_DIR"/scripts/server/*.js "$HOME_DIR/bin/"

if [ ! -f "$HOME_DIR/server.env" ]; then
  if [ -f "$BE_DIR/.env" ]; then
    cp "$BE_DIR/.env" "$HOME_DIR/server.env"
    echo "Copied $BE_DIR/.env to $HOME_DIR/server.env"
  else
    : > "$HOME_DIR/server.env"
    echo "Created an empty $HOME_DIR/server.env: fill it in before starting."
  fi
fi
chmod 600 "$HOME_DIR/server.env"
if ! grep -q '^SERVER_RELEASE_TOKEN=' "$HOME_DIR/server.env"; then
  printf '\n# Read-only token for the private backend repository (Contents: read).\n# The server lists and downloads its own releases with it.\nSERVER_RELEASE_TOKEN=\n' >> "$HOME_DIR/server.env"
fi

# The server's files stay where they are: the release is told where .cache is.
if ! grep -q '^LUCKYPLANS_CACHE_DIR=' "$HOME_DIR/server.env"; then
  if [ -d "$BE_DIR/.cache" ] && [ ! -L "$BE_DIR/.cache" ]; then
    CACHE_DIR="$(cd "$BE_DIR/.cache" && pwd -P)"
    printf '\n# Where the server keeps its files (PnL snapshots, research, market data).\n# Every release uses this folder; an upgrade never moves or copies it.\nLUCKYPLANS_CACHE_DIR=%s\n' "$CACHE_DIR" >> "$HOME_DIR/server.env"
    echo "Data stays in $CACHE_DIR (LUCKYPLANS_CACHE_DIR in server.env)"
  else
    echo "No $BE_DIR/.cache found: the server will use $HOME_DIR/data/.cache unless LUCKYPLANS_CACHE_DIR is set in server.env."
  fi
fi

UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
mkdir -p "$UNIT_DIR"
sed -e "s|@HOME@|$HOME_DIR|g" -e "s|@NODE@|$NODE_BIN|g" \
  "$(dirname "$0")/luckyplans-server.service.template" > "$UNIT_DIR/luckyplans-server.service"
systemctl --user daemon-reload
systemctl --user enable luckyplans-server.service >/dev/null

LPCTL_LINK="$HOME/.local/bin/lpctl"
mkdir -p "$(dirname "$LPCTL_LINK")"
cat > "$LPCTL_LINK" <<WRAP
#!/bin/sh
# Host command for server releases (works when the API is down).
NODE="$HOME_DIR/bin/node"; [ -x "\$NODE" ] || NODE="$NODE_BIN"
LUCKYPLANS_HOME="$HOME_DIR" exec "\$NODE" "$HOME_DIR/bin/lpctl.js" "\$@"
WRAP
chmod +x "$LPCTL_LINK"

if ! loginctl show-user "$USER" -p Linger 2>/dev/null | grep -q 'Linger=yes'; then
  echo "Note: lingering is off, so the service would not start at boot. Run: sudo loginctl enable-linger $USER"
fi

cat <<DONE

Installed in $HOME_DIR. Nothing was started and nothing running was touched.
  unit:   $UNIT_DIR/luckyplans-server.service (enabled, not started)
  lpctl:  $LPCTL_LINK

Next: put the release token in $HOME_DIR/server.env, then follow
"Moving the live server" in infra/README.md.
DONE
