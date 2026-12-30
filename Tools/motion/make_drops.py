"""Five songs made for motion templates: two bars that hold back, then a drop. All of it is synthesised here, so it belongs to Swift Labs."""
import os,sys
src=open(os.path.join(os.path.dirname(__file__),"..","make_library.py")).read().split("\ndef song(")[0]; exec(src)
OUT=sys.argv[1] if len(sys.argv)>1 else os.path.join(os.path.dirname(__file__),"..","..","SwiftCut","Resources","Music")
def clean(x,g=1.): return np.tanh(x*g)
def k808(m,d,drive=2.4): t=T(d); f=hz(m)*(1+1.6*np.exp(-t*38)); return clean(np.sin(2*np.pi*np.cumsum(f)/SR)*np.exp(-t/(d*.8)),drive)*rel(t,d,.02)
def hard(): t=T(.36); return clean(np.sin(2*np.pi*(47*t+(1-np.exp(-t*40))*5.4))*np.exp(-t/.14),4.2)*.95+.3*filt(rng.normal(size=len(t)),[1500,9000],"band")*np.exp(-t/.004)
def cow(m,d): t=T(max(.2,d)); f=hz(m); q=np.sign(np.sin(2*np.pi*f*t))+np.sign(np.sin(2*np.pi*f*1.482*t)); return filt(q,[f*.9,f*5],"band")*np.exp(-t/.13)*.8
def stab(ms,d,cut=5200):
    t=T(d); x=sum(sum(saw(hz(m)*k,t,10) for k in (.991,.997,1.003,1.010)) for m in ms)/len(ms)/2.2; return filt(x,cut)*np.minimum(t/.004,1)*rel(t,d,.05)
def chop(m,d):                                                          # a sung-sounding "ah", made of a buzz through two formants
    t=T(d); f=hz(m)*(1+.012*np.exp(-t*20)+.006*np.sin(2*np.pi*5.5*t)); b=sum(np.sin(2*np.pi*np.cumsum(f)*k/SR)/k for k in range(1,22)); return (filt(b,[620,900],"band")*1.5+filt(b,[1050,1350],"band")+filt(b,[2500,3100],"band")*.35)*np.minimum(t/.018,1)*rel(t,d,.06)
