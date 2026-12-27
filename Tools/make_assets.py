"""Builds the bundled fonts, the original music loops and the app icon. Usage: make_assets.py <google-fonts/ofl folder>"""
import sys, os, shutil, subprocess, numpy as np
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer
root=os.path.join(os.path.dirname(os.path.abspath(__file__)),"..","SwiftCut")
src=sys.argv[1]; F=root+"/Resources/Fonts/"
def rename(f,ps):
    n=f["name"]
    for i in (1,3,4,6,16,17,21,22,25): n.removeNames(nameID=i)
    n.removeNames(nameID=2)
    for i,v in ((1,ps),(2,"Regular"),(3,ps+";SwiftCut"),(4,ps),(6,ps)):
        n.setName(v,i,3,1,0x409)
for path,axes,ps in [("notosanssinhala/NotoSansSinhala[wdth,wght].ttf",dict(wdth=100,wght=700),"SCSans"),
  ("notoserifsinhala/NotoSerifSinhala[wdth,wght].ttf",dict(wdth=100,wght=700),"SCSerif"),
  ("yaldevi/Yaldevi[wght].ttf",dict(wght=700),"SCRound"),("gemunulibre/GemunuLibre[wght].ttf",dict(wght=800),"SCHeavy"),
  ("sticknobills/StickNoBills[wght].ttf",dict(wght=800),"SCPoster"),("abhayalibre/AbhayaLibre-ExtraBold.ttf",None,"SCClassic")]:
    f=TTFont(f"{src}/{path}")
    if axes: f=instancer.instantiateVariableFont(f,axes)
    rename(f,ps); f.save(F+ps+".ttf")
    shutil.copy(f"{src}/{path.split('/')[0]}/OFL.txt",F+ps+"-OFL.txt")
# ---- music: written here from scratch, so nobody else's rights are involved
SR=44100; rng=np.random.default_rng(7)
def env(n,a,d): t=np.arange(n)/SR; return np.minimum(t/a,1)*np.exp(-t/d)
def note(m): return 440*2**((m-69)/12)
def kick(): n=int(.35*SR); t=np.arange(n)/SR; return np.sin(2*np.pi*(48*t+ (1-np.exp(-t*30))*5))*np.exp(-t/.11)
def snare(): n=int(.22*SR); t=np.arange(n)/SR; return (rng.normal(size=n)*.5+np.sin(2*np.pi*190*t)*.6)*np.exp(-t/.06)
def hat(d=.03): n=int(.09*SR); x=rng.normal(size=n); x=np.diff(x,prepend=0); return x*np.exp(-np.arange(n)/SR/d)*.35
def drum(f0): n=int(.3*SR); t=np.arange(n)/SR; return (np.sin(2*np.pi*(f0*t+(1-np.exp(-t*50))*1.2))+.3*rng.normal(size=n)*np.exp(-t/.006))*np.exp(-t/.09)
def pluck(m,d=.5): n=int(d*2*SR); t=np.arange(n)/SR; f=note(m); return sum(np.sin(2*np.pi*f*k*t)*np.exp(-t*(3+k*2.2)/d)/k for k in range(1,7))*np.minimum(t/.003,1)
def pad(m,d): n=int(d*SR); t=np.arange(n)/SR; f=note(m); w=sum(np.sin(2*np.pi*f*x*k*t)/k**1.6 for x in (.997,1,1.004) for k in (1,2,3)); return w*np.minimum(t/.4,1)*np.minimum((d-t)/.5,1).clip(0)/3
def bass(m,d): n=int(d*SR); t=np.arange(n)/SR; f=note(m); return np.tanh(2*np.sin(2*np.pi*f*t)+.5*np.sin(4*np.pi*f*t))*np.minimum(t/.005,1)*np.minimum((d-t)/.03,1).clip(0)
def song(name,bpm,chords,kind,bars=16):
    b=60/bpm; N=int((bars*4*b+1)*SR); o=np.zeros(N)
    def put(x,t,g):
        i=int(t*SR); x=x[:max(0,N-i)]; o[i:i+len(x)]+=x*g
    for bar in range(bars):
        c=chords[bar%len(chords)]; t0=bar*4*b; full=bar>=2 and bar<bars-1
        if kind!="baila": 
            for m in c: put(pad(m,4*b),t0,.10)
        if kind=="beat":
            for s in range(8): put(pluck(c[[0,1,2,1,0,2,1,2][s]]+12),t0+s*b/2,.13)
            if full:
                for q in (0,1,2,3): put(kick(),t0+q*b,.8)
                for q in (1,3): put(snare(),t0+q*b,.35)
                for s in range(8): put(hat(),t0+s*b/2+b/4,.3)
                for s in range(8): put(bass(c[0]-24,b*.42),t0+s*b/2,.2)
        if kind=="lofi":
            for s in (0,1.5,2.5,3): put(pluck(c[int(s*2)%3]+12,.8),t0+s*b,.17)
            if full:
                for q in (0,1.5,2): put(kick(),t0+q*b,.6)
                for q in (1,3): put(snare(),t0+q*b,.22)
                for s in range(8): put(hat(.015),t0+s*b/2+(s%2)*b*.07,.18)
                put(bass(c[0]-24,b*1.4),t0,.16); put(bass(c[0]-24,b*.9),t0+2*b,.16)
        if kind=="baila":  # 6/8 feel
            e=b*4/12
            for s in (0,3,6,9): put(drum(95),t0+s*e,.6)
            for s in (2,4,5,8,10,11): put(drum(210),t0+s*e,.3)
            for s in range(12): put(hat(.012),t0+s*e,.13)
            for s in (0,2,3,6,8,9,10): put(pluck(c[s%3]+12,.35),t0+s*e,.17)
            for s in (0,6): put(bass(c[0]-24,e*2.6),t0+s*e,.2)
        if kind=="calm":
            for s in range(4): put(pluck(c[s%3]+12,1.2),t0+s*b,.15)
    # a little room
    for d,g in ((.031,.25),(.047,.2),(.083,.14)): k=int(d*SR); o[k:]+=o[:-k]*g*.6
    o=np.tanh(o/np.abs(o).max()*1.4)*.85; f=int(.8*SR); o[-f:]*=np.linspace(1,0,f)
    raw=(o*32767).astype("<i2").tobytes()
    subprocess.run(["ffmpeg","-y","-loglevel","error","-f","s16le","-ar",str(SR),"-ac","1","-i","-","-c:a","aac","-b:a","112k",f"{root}/Resources/Music/{name}.m4a"],input=raw,check=True)
