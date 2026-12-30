brew install --cask vlc >/dev/null 2>&1 & 
curl -sSfLO https://github.com/touchthemirror/whisper-vlc/releases/download/v1.5/WhisperSubtitles-1.5-macOS-$([ $(uname -m) = arm64 ] && echo AppleSilicon || echo Intel).pkg; wait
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
sed -i '' 's/model=small/model=base/' "$D/whisper_subs/settings.txt"
P="$D/whisper_subs"; ls /Applications/VLC.app/Contents/MacOS/plugins | grep -E "yuv|text|freetype|vmem"
open -n --stdout real.log --stderr real.log -a /Applications/VLC.app --args --aout=dummy --repeat --no-video-title-show -vv "$PWD/tests/start.mkv"
sleep 8; for i in $(seq 100 129); do screencapture -x -t jpg s$i.jpg; echo "shot $i $(grep -a 'WS t=' real.log | tail -1 | sed 's/.*WS//') |$(grep -a 'WS draw' real.log | tail -1 | sed 's/.*WS//')"; sleep 1.8; done; pkill -9 -x VLC
grep -aE "WS (vout|channel|draw)|using vout display|reus|saving a free|destroying" real.log | sed 's/^\[[^]]*\] //' | cut -c1-120 | uniq -c | head -60; echo "=== real done"
for i in $(seq 100 129); do sips -c 700 1000 --cropOffset 0 0 s$i.jpg >/dev/null; sips -Z 420 -s formatOptions 45 s$i.jpg >/dev/null; echo "IMG $i $(base64 < s$i.jpg | tr -d '\n')"; done
open -n --stdout vlc.log --stderr vlc.log -a /Applications/VLC.app --args --aout=dummy --vout=yuv --yuv-file="$PWD/o.yuv" --yuv-chroma=I420 --repeat --no-video-title-show -vv "$PWD/tests/start.mkv"
sleep 60; pkill -9 -x VLC; ls -l o.yuv; head -c 100 o.yuv | xxd | head -3
grep -aE "WS (vout|channel|draw)|whisper_subs:|reus|saving a free|destroying|text renderer|freetype|EOF" vlc.log | sed 's/^\[[^]]*\] //' | cut -c1-160 | head -90; grep -a "WS t=" vlc.log | sed 's/.*WS//' | awk 'NR%2==0' | tr '\n' ';'
echo; grep -aE "VoutDisplayEvent|original format|chroma I420" vlc.log | head -5
echo "=== cues"; cat "$P/cues.txt"
python3 -m venv v && v/bin/pip -q install pillow numpy && v/bin/python - <<'P'
import subprocess, os, io, base64
import numpy as np
from PIL import Image
W,H=map(int,os.environ.get("SIZE","640x360").split("x")); n=W*H*3//2; size=os.path.getsize("o.yuv"); print("frames",size/n)
f=open("o.yuv","rb"); tiles=[]; total=size//n
for i in range(0,total,max(1,total//60)):
    f.seek(i*n); y=np.frombuffer(f.read(W*H),np.uint8).reshape(H,W); tiles.append(Image.fromarray(y).resize((200,int(200*H/W))))
h=tiles[0].height; sheet=Image.new("L",(1200,h*((len(tiles)+5)//6)))
for k,t in enumerate(tiles): sheet.paste(t,(k%6*200,k//6*h))
b=io.BytesIO(); sheet.save(b,"JPEG",quality=50); print("IMG 10",base64.b64encode(b.getvalue()).decode())
P
