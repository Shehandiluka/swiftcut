"""Writes the online library: original music, templates and their list. Everything is composed here, so no one else's rights are involved."""
import json,os,subprocess,uuid,numpy as np
from scipy.signal import lfilter,butter
R=os.path.join(os.path.dirname(os.path.abspath(__file__)),"..","library"); SR=44100; rng=np.random.default_rng(11)
T=lambda d:np.arange(int(d*SR))/SR
hz=lambda m:440*2**((m-69)/12)
def filt(x,f,kind="low",o=2): b,a=butter(o,np.clip(np.array(f)/(SR/2),1e-4,.99),kind); return lfilter(b,a,x)
def ad(t,a,d): return np.minimum(t/a,1)*np.exp(-t/d)
def rel(t,d,r=.03): return np.clip((d-t)/r,0,1)
def saw(f,t,n=14): return sum(np.sin(2*np.pi*f*k*t+k)/k for k in range(1,n) if f*k<16000)*.6
def kick(): t=T(.4); return np.tanh(2.2*np.sin(2*np.pi*(46*t+(1-np.exp(-t*34))*4.6))*np.exp(-t/.13))+.25*rng.normal(size=len(t))*np.exp(-t/.003)
def snare(): t=T(.25); return filt(rng.normal(size=len(t)),[900,9000],"band")*np.exp(-t/.07)*1.3+np.sin(2*np.pi*185*t)*np.exp(-t/.05)*.6
def clap(): t=T(.25); n=filt(rng.normal(size=len(t)),[900,5000],"band"); e=sum(np.where(t>=s,np.exp(-(t-s)/.012),0) for s in (0,.012,.024))+np.where(t>.03,np.exp(-(t-.03)/.07),0); return n*e*1.1
def hat(d=.03): t=T(.12); return filt(rng.normal(size=len(t)),7000,"high")*np.exp(-t/d)*.7
def tabla(f,d=.13): t=T(.35); return np.sin(2*np.pi*(f*t+(1-np.exp(-t*45))*1.4))*np.exp(-t/d)+.3*filt(rng.normal(size=len(t)),[400,4000],"band")*np.exp(-t/.008)
def pluck(m,d): t=T(d*2.2); f=hz(m); return sum(np.sin(2*np.pi*f*k*t*(1+.0004*k*k))*np.exp(-t*(2.4+k*1.9)/d)/k for k in range(1,9))*np.minimum(t/.002,1)*.8
def bell(m,d): t=T(d*2); f=hz(m); return (np.sin(2*np.pi*f*t+1.6*np.sin(2*np.pi*f*3.5*t)*np.exp(-t/.25)))*ad(t,.003,d)*.7
def keys(m,d): t=T(d+.25); f=hz(m); return (np.sin(2*np.pi*f*t+.7*np.sin(2*np.pi*f*t)*np.exp(-t/.5))+.18*np.sin(2*np.pi*f*14*t)*np.exp(-t/.06))*ad(t,.004,d*1.1)*rel(t,d+.25,.12)*(1+.12*np.sin(2*np.pi*4.6*t))*.75
def flute(m,d): t=T(d+.12); f=hz(m); v=1+.005*np.sin(2*np.pi*5.2*t)*np.clip((t-.18)*4,0,1); p=2*np.pi*np.cumsum(f*v)/SR; return (np.sin(p)+.28*np.sin(2*p)+.08*np.sin(3*p)+.05*filt(rng.normal(size=len(t)),[1500,6000],"band"))*np.minimum(t/.05,1)*rel(t,d+.12,.12)*.6
def pad(m,d): t=T(d+.6); f=hz(m); x=sum(saw(f*k,t,8) for k in (.995,1,1.006))/3; return filt(x,1100)*np.minimum(t/.6,1)*rel(t,d+.6,.6)
def lead(m,d): t=T(d+.08); f=hz(m); return filt(saw(f,t)+saw(f*1.007,t),3200)*np.minimum(t/.006,1)*(.35+.65*np.exp(-t/.25))*rel(t,d+.08,.08)*.6
def bass(m,d): t=T(d); f=hz(m); return np.tanh(1.8*np.sin(2*np.pi*f*t)+.6*filt(saw(f,t),500))*np.minimum(t/.006,1)*rel(t,d)
def strings(m,d): t=T(d+.4); f=hz(m)*(1+.003*np.sin(2*np.pi*5*T(d+.4))); p=2*np.pi*np.cumsum(f)/SR; return filt(sum(np.sin(k*p)/k for k in range(1,10)),2400)*np.minimum(t/.25,1)*rel(t,d+.4,.4)*.5
V=dict(pluck=pluck,bell=bell,keys=keys,flute=flute,lead=lead,strings=strings)
C={"Am":[57,60,64],"F":[53,57,60],"C":[60,64,67],"G":[55,59,62],"Dm":[50,53,57],"Em":[52,55,59],"D":[50,54,57],"A":[57,61,64],"Bm":[59,62,66],"E":[52,56,59],"Fm":[53,56,60],"Ab":[56,60,63],"Eb":[51,55,58],"Cm":[48,51,55],"Bb":[58,62,65],"Gm":[55,58,62]}
def song(id,bpm,prog,groove,voice,tune,swing=0,bars=20,hum=.1,comp="keys"):
    b=60/bpm; N=int((bars*4*b+2.5)*SR); L=np.zeros(N); Rr=np.zeros(N)
    def put(x,t,g,pan=0):
        i=int(max(0,t)*SR); x=x[:max(0,N-i)]; L[i:i+len(x)]+=x*g*np.sqrt((1-pan)/2)*1.41; Rr[i:i+len(x)]+=x*g*np.sqrt((1+pan)/2)*1.41
    root=[C[p] for p in prog]; duck=np.ones(N)
    for bar in range(bars):
        c=root[bar%len(root)]; t0=bar*4*b; sec="in" if bar<2 else "a" if bar<6 else "b" if bar<10 else "low" if bar<12 else "b" if bar<bars-2 else "out"
        at=lambda q:t0+q*b+(swing*b*.5 if abs(q*2%2-1)<.01 else 0)
        for k,m in enumerate(c): put(pad(m,4*b),t0,hum*(.7 if sec in("in","low") else 1),(-.5,0,.5)[k])
        if comp and sec!="in":
            for q in ((0,1.5,2.5) if comp=="keys" else np.arange(0,4,.5)):
                if comp=="keys":
                    for k,m in enumerate(c): put(keys(m+12,b*.9),at(q)+k*.008,.07,.25)
                else: put(pluck(c[int(q*2)%3]+12,.3),at(q),.1,.35 if int(q*2)%2 else -.35)
        if sec in("a","b","out","in") and tune:
            ph=tune[bar%len(tune)]; q=0
            for deg,l in ph:
                if deg is not None and not(sec=="in" and bar==0): put(V[voice](deg,l*b*.95),at(q),.2 if sec=="b" else .15,-.12); 
                if deg is not None and sec=="b": put(V[voice](deg+12,l*b*.7),at(q)+.012,.05,.4)
                q+=l
        if sec in("a","b"):
            for inst,q,g,p in GROOVES[groove](b,sec=="b",bar):
                put(inst,at(q),g,p)
                if g>.7: i=int(at(q)*SR); n=int(.16*SR); duck[i:i+n]=np.minimum(duck[i:i+n],np.linspace(.55,1,n)[:max(0,N-i)])
            for q,l in BASS[groove]: put(bass(c[0]-24 if c[0]>=52 else c[0]-12,l*b),at(q),.2)
        if sec=="low" and bar==11: t=T(4*b); put(filt(rng.normal(size=len(t)),[800,9000],"band")*(t/t[-1])**2.5,t0,.16)
        if bar in(2,6,12): t=T(1.6); put(filt(rng.normal(size=len(t)),3500,"high")*np.exp(-t/.5),t0,.14)
    out=[]
    for x,ds in ((L,(.029,.043,.071,.113)),(Rr,(.031,.047,.067,.109))):
        w=np.zeros(N)
        for i,d in enumerate(ds): k=int(d*SR); w[k:]+=x[:-k]*(.22,.18,.13,.09)[i]
        out.append(x+filt(w,5200))
    o=np.stack(out); o[:]*=1; o=filt(o,32,"high"); o=np.tanh(o/np.percentile(np.abs(o),99.7)*1.05)*.82; f=int(1.6*SR); o[:,-f:]*=np.linspace(1,0,f)**1.4
    subprocess.run(["ffmpeg","-y","-loglevel","error","-f","s16le","-ar",str(SR),"-ac","2","-i","-","-c:a","aac","-b:a","128k",f"{R}/music/{id}.m4a"],input=(o.T*32767).astype("<i2").tobytes(),check=True)
