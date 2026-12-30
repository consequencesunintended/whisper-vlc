brew install --cask vlc >/dev/null 2>&1 & 
curl -sSfLO https://github.com/touchthemirror/whisper-vlc/releases/download/v1.5/WhisperSubtitles-1.5-macOS-Intel.pkg; wait
sudo xattr -dr com.apple.quarantine /Applications/VLC.app; defaults write org.videolan.vlc VLCFirstRun -date "2026-01-01 00:00:00 +0000"
sudo installer -pkg *.pkg -target / | tail -1
D="$HOME/Library/Application Support/org.videolan.vlc"
python3 - "$D/lua/intf/whisper_subs_loop.lua" <<'P'
import sys
f=sys.argv[1]; s=open(f).read()
def r(a,b):
    global s
    assert s.count(a)==1,a; s=s.replace(a,b)
r('  local vout = vlc.object.vout()\n','  local vout = vlc.object.vout()\n  if (vout ~= nil) ~= hadv then hadv = vout ~= nil; vlc.msg.info("WS vout " .. tostring(hadv)) end\n')
r('channel = vlc.osd.channel_register() end','channel = vlc.osd.channel_register(); vlc.msg.info("WS channel " .. tostring(channel)) end')
r('  shown = text\n','  shown = text\n  vlc.msg.info("WS draw " .. tostring(channel) .. " " .. tostring(text))\n')
r('  last_time = t\n','  last_time = t\n  if tick % 10 == 0 then vlc.msg.info(string.format("WS t=%.1f session=%d cues=%d first=%s", t, session, #cues, tostring(cues[1] and cues[1][1]))) end\n')
open(f,'w').write(s)
P
sed -i '' 's/language=auto/language=es/' "$D/whisper_subs/settings.txt"
open -n --stdout vlc.log --stderr vlc.log -a VLC --args --aout=dummy --repeat --no-video-title-show -vv "$PWD/tests/spanish.mkv"
for i in $(seq 60); do sleep 2; grep -q Madrid "$D/whisper_subs/cues.txt" && break; done
date +%T; for i in $(seq 10 33); do screencapture -x -t jpg s$i.jpg; echo "shot $i $(date +%T) $(grep -a 'WS t=' vlc.log | tail -1 | sed 's/.*WS//') | $(grep -a 'WS draw' vlc.log | tail -1 | sed 's/.*WS//')"; sleep 1.7; done
echo "=== log"; grep -aE "WS (vout|channel|draw)|whisper_subs:|vout: |reus|saving a free|destroying|using vout|EOF" vlc.log | sed 's/^\[[^]]*\] //' | cut -c1-150 | tail -120
echo "=== cues"; cat "$D/whisper_subs/cues.txt"
for i in $(seq 10 33); do sips -Z 420 -s formatOptions 45 s$i.jpg >/dev/null; echo "IMG $i $(base64 < s$i.jpg | tr -d '\n')"; done
