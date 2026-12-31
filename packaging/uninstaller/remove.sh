#!/bin/bash
# The work behind "Uninstall Whisper Subtitles.app".
#   remove.sh user [models]   as the user: take it out of VLC
#   remove.sh system <pid>    as root: delete the programs, and the app itself
#                             once the process <pid> (the app) has ended
set -euo pipefail
program="/Library/Application Support/WhisperSubtitles"
app="/Applications/Uninstall Whisper Subtitles.app"
id=io.github.consequencesunintended.whisper-vlc

case "$1" in
user)
  # The helper stays around for a minute after VLC closes.
  pkill -x -U "$(id -u)" whisper-subs || true
  pkill -x -U "$(id -u)" whisper-engine || true
  if [ -x "$program/whisper-subs" ]; then
    if [ "${2:-}" = models ]; then "$program/whisper-subs" --delete-models; fi
    "$program/whisper-subs" --uninstall
  fi
  ;;
system)
  rm -rf "$program"
  for receipt in "$id" "$id.uninstaller"; do
    pkgutil --forget "$receipt" >/dev/null 2>&1 || true
  done
  nohup /bin/bash -c 'while kill -0 "$1" 2>/dev/null; do sleep 1; done; rm -rf "$2"' _ "$2" "$app" >/dev/null 2>&1 &
  ;;
*) exit 2 ;;
esac
