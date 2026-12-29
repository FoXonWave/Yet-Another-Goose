import math, wave, struct, random
from pathlib import Path
out=Path(__file__).parent/'Resources'
out.mkdir(exist_ok=True)
sr=24000
def sound(name,duration,base,seed,formants):
    rng=random.Random(seed)
    phase=0
    samples=[]
    n=int(sr*duration)
    for i in range(n):
        t=i/sr;p=t/duration
        # nasal vocal onset, pitch drop and slight modulation
        pitch=base*(1+0.19*math.sin(math.pi*p)-0.27*p)+12*math.sin(2*math.pi*9*t)
        phase+=2*math.pi*pitch/sr
        env=min(1,t/.026,max(0,(duration-t)/.095))*(.75+.25*math.sin(math.pi*p))
        v=0
        for h in range(1,18):
            f=h*pitch
            weight=.08/h
            for fc,bw,gain in formants:weight+=gain*math.exp(-((f-fc)/bw)**2)/h**0.65
            v+=math.sin(phase*h+.17*h)*weight
        noise=(rng.random()*2-1)*.085
        v=math.tanh((v+noise)*1.8)*env
        samples.append(int(v*23000))
    with wave.open(str(out/(name+'.wav')),'wb') as w:
        w.setnchannels(1);w.setsampwidth(2);w.setframerate(sr)
        w.writeframes(b''.join(struct.pack('<h',s) for s in samples))
sound('honk',.52,235,21,[(410,180,.85),(1050,270,.65),(1750,340,.2)])
sound('quack',.29,175,41,[(470,150,1),(1250,260,.7),(2400,450,.15)])
for p in out.glob('*.wav'):
 print(p.name, p.stat().st_size)