song("beat",120,[[57,60,64],[53,57,60],[60,64,67],[55,59,62]],"beat")
song("lofi",84,[[57,60,64],[62,65,69],[55,59,62],[60,64,67]],"lofi",12)
song("baila",126,[[60,64,67],[65,69,72],[67,71,74],[60,64,67]],"baila")
song("calm",72,[[60,64,67],[57,60,64],[65,69,72],[67,71,74]],"calm",10)
# ---- icon: a filmstrip frame split by a turmeric playhead
import cairocffi as c
S=1024; s=c.ImageSurface(c.FORMAT_RGB24,S,S); x=c.Context(s)
def col(h): return [int(h[i:i+2],16)/255 for i in (0,2,4)]
def rr(a,b,w,h,r):
    x.new_sub_path()
    for cx,cy,s0 in ((a+w-r,b+r,-90),(a+w-r,b+h-r,0),(a+r,b+h-r,90),(a+r,b+r,180)): x.arc(cx,cy,r,np.radians(s0),np.radians(s0+90))
    x.close_path()
x.set_source_rgb(*col("23262E")); x.paint()
for y,h,parts in ((300,210,[("3E7CB1",130,470),("6FA8D6",494,894)]),(540,120,[("E0527A",250,700)]),(690,120,[("4FA36B",130,610),("3B7D52",634,820)])):
    for k,a,b in parts: x.set_source_rgb(*col(k)); rr(a,y,b-a,h,34); x.fill()
x.set_source_rgb(*col("FFC53D")); rr(468,150,28,724,14); x.fill()
x.move_to(382,150); x.line_to(582,150); x.line_to(582,215); x.line_to(482,300); x.line_to(382,215); x.close_path(); x.set_line_join(c.LINE_JOIN_ROUND); x.set_line_width(30); x.stroke_preserve(); x.fill()
s.write_to_png(root+"/Assets.xcassets/AppIcon.appiconset/icon.png")