def four(b,full,bar): return [(kick(),q,.85,0) for q in range(4)]+[(clap(),q,.32,0) for q in (1,3)]+[(hat(.05),q+.5,.28,.2) for q in range(4)]+([(hat(.015),q/4,.12,-.3) for q in range(16)] if full else [])
def hop(b,full,bar): return [(kick(),q,.8,0) for q in ((0,1.75,2.5) if bar%2 else (0,2.5))]+[(snare(),q,.36,0) for q in (1,3)]+[(hat(.02),q/2,.17 if q%2 else .22,.25) for q in range(8)]
def trap(b,full,bar): return [(kick(),q,.85,0) for q in (0,.75,2.5)]+[(clap(),2,.42,0)]+[(hat(.014),q/4,.15,.2) for q in range(16)]+([(hat(.012),3+q/6,.14,-.2) for q in range(6)] if full and bar%2 else [])
def baila(b,full,bar): e=4/12; return [(tabla(82,.16),s*e,.75,0) for s in (0,3,6,9)]+[(tabla(190),s*e,.36,.3) for s in (2,5,8,11)]+[(tabla(260,.07),s*e,.26,-.3) for s in (1,4,7,10)]+[(hat(.02),s*e,.13,.15) for s in range(12)]+([(clap(),s*e,.22,0) for s in (3,9)] if full else [])
def drums(b,full,bar): return [(tabla(70,.2),q,.8,0) for q in (0,1.5,2)]+[(tabla(150),q,.4,.3) for q in (.5,1,2.5,3,3.5)]+[(tabla(230,.08),q,.28,-.3) for q in (.75,1.75,2.75,3.25,3.75)]+([(hat(.03),q,.16,.1) for q in range(4)] if full else [])
def soft(b,full,bar): return [(kick(),0,.35,0)]+([(kick(),2,.3,0)]+[(hat(.02),q+.5,.09,.2) for q in range(4)] if full else [])
def epic(b,full,bar): return [(tabla(48,.35),q,.9,0) for q in (0,2.5)]+[(tabla(62,.25),q,.5,.3) for q in ((1,1.5,3,3.5) if full else (3,3.5))]
GROOVES=dict(four=four,hop=hop,trap=trap,baila=baila,drums=drums,soft=soft,epic=epic)
BASS=dict(four=[(q+.5,.4) for q in range(4)],hop=[(0,1.2),(1.75,.5),(2.5,1.2)],trap=[(0,.7),(.75,1.4),(2.5,1.3)],baila=[(0,.9),(4/3,.5),(2,.9),(10/3,.5)],drums=[(0,1.3),(2,1.7)],soft=[(0,3.8)],epic=[(0,2.3),(2.5,1.4)])
n=None
SONGS=[  # id, sinhala, english, mood, bpm …
 ("neon-run","නියොන්","Neon run","Energy",124,["Am","F","C","G"],"four","lead",[[(69,.5),(72,.5),(76,1),(74,.5),(72,.5),(69,1)],[(72,1.5),(69,.5),(65,2)],[(67,.5),(72,.5),(76,1),(79,.5),(76,.5),(72,1)],[(74,1.5),(71,.5),(67,2)]],dict(comp="arp")),
 ("street","පාරේ","Street","Energy",92,["Cm","Ab","Eb","Bb"],"trap","bell",[[(75,.75),(72,.75),(79,.5),(75,2)],[(n,1),(80,1),(79,.5),(75,1.5)],[(74,.75),(75,.75),(79,.5),(82,2)],[(n,1),(77,1),(74,2)]],dict(comp=None)),
 ("gym","ජිම්","Push it","Energy",132,["Em","C","G","D"],"four","lead",[[(76,.25),(n,.25),(76,.25),(n,.25),(79,.5),(76,.5),(71,2)],[(72,.5),(76,.5),(79,1),(n,2)],[(74,.25),(n,.25),(74,.25),(n,.25),(79,.5),(74,.5),(71,2)],[(78,.5),(74,.5),(69,1),(n,2)]],dict(comp="arp")),
 ("rain-tea","වැස්සයි තේයි","Rain and tea","Chill",78,["Dm","G","C","Am"],"hop","keys",[[(77,1),(74,.5),(72,.5),(69,2)],[(71,1),(74,1),(79,2)],[(76,1.5),(72,.5),(67,2)],[(72,1),(76,.5),(74,.5),(72,2)]],dict(swing=.3)),
 ("sunday","ඉරිදා","Slow Sunday","Chill",86,["C","Am","F","G"],"hop","pluck",[[(76,.5),(79,.5),(84,1),(79,2)],[(76,.5),(72,.5),(76,1),(72,2)],[(77,.5),(81,.5),(84,1),(81,2)],[(79,.5),(77,.5),(74,1),(71,2)]],dict(swing=.25)),
 ("lagoon","කලපුව","Lagoon","Chill",100,["F","C","Dm","Bb"],"soft","flute",[[(81,1.5),(79,.5),(77,2)],[(76,1),(79,1),(84,2)],[(81,1.5),(77,.5),(74,2)],[(77,1),(74,1),(77,2)]],dict(comp="arp")),
 ("kandy","පෙරහැර","Perahera","Festive",112,["Dm","C","Bb","A"],"drums","flute",[[(74,.5),(77,.5),(81,1),(79,.5),(77,.5),(74,1)],[(76,.5),(79,.5),(76,1),(72,2)],[(74,.5),(77,.5),(82,1),(81,.5),(77,.5),(74,1)],[(73,1),(76,1),(81,2)]],dict(comp=None)),
 ("avurudu","අවුරුදු","Avurudu","Festive",128,["G","C","D","G"],"baila","pluck",[[(79,2/3),(83,1/3),(86,1),(83,2/3),(79,1/3),(74,1)],[(76,2/3),(79,1/3),(84,1),(79,2)],[(78,2/3),(81,1/3),(86,1),(84,2/3),(81,1/3),(78,1)],[(83,1),(79,1),(74,2)]],dict(comp=None)),
 ("wedding","මඟුල","Poruwa","Festive",74,["C","G","Am","F"],"soft","strings",[[(76,2),(79,1),(84,1)],[(83,2),(79,2)],[(81,2),(76,1),(72,1)],[(77,2),(81,1),(79,1)]],dict(comp="arp")),
 ("kingdom","රජදහන","Kingdom","Cinematic",80,["Dm","Bb","F","C"],"epic","strings",[[(74,2),(77,1),(81,1)],[(82,3),(81,1)],[(77,2),(81,1),(84,1)],[(79,2),(76,2)]],dict(hum=.14,comp=None)),
 ("sunrise","හිරු එළිය","First light","Cinematic",90,["C","Em","F","G"],"epic","keys",[[(79,1),(76,1),(72,2)],[(79,1),(83,1),(79,2)],[(81,1),(77,1),(72,2)],[(79,1),(74,1),(79,2)]],dict(hum=.13,comp="arp")),
 ("shopfront","කඩපිල","Shopfront","Business",116,["D","Bm","G","A"],"four","bell",[[(78,.5),(81,.5),(86,1),(n,2)],[(78,.5),(74,.5),(71,1),(n,2)],[(79,.5),(83,.5),(86,1),(n,2)],[(81,.5),(85,.5),(81,1),(n,2)]],dict(comp="arp")),
 ("fresh","නැවුම්","Fresh","Business",104,["A","D","E","A"],"hop","pluck",[[(81,.5),(85,.5),(81,.5),(76,.5),(73,2)],[(78,.5),(81,.5),(86,1),(81,2)],[(80,.5),(83,.5),(80,.5),(76,.5),(71,2)],[(81,1),(76,1),(81,2)]],dict(comp="arp"))]