def piano(m,d): t=T(d*2.6+.3); f=hz(m); return sum(np.sin(2*np.pi*f*k*t*(1+.0003*k*k))*np.exp(-t*(1.1+k*.9))/k**1.15 for k in range(1,10))*np.minimum(t/.003,1)*.7
def crash(): t=T(2.2); return filt(rng.normal(size=len(t)),4200,"high")*np.exp(-t/.6)*.8
def boom(): t=T(1.6); return np.sin(2*np.pi*(34*t+(1-np.exp(-t*9))*6))*np.exp(-t/.5)
def rise(d): t=T(d); n=rng.normal(size=len(t)); u=t/d; return (filt(n,[500,3000],"band")*(1-u)+filt(n,[2500,12000],"band")*u)*u**2.2+.25*np.sin(2*np.pi*(180*t+700*t*t/d/2*1.6))*u**3
def snroll(b): return [(snare(),q,.12+.2*i/15,0) for i,q in enumerate(np.concatenate([np.arange(4,6,.5),np.arange(6,7,.25),np.arange(7,7.75,.125)]))]
def make(id,bpm,chords,intro,drop,bars=11,width=.35):
    b=60/bpm; N=int((bars*4*b+2)*SR); L=np.zeros(N); Rr=np.zeros(N); dry=np.zeros((2,N)); duck=np.ones(N); low=np.zeros(N)
    def put(x,q,g=1,pan=0,wet=True):
        i=int(q*b*SR); x=x[:max(0,N-i)]; a,c=np.sqrt((1-pan)/2)*1.41,np.sqrt((1+pan)/2)*1.41
        if wet: L[i:i+len(x)]+=x*g*a; Rr[i:i+len(x)]+=x*g*c
        else: dry[0,i:i+len(x)]+=x*g*a; dry[1,i:i+len(x)]+=x*g*c
    def thump(q,g=1,x=None):
        put(hard() if x is None else x,q,.8*g,0,False); i=int(q*b*SR); n=int(min(.26,b*.5)*SR); m=min(n,N-i); duck[i:i+m]=np.minimum(duck[i:i+m],(np.linspace(0,1,n)**1.4)[:m])
    def sub(m,q,d,g=.6): i=int(q*b*SR); x=k808(m,d*b)[:N-i]; low[i:i+len(x)]+=x*g
    intro(put,b,chords); put(rise(3*b),4.6,.24); put(filt(boom(),200),0,.4,0,False)
    put(crash(),8,.3); put(boom(),8,.8,0,False)
    drop(put,thump,sub,b,chords,bars); put(crash(),8+16,.22); put(crash(),(bars-1)*4,.25); put(boom(),(bars-1)*4,.7,0,False)
    i=int(7.75*b*SR); j=int(8*b*SR); 
    for x in (L,Rr): x[i:j]*=np.linspace(.4,0,j-i)                      # the breath before it falls
    o=[]
    for x,ds,dr in ((L,(.031,.047,.083,.127),dry[0]),(Rr,(.035,.053,.079,.131),dry[1])):
        w=np.zeros(N)
        for q,d in enumerate(ds): k=int(d*SR); w[k:]+=x[:-k]*(.22,.17,.12,.09)[q]
        o.append((x+filt(w,5200))*duck+dr+low*(.35+.65*duck))
    o=filt(np.stack(o),30,"high"); o=np.tanh(o/np.percentile(np.abs(o),99.6)*1.25)*.86; f=int(1.4*SR); o[:,-f:]*=np.linspace(1,0,f)**1.4
    subprocess.run(["ffmpeg","-y","-loglevel","error","-f","s16le","-ar",str(SR),"-ac","2","-i","-","-c:a","aac","-b:a","144k",f"{OUT}/{id}.m4a"],input=(o.T*32767).astype("<i2").tobytes(),check=True)
def after(bars): return range(2,bars-1)
# 1  phonk: cowbell and a dirty low end
def i1(put,b,ch):
    for k,(q,m) in enumerate([(0,69),(.75,72),(1.5,69),(2.5,76),(3,74),(4,69),(4.75,72),(5.5,69),(6.5,67),(7,64)]): put(filt(cow(m,.3),1800+k*250),q,.3,(-1)**k*.2)
    for x in snroll(b): put(*x)
def d1(put,th,sub,b,ch,bars):
    line=[(0,69),(.5,69),(.75,72),(1.5,69),(2,76),(2.5,74),(3,72),(3.5,67)]
    for r in after(bars):
        o=r*4
        for q in (0,1.5,2,3.25) if r%2 else (0,1,2,3): th(o+q,1)
        for q in (1,3): put(clap(),o+q,.55); put(snare(),o+q,.3)
        for q in range(16): put(hat(.016 if q%4!=2 else .05),o+q/4,.2 if q%2==0 else .12,.25)
        for k,(q,m) in enumerate(line): put(cow(m+(3 if r%4==3 and k>4 else 0),.25),o+q,.36,(-1)**k*.18)
        root=[33,33,29,31][r%4]
        for q,d in ((0,1.4),(1.5,.45),(2,1.2),(3.25,.7)): sub(root,o+q,d,.75)
# 2  a love song that opens up
def i2(put,b,ch):
    for r in range(2):
        for k,q in enumerate(np.arange(0,4,.5)): c=ch[r]; put(piano([c[0]-12,c[0],c[1],c[2],c[1]+12,c[2],c[1],c[2]][k],.8),r*4+q,.3,(-1)**k*.2)
        for m in ch[r]: put(pad(m,4*b),r*4,.09)
    for q,m,d in ((0,76,1.4),(1.5,79,.5),(2,84,2),(4,83,1.4),(5.5,79,.5),(6,76,1.6)): put(chop(m-12,d*b),q,.16)
