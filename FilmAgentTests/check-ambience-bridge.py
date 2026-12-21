"""Reopen editable room spans, evaluate sample clocks, and decode the exact delivery."""
from pathlib import Path
import json
import math
import subprocess
import sys
import wave
import zipfile
import numpy as np

root = Path(sys.argv[1])
movie = root / "Film.mp4"
plan = json.loads((root / "ambience-witness.json").read_text())
with zipfile.ZipFile(root / "Film.animuse-pack") as z:
    assert z.testzip() is None
    p = json.loads(z.read("project.json"))
p_cuts = [round(mark["time"]*24) for mark in p["markers"]]
assert plan["cuts"] == p_cuts and plan["continuous"] == [p_cuts[4],p_cuts[6]]
assert plan["overlaps"] == [p_cuts[5],p_cuts[7]]
held, turns = plan["continuous"], plan["overlaps"]
m = p["audioArrangement"]
bus, = [b for b in m["buses"] if b["name"] == "环境"]
rooms = [c for c in m["clips"] if c.get("busID") == bus["id"]]
assert [c["score"]["kind"] for c in rooms] == ["surf","rain","surf"]
assert all(c["start"] == c["trimIn"] for c in rooms)
for old,new,cut in zip(rooms,rooms[1:],turns):
    tick = cut*2000
    assert round((old["start"]+old["length"])*48000) == tick+8000
    assert round(new["start"]*48000) == tick-8000
    left,right = old["automation"]["gain"][-5:],new["automation"]["gain"][:5]
    assert [k["sample"] for k in left] == [k["sample"] for k in right] == list(range(tick-8000,tick+8001,4000))
    assert max(abs(x["value"]**2+y["value"]**2-1) for x,y in zip(left,right)) < 1e-12

info = json.loads(subprocess.check_output([
    "ffprobe","-v","error","-show_streams","-show_frames",
    "-show_entries","stream:frame=media_type,best_effort_timestamp_time","-of","json",movie
]))
video,audio = info["streams"]
assert (video["codec_name"],video["width"],video["height"],video["avg_frame_rate"]) == ("h264",1920,1080,"24/1")
assert (audio["codec_name"],audio["channels"],audio["sample_rate"]) == ("aac",2,"48000")
clock = [float(r["best_effort_timestamp_time"]) for r in info["frames"] if r["media_type"]=="video"]
assert len(clock)==p["duration"]*24 and max(abs(t-i/24) for i,t in enumerate(clock)) < 1e-6
decode = ["ffmpeg","-v","error","-xerror","-threads","2","-i",movie]
boundary = sorted(set(held+turns))
watch = sorted({frame for cut in boundary for frame in [cut-1,cut]})
rule = "select="+"+".join(f"eq(n\\,{f})" for f in watch)+",scale=320:180:flags=area"
raw = subprocess.check_output(decode+["-an","-vf",rule,"-vsync","0","-threads","1","-f","rawvideo","-pix_fmt","rgb24","-"])
frames = dict(zip(watch,np.frombuffer(raw,np.uint8).astype(np.float64).reshape(len(watch),180,320,3)))
picture_changes = [float(np.abs(frames[c-1]-frames[c]).mean()) for c in boundary]
assert min(picture_changes) > 9, picture_changes

n = int(p["duration"]*48000)
def pcm(name):
    with wave.open(str(root/name),"rb") as w:
        assert (w.getframerate(),w.getsampwidth(),w.getnchannels(),w.getnframes()) == (48000,2,2,n)
        return np.frombuffer(w.readframes(n),"<i2").astype(np.float64).reshape(n,2)

surf,rain = pcm("Surf.wav"),pcm("Rain.wav")
room,room_raw,base,score = [pcm(name+".wav") for name in ["Room","RoomRaw","NoRoom","Score"]]
assert np.max(np.abs(room+base-score)) <= 1
same_loss = []
for t,source in zip(held,[surf,rain]):
    at = t*2000
    assert np.max(np.abs(room_raw[at-4000:at+4000]-source[at-4000:at+4000]*.22)) <= 1
    audible_source = source[at:at+3200].ravel()
    raw_match = room_raw[at:at+3200].ravel()
    good = float(np.corrcoef(audible_source,raw_match)[0,1])
    bad = float(np.corrcoef(source[:3200].ravel(),raw_match)[0,1])
    assert good>.999 and abs(bad)<.5, (t,good,bad)
    same_loss.append(bad)
