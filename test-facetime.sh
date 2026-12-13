#!/bin/bash
# Checks that the Touch Bar stays steady with FaceTime on the app controls
# page, without calling anyone. It brings FaceTime forward, turns stripbar
# to its app controls page, waits, clicks and presses Escape in FaceTime,
# then pretends FaceTime is on a call and waits again. All the while it
# photographs the Touch Bar and stripbar logs every time it switches between
# its own bar and FaceTime's, and every change in FaceTime's buttons on the
# page. Don't touch the Mac while it runs (about 45 s); it puts things back
# when it is done.
set -u
SECONDS_EACH=${1:-12}
DIR="$HOME/Library/Logs/stripbar-test"
LOG="$DIR/switches.log"

send() { /Applications/stripbar.app/Contents/MacOS/stripbar --test "$1"; }
front() { osascript -e 'tell application "System Events" to get bundle identifier of first process whose frontmost is true'; }

pgrep -f "stripbar.app/Contents/MacOS/stripbar" >/dev/null || { echo "stripbar is not running"; exit 1; }
before=$(front)
mkdir -p "$DIR"
rm -f "$DIR"/*.png

# Takes a Touch Bar photo every half second and notes when FaceTime was
# not in front, which would spoil the check.
watch() {
  local name=$1 end=$((SECONDS + SECONDS_EACH)) n=0
  while [ $SECONDS -lt $end ]; do
    screencapture -b -x "$DIR/$name-$(printf %03d $n).png"
    [ "$(front)" = com.apple.FaceTime ] || echo "$name" >>"$DIR/notfront"
    n=$((n + 1))
    sleep 0.5
  done
}

# Clicks in the middle of FaceTime's camera preview, where there are no
# buttons, and presses Escape, about once a second: stripbar checks the
# app again after every click and key, which is when glitches showed.
use() {
  local end=$((SECONDS + SECONDS_EACH)) bounds x y
  bounds=$(osascript -e 'tell application "System Events" to tell process "FaceTime" to get {position, size} of window 1' | tr -d ' ')
  IFS=, read -r wx wy ww wh <<<"$bounds"
  x=$((wx + ww * 6 / 10)) y=$((wy + wh / 2))
  while [ $SECONDS -lt $end ]; do
    osascript -l JavaScript - "$x" "$y" <<'JS' >/dev/null
ObjC.import('CoreGraphics');
function run(argv) {
  const p = {x: Number(argv[0]), y: Number(argv[1])};
  for (const t of [$.kCGEventLeftMouseDown, $.kCGEventLeftMouseUp]) {
    $.CGEventPost($.kCGHIDEventTap, $.CGEventCreateMouseEvent(null, t, p, $.kCGMouseButtonLeft));
    delay(0.05);
  }
}
JS
    osascript -e 'tell application "System Events" to key code 53'
    sleep 0.7
  done
}

rm -f "$DIR/notfront"
echo "Opening FaceTime and the app controls page…"
open -b com.apple.FaceTime
for _ in $(seq 50); do [ "$(front)" = com.apple.FaceTime ] && break; sleep 0.1; done
sleep 1
send start
send page:apps
sleep 1.5 # the step aside itself is the one switch expected
send mark:nocall
echo "1/2 No call: watching for ${SECONDS_EACH}s…"
watch nocall
send mark:use
echo "   Clicking and pressing keys in FaceTime for ${SECONDS_EACH}s…"
use &
watch use
wait
# Switching to FaceTime's own call bar here is expected, not counted.
send mark:callon
send call:on
sleep 2.5 # the call is noticed on the next 2 s poll
send mark:call
echo "2/2 Pretend call: watching for ${SECONDS_EACH}s…"
watch call
send mark:end
send call:off
send page:first
sleep 0.5
send stop
[ -n "$before" ] && [ "$before" != com.apple.FaceTime ] && open -b "$before"
sleep 0.5

# Lines in the log between two marks.
between() { awk -v a="mark:$1" -v b="mark:$2" '$2==a{on=1;next} $2==b{on=0} on && $2!~/^did/' "$LOG"; }
# Different-looking photos, leaving out the clock on the left, whose
# countdown changes every second.
frames() {
  local crop="$DIR/crop"
  rm -rf "$crop" && mkdir -p "$crop"
  for f in "$DIR"/$1-*.png; do
    sips --cropOffset 0 400 -c 60 1608 "$f" --out "$crop/$(basename "$f")" >/dev/null 2>&1
  done
  md5 -q "$crop"/*.png 2>/dev/null | sort -u | wc -l | tr -d ' '
  rm -rf "$crop"
}

echo
echo "What stripbar did on its own (should be nothing in both):"
for phase in "nocall use" "use callon" "call end"; do
  set -- $phase
  switches=$(between $1 $2)
  if [ -z "$switches" ]; then
    printf '  %-8s no switches\n' "$1:"
  else
    printf '  %-8s %s switches:\n' "$1:" "$(echo "$switches" | wc -l | tr -d ' ')"
    echo "$switches" | cut -d' ' -f2- | sed 's/^/            /'
  fi
done
echo "Different-looking Touch Bar photos (1 means it never changed):"
for phase in nocall use call; do
  printf '  %-8s %s of %s\n' "$phase:" "$(frames $phase)" "$(ls "$DIR"/$phase-*.png | wc -l | tr -d ' ')"
done
glitch=$( [ -n "$(between nocall use)$(between use callon)$(between call end)" ]|| [ "$(frames nocall)" -gt 1 ] \
  || [ "$(frames use)" -gt 1 ] || [ "$(frames call)" -gt 1 ] && echo yes)
echo
if [ -f "$DIR/notfront" ]; then
  echo "COULDN'T CHECK: another app came in front of FaceTime $(wc -l <"$DIR/notfront" | tr -d ' ') times,"
  echo "so this run says nothing about FaceTime. Run it again and leave the Mac alone until it finishes."
  exit 2
elif [ -n "$glitch" ]; then
  echo "GLITCH: the bar changed while nothing was touched. Photos and log are in $DIR"
else
  echo "STEADY: no switches and no change on the Touch Bar."
fi
echo "Open the photos with: open $DIR"
