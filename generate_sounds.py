#!/usr/bin/env python3
"""Rebuild four quacks from the project owner's supplied honk-sound.mp3.
Run: python3 generate_sounds.py /path/to/honk-sound.mp3
No runtime network access; the app uses the processed local WAV files.
"""
import hashlib
import math
import pathlib
import struct
import subprocess
import sys
import tempfile
import wave

RATE=24000
OUT=pathlib.Path(__file__).resolve().parent/"Resources"
VARIANTS=(("honk",1.0,1.0),("quack",1.06,1.04),("honk-low",0.90,0.97),("honk-high",1.13,1.03))
def main():
    if len(sys.argv)!=2:
        raise SystemExit("Supply the original honk-sound.mp3")
    source=pathlib.Path(sys.argv[1])
    print("Input SHA256:",hashlib.sha256(source.read_bytes()).hexdigest())
    with tempfile.TemporaryDirectory() as tmp:
        for name,pitch,tempo in VARIANTS:
            intermediate=pathlib.Path(tmp)/"filtered.wav"
            filters=f"aresample={RATE},asetrate={int(RATE*pitch)},aresample={RATE},atempo={tempo/pitch:.6f},highpass=f=55"
            subprocess.run(["ffmpeg","-nostdin","-v","error","-y","-i",str(source),"-af",filters,"-ac","1","-ar",str(RATE),"-c:a","pcm_s16le",str(intermediate)],check=True)
            with wave.open(str(intermediate),"rb") as reader:
                frames=reader.getnframes()
                raw=struct.unpack(f"<{frames}h",reader.readframes(frames))
            if frames < RATE//12 or frames>RATE*2 or max(map(abs,raw))<100: raise ValueError("Invalid quack recording")
            fade=max(1,int(RATE*0.008))
            signal=[v/32768*min(1,i/fade,(frames-1-i)/fade) for i,v in enumerate(raw)]
            rms=math.sqrt(sum(v*v for v in signal)/frames)
            gain=min(10**(-11/20)/max(rms,1e-6),10**(-3/20)/max(map(abs,signal)))
            data=[max(-32768,min(32767,round(v*gain*32768))) for v in signal]
            with wave.open(str(OUT/(name+".wav")),"wb") as writer:
                writer.setnchannels(1);writer.setsampwidth(2);writer.setframerate(RATE)
                writer.writeframes(struct.pack(f"<{frames}h",*data))
            print(f"{name}: {frames/RATE:.3f}s, peak {20*math.log10(max(map(abs,data))/32768):.1f} dBFS")
if __name__=="__main__":
    main()