def d2(put,th,sub,b,ch,bars):
    tune=[[(0,76,.5),(.5,79,.5),(1,84,1),(2.5,83,.5),(3,79,1)],[(0,79,1),(1,83,.5),(1.5,86,1.5),(3,83,1)],[(0,81,.5),(.5,84,.5),(1,88,1),(2.5,86,.5),(3,84,1)],[(0,84,1),(1,81,.5),(1.5,77,1.5),(3,79,1)]]
    for r in after(bars):
        o=r*4; c=ch[r%4]
        put(stab([m+12 for m in c]+[c[0]],3.9*b,3000),o,.3)
        for k,q in enumerate(np.arange(0,4,.25)): put(piano(c[k%3]+12+12*(k%6>2),.4),o+q,.13,(-1)**k*.4)
        for q in (0,2.5) if r%2==0 else (0,1.75,2.5): th(o+q,.85)
        put(snare(),o+1,.0); put(clap(),o+2,.5) if False else None
        for q in (1,3): put(clap(),o+q,.42)
        for q in range(8): put(hat(.02),o+q/2,.15,.3)
        if r%2: [put(hat(.012),o+3+q/6,.12,-.3) for q in range(6)]
        for q,m,d in tune[r%4]: put(chop(m-12,d*b*.95),o+q,.26,-.1); put(bell(m,d*b),o+q,.06,.3)
        sub(c[0]-24 if c[0]>=48 else c[0]-12,o,2.4,.6); sub(c[0]-24 if c[0]>=48 else c[0]-12,o+2.5,1.4,.55)
# 3  baila that hits like a club
def i3(put,b,ch):
    for r in range(2):
        for s in range(12): put([tabla(82,.16),tabla(260,.07),tabla(190)][s%3],r*4+s/3,(.45,.16,.24)[s%3],(0,-.3,.3)[s%3])
    for q,m,d in ((0,79,.6),(2/3,83,.3),(1,86,1),(2,83,.6),(8/3,79,.3),(3,74,1),(4,76,.6),(14/3,79,.3),(5,84,1),(6,83,.6),(20/3,81,.3),(7,78,.6)): put(pluck(m,d*b*1.5),q,.3)
def d3(put,th,sub,b,ch,bars):
    tune=[[(0,79),(2/3,83),(1,86),(5/3,86),(2,83),(8/3,79),(3,83),(11/3,86)],[(0,76),(2/3,79),(1,84),(5/3,84),(2,79),(8/3,76),(3,79),(11/3,84)],[(0,78),(2/3,81),(1,86),(5/3,86),(2,84),(8/3,81),(3,78),(11/3,81)],[(0,83),(2/3,79),(1,74),(5/3,79),(2,83),(8/3,86),(3,91)]]
    for r in after(bars):
        o=r*4; c=ch[r%4]
        for q in range(4): th(o+q,.95)
        for s in range(12): put([tabla(90,.12),tabla(270,.07),tabla(200)][s%3],o+s/3,(.3,.2,.34)[s%3],(0,-.35,.35)[s%3]); put(hat(.02),o+s/3,.12,.1)
        for q in (1,3): put(clap(),o+q,.5)
        for q in (2/3,5/3,8/3,11/3): put(stab([m+12 for m in c],b*.26),o+q,.42)
        for q,m in tune[r%4]: put(lead(m,b*.3),o+q,.32,-.08); put(pluck(m+12,b*.4),o+q,.14,.3)
        for q in (0,2/3,1,5/3,2,8/3,3,11/3): sub(c[0]-24,o+q,.3,.5)
# 4  wide chords that breathe with the kick
def i4(put,b,ch):
    for r in range(2):
        for m in ch[r]: put(filt(pad(m+12,4*b),700+r*900),r*4,.2)
        for k,q in enumerate(np.arange(0,4,.5)): put(bell(ch[r][k%3]+24,b*.6),r*4+q,.14,(-1)**k*.4)
    for x in snroll(b): put(*x)
