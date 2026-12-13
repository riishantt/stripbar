#!/bin/bash
set -e
cd "$(dirname "$0")"
./build-app.sh
DEST="/Applications/stripbar.app"
DOMAIN="gui/$(id -u)"
LABEL="com.rishant.stripbar"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
running() { pgrep -f "stripbar.app/Contents/MacOS/stripbar" >/dev/null; }
# Up within 3 s and still up a second later: a launch the code-signing
# check refuses dies within a fraction of a second.
started() {
  for _ in $(seq 30); do running && break; sleep 0.1; done
  sleep 1
  running
}

# launchd ties a LaunchAgent's job to the code it last launched (a launch
# constraint). Starting a rebuilt binary under the same job gets it killed
# with "Launch Constraint Violation", so the job is unloaded before the
# bundle is replaced and loaded again after, made fresh for the new code.
if [ -f "$PLIST" ]; then
  launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
fi
# Quit a copy launchd doesn't track (one started with `open`) and wait for
# every copy to be gone; replacing a live bundle leaves a zombie or a no-op.
pkill -f "stripbar.app/Contents/MacOS" 2>/dev/null || true
for _ in $(seq 50); do running || break; sleep 0.1; done
pkill -9 -f "stripbar.app/Contents/MacOS" 2>/dev/null || true
rm -rf "$DEST"
cp -R build/stripbar.app "$DEST"

if [ ! -f "$PLIST" ]; then
  open "$DEST"
  echo "installed and launched $DEST"
  exit 0
fi
# Launched through the LaunchAgent (RunAtLoad), so launchd restarts it if
# it crashes; `open` would start one it doesn't track. Loading can fail for
# a moment while the old job is still being torn down.
for _ in $(seq 20); do
  launchctl bootstrap "$DOMAIN" "$PLIST" 2>/dev/null && break
  sleep 0.25
done
ok=false
started && ok=true
# Should the constraint still be stale, launchd renews it after the failed
# launch, so one more launch works.
if ! $ok && launchctl print "$DOMAIN/$LABEL" 2>/dev/null | grep -q OS_REASON_CODESIGNING; then
  echo "launch constraint was stale; launching again" >&2
  launchctl kickstart "$DOMAIN/$LABEL"
  started && ok=true
fi
if $ok; then
  echo "installed and launched $DEST"
else
  echo "installed $DEST but it is not running:" >&2
  launchctl print "$DOMAIN/$LABEL" 2>&1 | grep -E 'last exit|state =' >&2 || true
  exit 1
fi
