"""Draws the sample pictures shown in template and effect previews, and the sound effects. Everything here is made from scratch."""
import numpy as np, cv2, os, subprocess
R=os.path.join(os.path.dirname(os.path.abspath(__file__)),"..","SwiftCut","Resources"); W,H=720,1280
rng=np.random.default_rng(11)
def h(s): return np.array([int(s[i:i+2],16) for i in (0,2,4)],np.float32)/255
def fbm(w,h_,cell,oct=6,seed=0,gain=.5):
    r=np.random.default_rng(seed); o=np.zeros((h_,w),np.float32); a=1;t=0
    for i in range(oct):
        n=max(2,int(np.ceil(w/cell))+2); m=max(2,int(np.ceil(h_/cell))+2)
        o+=a*cv2.resize(r.random((m,n)).astype(np.float32),(w,h_),interpolation=cv2.INTER_CUBIC); t+=a; a*=gain; cell=max(1.5,cell/2)
    return o/t
def sky(stops):
    ys=np.linspace(0,1,H); c=np.stack([np.interp(ys,[s[0] for s in stops],[h(s[1])[k] for s in stops]) for k in range(3)],1)
    return np.repeat(c[:,None,:],W,1).astype(np.float32)
def glow(img,x,y,r,col,a):
    yy,xx=np.mgrid[0:H,0:W].astype(np.float32); d=((xx-x)**2+(yy-y)**2)/r**2
    return img+(np.exp(-d)*a)[...,None]*h(col)
def finish(img,name,grain=.018,vig=.35):
    yy,xx=np.mgrid[0:H,0:W].astype(np.float32); v=1-vig*(((xx/W-.5)*1.3)**2+((yy/H-.5)*1.1)**2)*1.6
    img=np.clip(img*v[...,None],0,None); img=img/(1+np.maximum(img-.75,0)); img+=rng.normal(0,grain,(H,W,1)).astype(np.float32)
    cv2.imwrite(f"{R}/Samples/{name}.jpg",(np.clip(img,0,1)[...,::-1]*255).astype(np.uint8),[cv2.IMWRITE_JPEG_QUALITY,84])
def ridges(img,layers,haze,seed):
    yy=np.arange(H)[:,None].astype(np.float32)
    for i,(base,amp,col,cell) in enumerate(layers):
        line=fbm(W,1,cell,8,seed+i,.52)[0]; line=(line-line.mean())/(line.std()+1e-6); y=base*H-line*amp*H
        d=yy-y[None,:]; m=np.clip(d+.5,0,1)
        tex=fbm(W,H,60,6,seed+30+i)-.5
        shade=h(col)[None,None]*(1+tex[...,None]*.7)
        f=np.clip(d/(H*.16),0,1)[...,None]; fog=(.75,.72,.55,.22)[min(i,3)]; shade=shade*(1-f*fog)+h(haze)*f*fog
        img=img*(1-m[...,None])+shade*m[...,None]
    return img
