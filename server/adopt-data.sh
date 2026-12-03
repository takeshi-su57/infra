#!/usr/bin/env bash
# One-time move of the server's files (.cache and logs) out of the backend
# checkout into the release home. Run with the server STOPPED.
#
# .cache holds files that exist nowhere else (PnL snapshots, research
# reports, market data). This script therefore:
#   - only renames, on the same file system: nothing is copied or deleted
#   - refuses if the target already holds anything
#   - leaves a link at the old place, so the old way of starting still works
#   - does nothing without --apply
#
#   server/adopt-data.sh [--home DIR] [--be DIR] [--apply]
set -euo pipefail

HOME_DIR="${HOME}/luckyplans-server"
BE_DIR="$(cd "$(dirname "$0")/../.." && pwd)/be"
APPLY=0
while [ $# -gt 0 ]; do
  case "$1" in
    --home) HOME_DIR="$2"; shift 2 ;;
    --be) BE_DIR="$2"; shift 2 ;;
    --apply) APPLY=1; shift ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

fail() { echo "STOP: $*" >&2; exit 1; }
[ -d "$HOME_DIR/data" ] || fail "$HOME_DIR/data does not exist. Run server/install.sh first."
[ -d "$BE_DIR" ] || fail "$BE_DIR does not exist."

# Any backend process still using the checkout would keep writing to the old place.
RUNNING="$(for p in /proc/[0-9]*; do
  if [ "$(readlink "$p/cwd" 2>/dev/null)" = "$BE_DIR" ] && grep -qa 'dist/src/main\|nest' "$p/cmdline" 2>/dev/null; then
    echo "${p#/proc/}"
  fi
done)"
[ -z "$RUNNING" ] || fail "backend processes are still running from $BE_DIR (pid $(echo $RUNNING | tr '\n' ' ')). Pause the system in Controls, then stop the API."
if systemctl --user is-active --quiet luckyplans-server.service 2>/dev/null; then
  fail "luckyplans-server.service is running. Stop it first."
fi

PLAN=()
for NAME in .cache logs; do
  SRC="$BE_DIR/$NAME"; DST="$HOME_DIR/data/$NAME"
  if [ -L "$SRC" ]; then
    echo "ok    $SRC is already a link to $(readlink "$SRC")"; continue
  fi
  if [ ! -e "$SRC" ]; then
    echo "skip  $SRC does not exist"; continue
  fi
  [ -d "$SRC" ] || fail "$SRC is not a directory."
  if [ -e "$DST" ]; then
    [ -d "$DST" ] && [ ! -L "$DST" ] || fail "$DST exists and is not a plain directory."
    # Empty folders (created by the installer) are fine; anything else is not.
    [ -z "$(find "$DST" -mindepth 1 -type f -print -quit)" ] || fail "$DST already holds files. Refusing to merge two data folders."
  fi
  [ "$(stat -c %d "$SRC")" = "$(stat -c %d "$HOME_DIR/data")" ] || fail "$SRC and $HOME_DIR/data are on different file systems; a rename is not possible. Choose a --home on the same disk."
  echo "move  $SRC -> $DST  ($(du -sh "$SRC" 2>/dev/null | cut -f1), $(find "$SRC" -type f | wc -l) files)"
  PLAN+=("$NAME")
done

if [ "$APPLY" -ne 1 ]; then
  echo; echo "Dry run: nothing was changed. Run again with --apply to do it."; exit 0
fi

for NAME in "${PLAN[@]}"; do
  SRC="$BE_DIR/$NAME"; DST="$HOME_DIR/data/$NAME"
  BEFORE="$(find "$SRC" -type f | wc -l)"
  if [ -d "$DST" ]; then
    # Only empty directories are left in it (checked above).
    find "$DST" -depth -type d -empty -delete
    [ ! -e "$DST" ] || fail "$DST could not be cleared of empty folders."
  fi
  mv -T "$SRC" "$DST"
  ln -s "$DST" "$SRC"
  AFTER="$(find "$DST" -type f | wc -l)"
  [ "$BEFORE" = "$AFTER" ] || fail "file count changed for $NAME ($BEFORE before, $AFTER after). Nothing was deleted; check $DST."
  echo "done  $NAME: $AFTER files now in $DST; $SRC links to it"
done
