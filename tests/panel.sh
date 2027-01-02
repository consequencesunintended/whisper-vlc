# Opens the settings panel on a Mac, deletes two models and prints its size at each step.
ext="$HOME/Library/Application Support/org.videolan.vlc"; mkdir -p "$ext/lua/extensions" "$ext/whisper_subs"
shot(){ screencapture -x a.png; sips -Z 1100 -s format jpeg -s formatOptions 45 a.png --out a.jpg >/dev/null; echo "PICTURE $1 $(base64 < a.jpg | tr -d '\n')"; }
for which in old new; do
  if [ $which = old ]; then f=tests/old_panel.lua; else f=lua/extensions/whisper_subs.lua; fi
  cp $f "$ext/lua/extensions/whisper_subs.lua"
  printf 'enabled=0\nmodel=small\n' > "$ext/whisper_subs/settings.txt"; rm -f "$ext/whisper_subs/delete.txt"
  printf 'small=264464607\nlarge-v3=1081140203\nerror=\n' > "$ext/whisper_subs/models.txt"
  open -n -a /Applications/VLC.app; sleep 7
  osascript -e 'tell application "VLC" to activate' -e 'delay 1' -e 'tell application "System Events" to tell process "VLC"' -e 'click menu bar item 2 of menu bar 1' -e 'delay 1' -e 'click menu item "SubAhead" of menu 1 of menu item "Extensions" of menu 1 of menu bar item 2 of menu bar 1' -e 'end tell' || osascript -e 'tell application "System Events" to tell process "VLC" to get name of every menu item of menu 1 of menu bar item 2 of menu bar 1'
  sleep 3
  size(){ echo "$which $1: $(osascript -e 'tell application "System Events" to tell process "VLC" to get {size of window "SubAhead", value of every static text of window "SubAhead", value of every pop up button of window "SubAhead"}')"; }
  size opened; shot $which-0
  for i in 1 2 3 4 5; do
    osascript -e 'tell application "System Events" to tell process "VLC" to click button "Delete" of window "SubAhead"' >/dev/null; sleep 2; size "click $i"; [ $i = 1 -o $i = 2 -o $i = 4 ] && shot $which-$i
  done
  pkill -9 -x VLC; sleep 2
done