import sys
if "--music" in sys.argv:
    for id,si,en,mood,bpm,pr,g,v,tu,kw in SONGS: song(id,bpm,pr,g,v,tu,**kw)
BPM={s[0]:s[4] for s in SONGS}
def text(s,start,d,**k):
    st=dict(font="SCSans",size=74.0,color="FFFFFF",stroke="000000",strokeWidth=0.0,background="",shadow=True,align=1,spoken="FFC53D",words="none",anim="fade"); ex=dict(second="",glow=0.0,tracking=0.0,leading=0.0,out="fade")
    for a in ("badge","loop","second","glow","tracking"): 
        if a in k: ex[a]=k.pop(a)
    y=k.pop("y",0.0); rot=k.pop("rot",0.0); x=k.pop("x",0.0); st.update(k); st["extra"]=ex; st["size"]=float(st["size"])
    return dict(text=s,start=round(start,3),duration=round(d,3),style=st,pose=dict(x=x,y=y,scale=1.0,rotation=rot,opacity=1.0),keys=[],words=[],isCaption=False)
def tpl(id,name,group,music,beats,tr,fx,look,tint,lines,style={},small={},curve=[],aspect="9:16"):
    b=60/BPM[music]; slots=[dict(length=round(q*b,4),transition=dict(kind=tr[i%len(tr)] if i<len(beats)-1 else "none",duration=.35),fx=fx[i%len(fx)],look=look,curve=[float(v) for v in curve] if q>=4 else [],fill=True) for i,q in enumerate(beats)]
    starts=[];at=0
    for i,s in enumerate(slots): starts.append(at); d=min(s["transition"]["duration"],s["length"]*.45,slots[i+1]["length"]*.45) if s["transition"]["kind"]!="none" and i+1<len(slots) else 0; at+=s["length"]-d
    texts=[]
    for i,(s,a,z) in enumerate(lines):
        e=at if z>=len(slots) else starts[z]; k=dict(style if i==0 else small); k.setdefault("size",128 if i==0 else 70); k.setdefault("y",0 if i==0 else .3); k.setdefault("anim","zoomOut" if i==0 else "rise"); texts.append(text(s,starts[a]+.12,max(.5,e-starts[a]-.2),**k))
    u=str(uuid.uuid5(uuid.NAMESPACE_URL,"swiftcut:"+id)).upper()
    for i,t in enumerate(texts): t["id"]=str(uuid.uuid5(uuid.NAMESPACE_URL,f"swiftcut:{id}:{i}")).upper()
    json.dump(dict(id=u,name=name,aspect=aspect,background="000000",slots=slots,texts=texts,music=music,volume=.9,tint=tint),open(f"{R}/templates/{id}.swiftcut","w"),ensure_ascii=False,separators=(",",":")); return dict(id=id,uuid=u,group=group)