def d4(put,th,sub,b,ch,bars):
    for r in after(bars):
        o=r*4; c=ch[r%4]; big=[c[0]-12,c[0],c[1],c[2],c[0]+12,c[1]+12]
        for q,d in ((0,.7),(.75,.7),(1.5,.45),(2,.45),(2.5,.45),(3,.9)) if r%2==0 else ((0,1.4),(1.5,.45),(2,.95),(3,.2),(3.25,.2),(3.5,.45)): put(stab(big,d*b,6500),o+q,.62)
        for q in (0,2.5) if r%2==0 else (0,.75,2.5): th(o+q,1)
        put(snare(),o+2 if False else o+1,.5); put(clap(),o+1,.4); put(snare(),o+3,.5); put(clap(),o+3,.4)
        for q in range(16): put(hat(.014),o+q/4,.13 if q%2 else .19,.3)
        for q,m in ((0,84),(.5,88),(1.5,91),(2,88),(3,86)) if r%2==0 else ((0,84),(1,83),(1.5,79),(2.5,84),(3.5,86)): put(chop(m-12+[0,-3,-7,-5][r%4]%12-(12 if [0,-3,-7,-5][r%4]%12>6 else 0),b*.45),o+q,.28)
        sub(c[0]-24,o,1.4,.6); sub(c[0]-24,o+1.5,.9,.6); sub(c[0]-24,o+2.5,1.3,.6)
# 5  temple drums and brass
def i5(put,b,ch):
    for q in (0,2,4,5,6,6.5,7): put(tabla(46,.5),q,.7)
    for q,m,d in ((0,74,1.8),(2,77,1),(3,81,1),(4,79,1.5),(5.5,77,.5),(6,76,1.6)): put(flute(m,d*b),q,.3)
    for m in ch[0]: put(strings(m-12,8*b),0,.12)
def d5(put,th,sub,b,ch,bars):
    for r in after(bars):
        o=r*4; c=ch[r%4]
        for q in (0,1.5,2.5): th(o+q,.9)
        for q,f,g in ((0,64,.8),(.5,150,.4),(.75,230,.3),(1,150,.5),(1.5,64,.7),(1.75,230,.3),(2,150,.5),(2.5,64,.8),(2.75,230,.35),(3,150,.5),(3.25,230,.35),(3.5,150,.5),(3.75,230,.4)): put(tabla(f,.17),o+q,g,.3 if f>200 else -.2 if f>100 else 0)
        for q in (1,3): put(clap(),o+q,.35); put(snare(),o+q,.25)
        for q,d in ((0,1.3),(1.5,.8),(2.5,1.3)): put(stab([c[0]-12,c[0],c[1],c[2]],d*b,2400),o+q,.6)
        for q,m,d in [[(0,81,.5),(.5,82,.25),(.75,81,.25),(1,77,1),(2,74,.5),(2.5,77,.5),(3,81,1)],[(0,79,.5),(.5,81,.25),(.75,79,.25),(1,76,1),(2,72,.5),(2.5,76,.5),(3,79,1)],[(0,82,1),(1,81,.5),(1.5,77,.5),(2,74,1),(3,77,1)],[(0,76,.5),(.5,77,.5),(1,79,.5),(1.5,81,.5),(2,85,1),(3,81,1)]][r%4]: put(flute(m,d*b),o+q,.34,-.1); put(lead(m,d*b*.9),o+q,.12,.2)
        sub(c[0]-24,o,1.4,.6); sub(c[0]-24,o+1.5,.9,.5); sub(c[0]-24,o+2.5,1.3,.6)