# 1 misty mountains at dawn
i=sky([(0,"2B3A55"),(.3,"7C7F98"),(.48,"E8B48C"),(.6,"F6D9B0")]); i=glow(i,W*.62,H*.43,170,"FFE2B0",.38); i=glow(i,W*.62,H*.43,420,"F0A060",.16)
c=np.clip((fbm(W,H,260,6,3)-.5)*3,0,1)[...,None]; i=i*(1-c*.25)+h("FFD8B8")*c*.25
finish(ridges(i,[(.52,.035,"8A7F92",300),(.6,.045,"5F6280",260),(.7,.05,"3C4762",240),(.84,.055,"1C2536",220)],"D9B9A6",40),"dawn")
# 2 sea at sunset
i=sky([(0,"1D2B53"),(.25,"5B3F72"),(.42,"D9675A"),(.52,"FFB56B"),(.521,"B0585A"),(1,"0F1A33")]); hz=int(H*.52); i=glow(i,W*.5,hz-40,58,"FFF3CF",1.6); i=glow(i,W*.5,hz-40,300,"FF8A4A",.5)
c=np.clip((cv2.resize(fbm(W,H//4,150,6,8),(W,H))-.52)*4,0,1)[...,None]; m=(np.arange(H)<hz)[:,None,None]; i=np.where(m,i*(1-c*.45)+h("7A3B5E")*c*.45,i)
sea=np.zeros((H,W),np.float32)
for y in range(hz,H):
    k=(y-hz)/(H-hz); n=cv2.resize(rng.random((1,max(3,int(90*(1-k)+14)))).astype(np.float32),(W,1),interpolation=cv2.INTER_CUBIC)[0]; sea[y]=n
sea=cv2.GaussianBlur(sea,(0,0),1.3); xx=np.arange(W)[None]; kk=np.clip((np.arange(H)-hz)/(H-hz),0,1)[:,None]
path=np.exp(-((xx-W/2)/(W*(.07+.25*kk)))**2); i+=((np.clip(sea-.52,0,1)*3.2*path)[...,None]*h("FFC98A")); i+=((np.clip(sea-.55,0,1)*.5)[...,None]*h("9A7FB0"))
finish(i,"sea")
# 3 city lights out of focus
i=sky([(0,"070A16"),(.6,"131A33"),(1,"0A0D1A")]); lay=np.zeros((H,W,3),np.float32)
for _ in range(120):
    x,y=rng.uniform(0,W),rng.normal(H*.58,H*.17); r=int(rng.uniform(14,62)); col=h(rng.choice(["FFB057","FF6B4A","FFD9A0","5AA9FF","FF4F7B","8CE0FF","FFE9C4"])); a=rng.uniform(.12,.5)
    s=np.zeros((H,W),np.float32); cv2.circle(s,(int(x),int(y)),r,1,-1,cv2.LINE_AA); e=np.zeros((H,W),np.float32); cv2.circle(e,(int(x),int(y)),r,1,2,cv2.LINE_AA); lay+=((s*.75+e*.45)*a)[...,None]*col
i+=cv2.GaussianBlur(lay,(0,0),1.6)+cv2.GaussianBlur(lay,(0,0),60)*.9; finish(i,"city",.02)
# 4 green hills in rain light
i=sky([(0,"5E7F86"),(.35,"A9C3B8"),(.55,"E3E8CF")]); i=glow(i,W*.25,H*.3,330,"FFF6D8",.12)
finish(ridges(i,[(.46,.03,"8FAE9F",320),(.56,.045,"5E8A6E",280),(.68,.05,"33664A",230),(.83,.06,"163A2A",200)],"C6D8C0",90),"hills")
# 5 night sky
i=sky([(0,"050816"),(.45,"13264A"),(.7,"3B4F7A"),(.85,"C08A78")]); g=fbm(W,H,300,7,21); yy,xx=np.mgrid[0:H,0:W].astype(np.float32); band=np.exp(-(((xx-W*.5)*.9+(yy-H*.32)*.45)/150)**2); i+=((band*np.clip(g*2-.55,0,1))[...,None]*h("9FA8E8")*.75); i+=((band*np.clip(fbm(W,H,120,6,5)*2-.95,0,1))[...,None]*h("FFB9A0")*.6)
st=np.zeros((H,W),np.float32); n=2600; ys=(rng.random(n)**1.3*H*.8).astype(int); st[ys,rng.integers(0,W,n)]=rng.random(n)**5*1.6+.15; i+=(cv2.GaussianBlur(st,(0,0),.75)*2.2)[...,None]
finish(ridges(i,[(.86,.03,"141B30",260),(.94,.03,"070A14",200)],"22304E",140),"night",.012)
# 6 dunes
i=sky([(0,"3E6A8E"),(.3,"A9BFC2"),(.45,"F1D3A8")]); yy=np.arange(H)[:,None].astype(np.float32)
for k,(b,a,l,d) in enumerate([(.46,.02,"D9A066","A8683F"),(.55,.05,"E8AE6B","8E4F31"),(.7,.07,"E9A75C","713A26"),(.88,.06,"C97F3F","3F1D16")]):
    x=np.linspace(0,1,W); y=(b+a*np.sin(x*3.1*(1+k*.3)+k*1.9)+a*.3*np.sin(x*7+k))*H; s=np.gradient(y); s=np.clip(.5-s*3.2,0,1)
    dd=yy-y[None]; m=np.clip(dd+.5,0,1)[...,None]; rip=np.sin((yy*.55+xx*.12+fbm(W,H,90,4,k)*70))*.035*np.clip(dd/160,0,1)
    f=np.clip(s[None]+rip-dd/(H*.55)*.5,0,1)[...,None]; i=i*(1-m)+(h(l)*f+h(d)*(1-f))*m
finish(i,"dunes",.022)
# ---- sound effects
S=44100
def T(d): return np.arange(int(d*S))/S
def bp(x,lo,hi): F=np.fft.rfft(x); f=np.fft.rfftfreq(len(x),1/S); F[(f<lo)|(f>hi)]=0; return np.fft.irfft(F,len(x))
def sweep(a,b,d,c=1): t=T(d); f=a*(b/a)**((t/d)**c); return np.sin(2*np.pi*np.cumsum(f)/S)
def whoosh(d,lo,hi,peak):
    t=T(d); n=rng.normal(size=len(t)); o=np.zeros_like(t); bands=10
    for k in range(bands):
        c=lo*(hi/lo)**(k/(bands-1)); pos=np.interp(t/d,[0,peak,1],[0,1,0]); o+=bp(n,c*.8,c*1.25)*np.exp(-((pos-k/(bands-1))/.16)**2)
    return o*np.interp(t/d,[0,peak,1],[0,1,0])**1.3
def out(n,x):
    k=int(.01*S); x=x/np.abs(x).max()*.85; x[-k:]*=np.linspace(1,0,k)
    subprocess.run(["ffmpeg","-y","-loglevel","error","-f","s16le","-ar",str(S),"-ac","1","-i","-","-c:a","aac","-b:a","96k",f"{R}/Sfx/{n}.m4a"],input=(x*32767).astype("<i2").tobytes(),check=True)
out("sfx-whoosh",whoosh(.7,250,6000,.55)); out("sfx-swipe",whoosh(.32,700,9000,.4)); out("sfx-deep-whoosh",whoosh(1.2,70,1800,.6))
t=T(1.8); out("sfx-impact",sweep(90,32,1.8,.4)*np.exp(-t/.45)+bp(rng.normal(size=len(t)),40,900)*np.exp(-t/.09)*2)
t=T(2.4); out("sfx-riser",(sweep(120,1500,2.4,1.6)*.35+bp(rng.normal(size=len(t)),900,9000)*.9)*(t/2.4)**2.4)
t=T(.13); out("sfx-pop",sweep(320,980,.13)*np.exp(-t/.035))
t=T(.05); out("sfx-click",bp(rng.normal(size=len(t)),1800,7000)*np.exp(-t/.006))
t=T(.4); sh=np.zeros(len(t)); 
for o_,a in ((0,1),(.055,.8),(.19,.6)): k=int(o_*S); q=T(.05); sh[k:k+len(q)]+=bp(rng.normal(size=len(q)),1500,8000)*np.exp(-q/.009)*a
out("sfx-shutter",sh)
t=T(1.3); out("sfx-ding",sum(np.sin(2*np.pi*f*t)*np.exp(-t/d)*a for f,d,a in ((1318,.5,1),(2637,.3,.45),(3951,.16,.25),(5310,.08,.15))))
t=T(.9); out("sfx-glitch",np.sign(np.sin(2*np.pi*np.repeat(rng.uniform(80,2400,45),len(t)//45+1)[:len(t)]*t))*np.repeat((rng.random(45)>.35),len(t)//45+1)[:len(t)]*.5+bp(rng.normal(size=len(t)),2000,9000)*np.repeat((rng.random(45)>.7),len(t)//45+1)[:len(t)])
t=T(1.4); out("sfx-heartbeat",sum(np.interp(t-o_,[0,.02,.2],[0,1,0],0,0)*np.sin(2*np.pi*52*(t-o_)) for o_ in (0,.27,.8,1.07)))
t=T(1.6); out("sfx-shimmer",sum(np.sin(2*np.pi*f*t)*np.interp(t-o_,[0,.01,.6],[0,1,0],0,0) for f,o_ in zip(rng.permutation(np.geomspace(1800,6500,16)),np.linspace(0,.9,16))))