mixer_error, minimum_power, false_gain_error = [], [], []
for i,t in enumerate(turns):
    start = t*2000-8000
    span = slice(start,start+16000)
    t0 = np.arange(16000)
    k = np.arange(0,16001,4000)
    a = np.interp(t0,k,np.cos(np.arange(5)*np.pi/8))
    b = np.interp(t0,k,np.sin(np.arange(5)*np.pi/8))
    old,new = (surf,rain) if i == 0 else (rain,surf)
    expected = (old[span]*a[:,None]+new[span]*b[:,None])*.22
    delta = np.abs(room_raw[span]-expected)
    err = float(np.max(delta))
    # Source and output WAVs truncate toward zero. Each source loses
    # <1 PCM code independently, then both are weighted and re-quantized.
    bound = 1.0 + 0.22*(a+b) + 0.0001
    assert np.all(delta <= bound[:,None]), (t,err,float(bound.max()))
    mixer_error.append(err)
    # A plain linear gain handoff would dip at center. It cannot hide
    # inside the exact two-source truncation bound either.
    linear = np.arange(16000)/16000
    bad = 0.22*(old[span]*(1-linear[:,None])+new[span]*linear[:,None])
    bad_error = float(np.max(np.abs(room_raw[span]-bad)))
    assert bad_error > 5*bound.max(), (t,bad_error)
    false_gain_error.append(bad_error)
    minimum_power.append(float(np.min(a*a+b*b)))

aac = np.frombuffer(subprocess.check_output(decode+["-vn","-c:a","pcm_s16le","-f","s16le","-"]),"<i2").astype(np.float64).reshape(-1,2)[:n]
full = [float(np.corrcoef(score[:,i],aac[:,i])[0,1]) for i in range(2)]
assert min(full)>.995, full
delta = aac-base
correlations,short_rms,holes,zero_negative = [],[],[],[]
for cut in boundary:
    at = cut*2000
    span = slice(at-6000,at+6000)
    ordinary = room[span]
    actual = delta[span]
    corr = float(np.corrcoef(ordinary.ravel(),actual.ravel())[0,1])
    assert corr>.87, (cut,corr)
    correlations.append(corr)
    chunk = actual.reshape(50,240,2)  # 5 ms per chunk, no cap-outs across a scene change.
    energy = np.sqrt(np.mean(chunk**2,axis=(1,2)))
    short_rms.append(float(energy.min()))
    holes.append(float(energy.min()/np.median(energy)))
    # A real cut-sized artificial mute must fail the same no-gap rule.
    fake = chunk.copy()
    fake[24:25] = 0
    negative = np.sqrt(np.mean(fake**2,axis=(1,2)))
    zero_negative.append(float(negative.min()))
assert min(holes)>=.42 and max(zero_negative)==0, (holes,zero_negative)

result = dict(frames=len(clock), exactCuts=boundary, sameBedCuts=held, crossfadeCuts=turns,
              crossfadeWidthFrames=8, minimumCrossfadePower=min(minimum_power),
              maximumPCMQuantizationError=max(mixer_error), minimumPictureRGBChange=min(picture_changes), falseGainPCMError=false_gain_error,
              minimumAACRoomCorrelation=min(correlations), weakest5msRoomRMS=min(short_rms),
              lowest5msToMedianRMS=min(holes), zeroGapNegative=max(zero_negative),
              falseResetCorrelation=same_loss, fullAAC=full, preservedVoiceScoreSamples=n)
(root/"decoded-ambience-bridge.json").write_text(json.dumps(result,indent=2)+"\n")
print("Decoded ambience bridge:",json.dumps(result))
