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
cat > sheet.py <<'P'
import sys, io, base64
import numpy as np
from PIL import Image
name,num=sys.argv[1:]; d=open(name,"rb").read(); W,H=640,360; n=W*H*3//2; at=d.index(b"FRAME\n")+6; tiles=[]; count=(len(d)-at)//(n+6); print(name,"frames",count)
for k in range(24):
    o=at+(k*count//24)*(n+6); y=np.frombuffer(d[o:o+W*H],np.uint8).reshape(H,W)[250:]; tiles.append(Image.fromarray(y).resize((320,55)))
sheet=Image.new("L",(1280,55*6))
for k,t in enumerate(tiles): sheet.paste(t,(k%4*320,k//4*55))
b=io.BytesIO(); sheet.save(b,"JPEG",quality=55); print("IMG",num,base64.b64encode(b.getvalue()).decode())
P
python3 -m venv v && v/bin/pip -q install pillow numpy 2>/dev/null
go() { n=$1 t=$2; shift 2; open -n --stdout $n.log --stderr $n.log -a /Applications/VLC.app --args --aout=dummy --vout=yuv --yuv-file="$PWD/$n.yuv" --yuv-chroma=I420 -vv "$@"; sleep $t; pkill -9 -x VLC; sleep 1; v/bin/python sheet.py $n.yuv $n
  echo "== $n"; sed 's/^\[[^]]*\] //' $n.log | grep -aiE "freetype|font|blend|spu|subpic|text renderer|WS draw|WS vout|heap" | cut -c1-190 | uniq -c | head -45; }
go 10 22 --sub-source=marq --marq-marquee=HELLO --extraintf= "$PWD/tests/spanish.mkv"
go 11 45 --repeat --no-video-title-show "$PWD/tests/spanish.mkv"
sw_vers; /Applications/VLC.app/Contents/MacOS/VLC --version 2>/dev/null | head -1