def ch(*n): return [C[x] for x in n]
if __name__=="__main__":
    make("drop-phonk",130,ch("Am","Am","F","G"),i1,d1); make("drop-love",92,ch("C","G","Am","F"),i2,d2); make("drop-baila",126,ch("G","C","D","G"),i3,d3); make("drop-sky",140,ch("F","G","Am","C"),i4,d4); make("drop-raja",104,ch("Dm","C","Bb","A"),i5,d5)
    # three slow ones for the moods
    KNOCK=[[(1,"s",.5),(1.7,"p",.3),(2.7,"k",.9),(4,"k",.7),(4.48,"p",.3),(4.72,"s",.55),(5.25,"p",.35),(5.78,"s",.6),(6.3,"p",.4),(6.85,"k",.95),(6.85,"s",.5)],
           [(q,"t",.8+.03*i) for i,q in enumerate((1,2,3,4,5,5.5,6,6.5,6.75,7,7.25))],
           [(q,"k" if i%3==0 else "s" if i%3==1 else "p",.7) for i,q in enumerate((1,1.75,2.5,3.25,4,4.5,5,5.5,6,6.33,6.66,7))]]
    def knock(put,way):                                                               # what the opening of the film answers to
        for q,k,g in KNOCK[way]:
            if k=="k": put(hard(),q,.62*g,0,False); put(filt(boom(),140),q,.25*g,0,False)
            elif k=="s": put(snare(),q,.5*g); put(clap(),q,.35*g)
            elif k=="t": put(filt(hard(),180),q,.8*g,0,False); put(filt(hard(),150),q+.27,.5*g,0,False)
            else: put(filt(rng.normal(size=int(.09*SR)),[1500,7000],"band")*np.exp(-T(.09)/.02)[:int(.09*SR)],q,.7*g,.3)
    def sad(tune,oct=0,way=0):
        def i(put,b,ch):
            for r in range(2):
                for k,q in enumerate(np.arange(0,4,.5)): c=ch[r]; put(piano([c[0]-12,c[1],c[2],c[1]+12,c[2],c[1],c[2],c[0]][k],1.),r*4+q,.26,(-1)**k*.25)
                for m in ch[r]: put(pad(m,4*b),r*4,.08)
            for q,m,d in tune[0]: put(chop(m-12+oct,d*b),q,.13)
            knock(put,way)
        def d(put,th,sub,b,ch,bars):
            for r in after(bars):
                o=r*4; c=ch[r%4]
                for m in c: put(strings(m,4.1*b),o,.1); put(pad(m+12,4*b),o,.06)
                for k,q in enumerate(np.arange(0,4,.5)): put(piano([c[0]-12,c[1],c[2],c[1]+12,c[0]+12,c[1]+12,c[2],c[1]][k],1.),o+q,.2,(-1)**k*.3)
                th(o,1); th(o+2.75,.6)
                put(snare(),o+2,.28); put(clap(),o+2,.4)
                for q in range(8): put(hat(.02),o+q/2,.1,.3)
                for q,m,l in tune[r%4]: put(chop(m-12+oct,l*b*.96),o+q,.27,-.05); put(flute(m+oct,l*b),o+q,.07,.35)
                s=c[0]-24 if c[0]>=52 else c[0]-12; sub(s,o,2.6,.62); sub(s,o+2.75,1.1,.5)
        return i,d
    A=[[(0,76,1.4),(1.5,74,.5),(2,72,1),(3,71,.9)],[(0,69,2.4),(2.5,72,.5),(3,74,.9)],[(0,76,1.4),(1.5,79,.5),(2,76,1.8)],[(0,74,1),(1,71,1),(2,67,1.8)]]
    B=[[(0,74,.9),(1,77,.9),(2,76,.5),(2.5,74,1.4)],[(0,72,1.9),(2,69,1.8)],[(0,70,.9),(1,74,.9),(2,77,1.8)],[(0,76,1.4),(1.5,73,.5),(2,69,1.8)]]
    D=[[(0,79,2.4),(2.5,76,.5),(3,74,.9)],[(0,76,1.9),(2,72,1.8)],[(0,74,1.4),(1.5,76,.5),(2,79,1.8)],[(0,78,1.9),(2,74,1.8)]]
    make("drop-rain",88,ch("Am","F","C","G"),*sad(A,way=2)); make("drop-night",96,ch("Dm","Bb","Gm","A"),*sad(B)); make("drop-hope",80,ch("Em","C","G","D"),*sad(D,way=1))
