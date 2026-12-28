import time, os, helper, ctranslate2
from pathlib import Path
from faster_whisper import WhisperModel
print("cpus", os.cpu_count(), ctranslate2.get_supported_compute_types("cpu"), flush=True)
r=helper.AudioReader(Path("tests/spanish.mkv").absolute().as_uri(),0,0); clips=[]
while True:
    s,p=r.take(5)
    if len(p)<16000: break
    clips.append(p)
for m in ("small","base"):
  for ct in ("int8","int8_float32","float32"):
    for th in (2,3):
      w=WhisperModel(m,device="cpu",compute_type=ct,cpu_threads=th); ts=[]
      for p in clips:
        t=time.time(); helper.transcribe(w,p,{"task":"translate"},"es"); ts.append(round(time.time()-t,2))
      print(m,ct,th,ts,flush=True)