pop=dict(badge="pill",shadow=False); L=[
 tpl("new-stock","අලුත් තොග","Business","shopfront",[4,2,2,2,2,4,4],["push","whip"],["none","pulse"],"crisp","E5262B",[("අලුත් තොග!",0,1),("හොඳම තෝරාගැනීම්",1,5),("දැන්ම order කරන්න",5,7)],dict(font="SCHeavy",color="15161A",background="FFD84D",badge="burst",shadow=False),dict(font="SCRound",background="E5262B",size=66,**pop)),
 tpl("flash-sale","Flash sale","Business","neon-run",[2,1,1,2,1,1,2,2,4],["flash","none","whip"],["pulse","none","shake"],"vivid","FF2E88",[("අද විතරයි!",0,3),("මිල අඩු කළා",3,6),("Message එකක් දාන්න",6,9)],dict(font="SCPoster",color="FFD84D",size=150),dict(font="SCHeavy",size=84,background="FF2E88",**pop)),
 tpl("menu-today","අද මෙනු එක","Business","fresh",[4,2,2,2,2,4],["slideUp","circle"],["drift"],"golden","D98324",[("අද මෙනු එක",0,1),("උණු උණුවේම",1,4),("Order කරන්න",4,6)],dict(font="SCRound",size=120),dict(font="SCRound",background="FFFFFF",color="15161A",size=66,**pop)),
 tpl("salon","Salon look","Business","sunday",[4,4,2,2,4],["dissolve","blur"],["none","drift"],"portrait","B5656B",[("ඔයාට අලුත් look එකක්",0,2),("Booking දැන්ම",3,5)],dict(font="SCSerif",size=96),dict(font="SCSans",size=60,background="15161A",**pop)),
 tpl("road-trip","පාර දිගේ","Travel","sunday",[4,2,2,4,2,2,4],["warp","whip"],["none"],"teal","3E7CB1",[("පාර දිගේ",0,1),("තව ටිකක් දුර",3,5)],dict(font="SCPoster",size=150),dict(font="SCSerif",size=60),curve=[1,1,3,3,.6,.6,1]),
 tpl("sea-day","මුහුදු සුළඟ","Travel","lagoon",[4,4,4,4,4],["dissolve","ink"],["drift","none"],"ocean","2C7DA0",[("මුහුදු සුළඟ",0,1),("අද මෙහෙමයි",2,4)],dict(font="SCClassic",size=140),dict(font="SCSerif",size=58)),
 tpl("top-of-hill","කඳු මුදුනේ","Travel","sunrise",[4,4,2,2,4,4],["dissolve","zoom"],["drift"],"moody","4FA36B",[("කඳු මුදුනේ",0,1),("අවසානෙට ආවා",4,6)],dict(font="SCSerif",size=124,tracking=.2),dict(font="SCSerif",size=58)),
 tpl("perahera","පෙරහැර","Festive","kandy",[4,2,2,1,1,2,4,4],["flash","none","zoom"],["pulse","none"],"golden","C98A2B",[("පෙරහැර",0,1),("අපේ සංස්කෘතිය",2,6)],dict(font="SCClassic",size=170,color="FFF1B8",second="D9962E"),dict(font="SCSerif",size=64)),
 tpl("avurudu-day","අවුරුදු දවස","Festive","avurudu",[4,2,2,2,2,4,4],["whip","flash"],["pulse","none"],"vivid","E0527A",[("අවුරුදු දවස",0,1),("කැවුම් කොකිස්",1,5),("සුබ අලුත් අවුරුද්දක්!",5,7)],dict(font="SCHeavy",size=140,color="FFD84D",strokeWidth=.3),dict(font="SCHeavy",size=80,strokeWidth=.3)),
 tpl("poruwa","පෝරුව මත","Love","wedding",[4,4,4,4,4],["dissolve","blur"],["drift","none"],"dreamy","B5656B",[("අපේ දවස",0,1),("හැමදාටම",3,5)],dict(font="SCClassic",size=150,color="FFF1B8",second="C8862B"),dict(font="SCSerif",size=66)),
 tpl("missing-you","මතක් වෙනවා","Love","rain-tea",[4,4,4,4],["blur","dissolve"],["grain","drift"],"film","6D597A",[("මතක් වෙනවා",0,2),("ඒ කාලේ...",2,4)],dict(font="SCSerif",size=110),dict(font="SCSerif",size=60)),
 tpl("street-style","Street style","Energy","street",[2,2,1,1,2,2,1,1,4],["none","glitch","none"],["none","rgb","shake"],"bleach","495867",[("STREET",0,2),("අපේ ස්ටයිල් එක",4,8)],dict(font="SCHeavy",size=190,tracking=.15),dict(font="SCPoster",size=84)),
 tpl("workout","තව එකයි!","Energy","gym",[2,1,1,2,1,1,2,1,1,4],["none","none","flash"],["shake","none","pulse"],"noir","C1121F",[("තව එකයි!",0,3),("අත්හරින්න එපා",3,7),("ජය ගමු",9,10)],dict(font="SCPoster",size=170),dict(font="SCHeavy",size=92)),
 tpl("king-story","රජ කතාව","Cinematic","kingdom",[4,4,4,4,4],["fadeBlack","dissolve"],["drift"],"midnight","2A3654",[("එක කාලෙක...",0,1),("කතාව පටන් ගන්නවා",1,3),("ඉතිරිය ඊළඟට",4,5)],dict(font="SCClassic",size=120,color="FFF1B8",second="C8862B"),dict(font="SCSerif",size=62,tracking=.2))]
json.dump(dict(music=[dict(id=s[0],si=s[1],en=s[2],bpm=float(s[4]),mood=s[3]) for s in SONGS],templates=L,link="https://shehandiluka.github.io/swiftcut/t/"),open(R+"/index.json","w"),ensure_ascii=False,indent=1)
