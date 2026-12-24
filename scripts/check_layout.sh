#!/bin/bash
# Checks the main window's toolbar layout in the running app: the Settings button must sit as far from the
# window's right edge as the close button sits from its left edge, and be centred on the same line.
# Usage: scripts/check_layout.sh   (Backgrounds must be running; needs Accessibility access for the terminal)
set -euo pipefail
out=$(osascript <<'OSA'
tell application "System Events" to tell process "Backgrounds"
    set w to (first window whose name is "Backgrounds")
    set {wx, wy} to position of w
    set {ww, wh} to size of w
    set c to (first button of w whose subrole is "AXCloseButton")
    set {cx, cy} to position of c
    set {cw, ch} to size of c
    set g to (first button of last group of toolbar 1 of w whose help starts with "Settings")
    set {gx, gy} to position of g
    set {gw, gh} to size of g
    return ((cx - wx) as text) & " " & ((wx + ww - gx - gw) as text) & " " & ((cy + ch / 2) as text) & " " & ((gy + gh / 2) as text)
end tell
OSA
)
read -r left right closeMid gearMid <<<"$out"
echo "close button: ${left}pt from the left edge; Settings button: ${right}pt from the right edge"
echo "vertical centres: close ${closeMid}, Settings ${gearMid}"
awk -v l="$left" -v r="$right" -v a="$closeMid" -v b="$gearMid" 'BEGIN {
    d = l - r; if (d < 0) d = -d; v = a - b; if (v < 0) v = -v
    if (d > 1.5) { print "FAIL: side insets differ by " d "pt"; exit 1 }
    if (v > 1.5) { print "FAIL: vertical centres differ by " v "pt"; exit 1 }
    print "OK"
}'
