"""The motion templates, written in beats. Run it to write SwiftCut/Resources/motion.json for the app; `--film id` draws one with the reference renderer."""
import json,sys,os,uuid
BPM={"drop-phonk":130,"drop-love":92,"drop-baila":126,"drop-sky":140,"drop-raja":104,"drop-rain":88,"drop-night":96,"drop-hope":80}
def S(beats,stage="full",enter="none",leave="none",hold="push",hit="",power=1.,**k):
    h=[]
    for w in hit.split():
        at,kinds=w.split(":")
        for x in kinds.split("+"):
            x,_,l=x.partition("~"); n,_,p=x.partition("*"); e=dict(t=float(at),kind=n,power=float(p or 1)); h.append(e)             # name*power~length
            if l: e["length"]=float(l)
    return dict(beats=beats,stage=stage,enter=enter,leave=leave,hold=hold,hits=h,power=power,**k)
DROP="0:flash+shake+rgb+glow"
T=[]
def tpl(id,si,en,song,look,tint,group,shots,one=False,mood=False): T.append(dict(mood=mood,id=id,si=si,en=en,song=song,look=look,tint=tint,group=group,shots=shots,one=one))

tpl("velocity","වේගය","Velocity","drop-phonk","moody","1F2A44","Hype",[
 S(4,"full","none","zoom","ease","0:mono 1:pulse*.5 2:pulse*.6 3:pulse*.8"),S(3,"full","zoom","pull","tilt","1:pulse*.7 2:rgb+pulse"),S(1,"full","pull","none","push","0.5:blink"),
 S(2,"full","zoom","left","push",DROP+" 1:swingl+rgb"),S(1,"full","left","up","push","0:pulse"),S(1,"full","up","spin","push","0:rgb+pulse"),S(2,"full","spin","zoom","orbit","0:flash*.6 1:kickl+rgb"),S(2,"full","zoom","diag","push","1:swingr+flash*.5"),
 S(.5,"full","diag"),S(.5,"full","none","none","push","0:flash*.4+pulse"),S(.5,"full","none","none","push","0:rgb+pulse"),S(.5,"full","none","right","push","0:pulse"),S(2,"full","right","twist","push","0:shake 1:kickr+rgb"),
 S(2,"full","twist","down","tilt",DROP),S(1,"full","down","left","push","0:pulse"),S(1,"full","left","zoom","push","0:pulse+rgb"),S(2,"full","zoom","unspin","orbit","0:flash*.6 1:swingl"),S(2,"full","unspin","pull","push","1:kickl+flash*.5"),
 S(4,"full","pull","none","ease","0:flash+shake+glow 1:pulse 2:pulse*.8 3:pulse*.6")])
tpl("cube","3D පෙට්ටිය","3D box","drop-sky","vivid","3D5AFE","3D",[
 S(4,"card","pop","zoom","push","1:pulse*.4 2:pulse*.5 3:pulse*.7"),S(4,"card","zoom","zoom","push","1:pulse*.5 2:pulse*.7 3:shake*.5"),
 S(2,"full","zoom","none","push",DROP),S(2,"cube","left","none","push","1:pulse+rgb"),S(2,"cube","right","none","push","1:pulse"),S(2,"cube","left","zoom","push","1:swingl"),
 S(2,"full","zoom","left","orbit","0:flash*.7 1:kickl"),S(1,"full","left","up","push","0:pulse"),S(1,"full","up","none","push","0:pulse+rgb"),S(2,"cube","right","none","push","1:pulse"),S(2,"cube","left","spin","push","1:kickr"),
 S(4,"ring","spin","zoom","push","0:flash*.5 1:turn 2:turn 3:turn"),S(4,"full","zoom","none","ease","0:flash+shake+glow 2:pulse")])
tpl("wall","ෆොටෝ බිත්තිය","Photo wall","drop-sky","vivid","0E7C7B","3D",[
 S(4,"full","none","left","ease","2:pulse*.5"),S(4,"full","left","zoom","push","1:pulse*.4 2:pulse*.6 3:pulse*.8"),
 S(8,"wall","none","none","push","0:flash+shake 2:pulse*.5 4:pulse*.5"),S(2,"full","none","twist","push","0:flash*.8+shake+rgb 1:swingl"),S(1,"full","twist","left","push","0:pulse"),S(1,"full","left","right","push","0:pulse+rgb"),S(2,"full","right","up","orbit","1:kickl"),S(2,"slats","none","zoom","push","1:pulse"),
 S(4,"trio","none","zoom","push","0:drop 1:drop 2:drop"),S(4,"full","zoom","none","ease","0:flash+shake+glow 2:pulse")])
tpl("tunnel","ෆොටෝ උමඟ","Photo tunnel","drop-phonk","teal","11324D","3D",[
 S(8,"tunnel","none","zoom","push",""),S(2,"full","zoom","spin","push",DROP+" 1:swingr+rgb"),S(2,"full","spin","left","push","1:kickl+flash*.4"),S(1,"full","left","up","push","0:pulse"),S(1,"full","up","diag","push","0:pulse+rgb"),S(2,"full","diag","zoom","tilt","0:shake*.7 1:pulse"),
 S(8,"tunnel","none","zoom","push","0:flash*.6",count=13),S(2,"full","zoom","twist","push",DROP+" 1:swingl"),S(2,"full","twist","pull","push","0:flash*.5 1:kickr+rgb"),S(4,"full","pull","none","ease","0:flash+shake+glow 2:pulse")])
tpl("heart","ආදර 3D","Love in 3D","drop-love","warm","B5476B","Love",[
 S(4,"card","pop","up","push","2:pulse*.5"),S(2,"depth","up","left","none","1:pulse*.5"),S(2,"depth","left","zoom","none","1:pulse*.6"),
 S(2,"depth","zoom","spin","none","0:flash*.8+glow+shake*.5 1:swingl*.6"),S(2,"full","spin","left","orbit","0:glow*.5 1:kickl*.7"),S(4,"ring","left","zoom","push","0:turn 1.5:turn 2.5:turn"),S(2,"full","zoom","flip","orbit","0:flash*.5+glow*.6"),S(2,"full","flip","left","orbit","0:glow*.6"),
 S(4,"card","left","zoom","push","0:glow*.5 2:pulse*.5"),S(4,"pile","zoom","zoom","push","0:drop 1:drop 2:drop 2.75:drop"),S(4,"depth","zoom","none","none","0:flash*.7+glow")])
tpl("pile","මතක ගොඩ","Pile of memories","drop-love","warm","8A6F4E","Love",[
 S(8,"pile","none","zoom","push","0:drop 1.5:drop 3:drop 4:drop 5:drop 6:drop"),S(4,"full","zoom","left","ease","0:flash*.8+glow 2:pulse*.5"),S(2,"card","left","up","push","0:glow*.4"),S(2,"card","up","zoom","push","0:glow*.4"),
 S(8,"wall","none","none","push","0:flash*.5"),S(4,"pile","none","zoom","push","0:drop 1:drop 2:drop 2.5:drop"),S(4,"depth","zoom","none","none","0:flash*.7+glow")])
tpl("baila","බයිලා ෆ්ලෑෂ්","Baila flash","drop-baila","vivid","E0527A","Festive",[
 S(2,"full","pop","left","push","1:pulse*.6"),S(2,"full","left","right","push","1:pulse*.6"),S(2,"full","right","up","push","1:swingl*.6"),S(1,"full","up","none","push","0:pulse"),S(.5,"full","none","none","push","0:pulse"),S(.5,"full","none","zoom","push","0:pulse"),
 S(1,"full","zoom","left","push",DROP),S(1,"full","left","right","push","0:swingl"),S(1,"full","right","left","push","0:swingr"),S(1,"full","left","up","push","0:swingl+rgb"),S(4,"trio","none","zoom","push","0:drop 1:drop 2:drop"),
 S(1,"full","zoom","spin","push","0:flash*.7+pulse"),S(1,"full","spin","unspin","push","0:pulse"),S(2,"full","unspin","pop","push","0:swingr 1:swingl+rgb"),S(4,"ring","pop","zoom","push","0:flash*.6 1:turn 2:turn 3:turn"),
 S(1,"full","zoom","down","push",DROP),S(1,"full","down","up","push","0:pulse"),S(2,"slats","none","diag","push","1:swingl"),S(4,"full","diag","none","ease","0:flash+shake+glow 1:swingl*.7 2:swingr*.7 3:pulse")])
tpl("raja","රජ ගමන","Royal","drop-raja","teal","7A4B12","Epic",[
 S(4,"depth","none","none","none","0:blink 2:glow*.5"),S(4,"slats","none","zoom","rise","2:pulse*.5 3:pulse*.7"),
 S(2,"full","zoom","down","rise",DROP),S(2,"slats","none","up","push","1.5:shake*.6"),S(2,"full","up","tumble","orbit","0:shake*.6 1.5:kickl"),S(2,"full","tumble","zoom","tilt","0:flash*.6 1.5:kickr"),
 S(4,"tunnel","none","zoom","push","0:flash*.4",count=7),S(2,"full","zoom","left","rise","0:shake+flash*.7"),S(2,"slats","right","zoom","push","1.5:pulse"),S(4,"depth","zoom","none","none","0:flash+shake+glow 2.5:shake*.5"),])
tpl("spin","කැරකිල්ල","Spin cycle","drop-phonk","vivid","5B2A86","Hype",[
 S(2,"full","none","spin","push",""),S(2,"full","spin","unspin","push","1:pulse*.6"),S(2,"full","unspin","twist","push","1:pulse*.8"),S(1,"full","twist","none","push","0:pulse"),S(1,"full","none","twist","push","0:mono 0.5:blink"),
 S(1,"full","twist","spin","push",DROP),S(1,"full","spin","spin","push","0:pulse+rgb"),S(1,"full","spin","unspin","push","0:pulse"),S(1,"full","unspin","zoom","push","0:pulse+flash*.5"),S(2,"full","zoom","flip","orbit","1:swingl+rgb"),S(2,"full","flip","tumble","orbit","1:swingr"),S(4,"ring","tumble","spin","push","0:flash*.6 1:turn 2:turn 3:turn"),
 S(1,"full","spin","diag","push",DROP),S(1,"full","diag","twist","push","0:pulse"),S(2,"cube","left","none","push","1:kickl"),S(2,"cube","right","twist","push","1:kickr+rgb"),S(4,"full","twist","none","ease","0:flash+shake+glow 2:pulse")])
tpl("solo","එක ෆොටෝ එකක්","One photo","drop-sky","moody","2B2D42","Hype",[
 S(4,"card","pop","zoom","push","2:pulse*.5"),S(4,"depth","zoom","zoom","none","1:pulse*.4 2:pulse*.6 3:pulse*.8"),S(2,"full","zoom","spin","push",DROP+" 1:swingl"),S(1,"full","spin","left","push","0:mono+pulse"),S(1,"full","left","right","push","0:rgb+pulse"),
 S(2,"slats","none","twist","push","1:kickl"),S(2,"full","twist","zoom","orbit","0:flash*.6 1:kickr+rgb"),S(8,"wall","none","none","push","0:flash*.5+shake"),S(2,"full","none","flip","orbit","0:flash*.7+rgb"),S(2,"card","flip","zoom","push","0:pulse"),S(4,"depth","zoom","none","none","0:flash+shake+glow")],one=True)
tpl("wedding","මඟුල් දවස","Wedding film","drop-love","warm","A98467","Love",[
 S(4,"depth","none","none","none",""),S(4,"full","pull","flip","ease","2:glow*.4"),S(4,"full","flip","up","rise","0:flash*.7+glow 2:glow*.4"),S(4,"card","up","zoom","push","2:pulse*.4"),S(2,"full","zoom","left","orbit","0:glow*.6"),S(2,"full","left","flip","driftr","0:glow*.5"),
 S(4,"ring","flip","zoom","push","0:glow*.5 1.5:turn 2.5:turn"),S(4,"trio","none","zoom","push","0:drop 1:drop 2.5:drop"),S(4,"depth","zoom","none","none","0:flash*.7+glow")])
tpl("shop","කඩේ ඩ්‍රොප් එක","Shop drop","drop-sky","vivid","F25F29","Business",[
 S(4,"card","pop","left","push","2:pulse*.5"),S(4,"card","left","zoom","push","1:pulse*.4 2:pulse*.6 3:pulse*.8"),S(4,"ring","zoom","none","push","0:flash+shake 1:turn 2:turn 3:turn"),S(2,"cube","left","none","push","1:pulse"),S(2,"cube","right","zoom","push","1:pulse+rgb"),
 S(2,"card","zoom","right","push","0:flash*.6 1:kickl"),S(2,"card","right","spin","push","0:pulse 1:kickr"),S(4,"trio","none","zoom","push","0:drop 1:drop 2:drop"),S(4,"card","zoom","none","push","0:flash+shake+glow 2:pulse")])
tpl("trip","ට්‍රිප් එකේ මතක","Road trip","drop-sky","teal","2A9D8F","Travel",[
 S(4,"full","none","left","driftl","2:pulse*.4"),S(2,"full","left","left","driftl","1:pulse*.5"),S(1,"full","left","left","driftl","0:pulse*.6"),S(1,"full","left","zoom","push","0:pulse*.8"),S(2,"full","zoom","left","orbit",DROP),S(1,"full","left","left","push","0:pulse"),S(1,"full","left","up","push","0:pulse"),S(2,"full","up","diag","rise","1:swingl"),S(2,"full","diag","zoom","tilt","0:flash*.5 1:kickl"),
 S(8,"wall","none","none","push","0:flash*.6"),S(2,"slats","none","right","push","0:flash*.5 1:pulse"),S(2,"full","right","zoom","orbit","1:kickr"),S(4,"full","zoom","none","ease","0:flash+shake+glow 2:pulse")])
tpl("party","පාටි එක","Party","drop-baila","moody","9B5DE5","Festive",[
 S(4,"pile","none","zoom","push","0:drop 1:drop 2:drop 3:drop"),S(3,"full","zoom","twist","tilt","1:pulse*.6 2:pulse*.8"),S(1,"full","twist","none","push","0:blink"),S(2,"full","pop","left","push",DROP+" 1:swingl"),S(.5,"full","left"),S(.5,"full","none","none","push","0:pulse"),S(.5,"full","none","none","push","0:rgb+pulse"),S(.5,"full","none","spin","push","0:pulse"),
 S(2,"full","spin","zoom","orbit","0:flash*.6 1:swingr+rgb"),S(2,"cube","left","zoom","push","1:kickl"),S(4,"trio","none","zoom","push","0:drop 1:drop 2:drop"),S(4,"ring","zoom","zoom","push","0:flash*.7 1:turn 2:turn 3:turn"),S(2,"full","zoom","unspin","push",DROP+" 1:swingl"),S(2,"full","unspin","pull","tilt","0:pulse 1:swingr"),S(4,"full","pull","none","ease","0:flash+shake+glow 1:pulse 2:pulse 3:pulse*.6")])
tpl("cinema","සිනමා","Cinematic","drop-raja","teal","22333B","Epic",[
 S(8,"tunnel","none","zoom","push","",count=8),S(4,"depth","zoom","up","none","0:flash+shake+glow 2.5:pulse"),S(2,"full","up","left","rise","0:pulse 1.5:shake*.5"),S(2,"full","left","tumble","driftl","0:pulse 1.5:kickl"),S(4,"card","tumble","zoom","push","0:flash*.5 1.5:pulse 2.5:pulse"),
 S(8,"wall","none","none","push","0:flash*.6+shake*.6"),S(4,"depth","none","none","none","0:flash+shake+glow")])

# ---------- scores: every knock in the opening does something. Times are beats; measured from how such films are really cut
PAL=dict(red=[(1.2,.72,.28),(1.25,.45,.2),(1,.06,.13)],blue=[(.55,.85,1.2),(.35,.6,1.3),(.08,.25,1)],gold=[(1.2,.85,.4),(1.25,.7,.2),(1,.55,.06)],violet=[(1.05,.6,1.15),(.85,.35,1.25),(.6,.08,1)],teal=[(.6,1.05,1),(.3,.95,.9),(.03,.75,.62)],grey=[(1,1,1),(.95,.97,1),(.8,.85,.92)],rose=[(1.2,.75,.8),(1.25,.45,.6),(1,.1,.4)])
def tr(**k): return {c:[list(q)+[0]*(3-len(q)) for q in v] for c,v in k.items()}
def tints(l):
    o=dict(tr=[],tg=[],tb=[])
    for t,c,e in l:
        for ch,v in zip(('tr','tg','tb'),c): o[ch].append([t,v,e])
    return o
def opening(pal,way):
    a,b,z=PAL[pal]; W_=(1,1,1); pale=(1,.93,.96)
    if way==0:                                                                        # punch in, slide, punch out, then mirrors
        s=tr(s=[(0,1),(1,1),(1.5,1.4,1),(3.45,1.42),(4.15,1.0,4),(7.3,1.13),(7.75,1.27,4),(8,1.29)],x=[(0,0),(1.65,0),(2.25,.14,1),(3.5,.13),(4.1,0,4)],y=[(0,0),(1,0),(1.5,-.12,1),(3.5,-.12),(4.1,0,4)],r=[(0,0),(7.25,0),(7.8,3,4),(8,3.2)],
             j=[(0,0),(2.7,0),(2.72,1.2,3),(3.1,0,1),(4.7,0),(4.72,1.3,3),(4.95,0),(5.78,1.6,3),(6,0),(6.85,2,3),(7.2,0)])
        g=[(0,0),(.12,.12),(.55,.3),(.98,.45),(1.02,.6,3),(1.3,.45),(1.65,.55),(2,.75),(2.2,1.15),(2.6,.95),(2.7,1.6),(3.3,1.1),(4.4,1.05),(4.48,.5,3),(4.7,.95),(4.72,2.3,3),(4.95,1.3),(4.97,1,3),(5.3,.85),(5.76,.95),(5.78,3,3),(5.98,1.5),(6,1.1,3),(6.3,.8),(6.58,.8),(6.6,1.9,3),(6.84,1.7),(6.86,3.4,3),(7.15,2),(7.3,.9),(7.6,.5),(8,.35)]
        w=[(0,0),(.98,0),(1.0,.17,3),(1.12,.2),(1.2,0),(1.66,0),(1.74,.34),(1.86,0),(2.7,0),(2.72,.62,3),(3.25,.5),(3.42,0),(7.8,0),(8,.25)]
        m=[(0,0),(4.7,0),(4.72,1,3),(4.9,1),(4.98,0),(5.24,0),(5.32,1),(5.5,1),(5.58,0),(5.76,0),(5.78,1,3),(5.94,1),(6.02,0),(6.26,0),(6.33,1),(6.5,1),(6.6,0),(6.84,0),(6.86,1,3),(7.02,.5),(7.12,0)]
        bl=[(0,0),(4.7,0),(4.72,1,3),(4.9,.8),(4.98,0),(5.76,0),(5.78,1,3),(5.94,.8),(6.02,0),(6.84,0),(6.86,.9,3),(7.1,.5),(7.2,0),(7.5,0),(7.8,.5),(8,.9)]
        t=[(0,W_,0),(4.46,W_,0),(4.48,a,3),(4.72,pale,3),(4.97,a,3),(5.25,a,0),(5.32,tuple(.55*q+.35 for q in b),0),(5.5,b,0),(5.78,pale,3),(6,b,3),(6.3,z,0),(8,z,0)]
        d=[(0,0),(6.3,0),(6.36,.8),(6.6,1),(7.3,1),(8,.95)]
    elif way==1:                                                                      # a heart that knocks: two thumps each beat, closer every time
        kn=[(0,1.0)]; jj=[(0,0)]; g=[(0,0),(.4,.35)]; w=[(0,0)]; bl=[(0,0)]; m=[(0,0)]
        for i,q in enumerate((1,2,3,4,5,5.5,6,6.5,6.75,7,7.25)):
            base=1+.028*i; kn+=[(q-.02,base),(q,base+.16,3),(q+.2,base+.03,1)]; jj+=[(q-.01,0),(q,.9+.14*i,3),(q+.22,0,1)]; g+=[(q-.02,.45+.05*i),(q,1.5+.12*i,3),(q+.2,.55+.05*i,1)]; bl+=[(q-.02,0),(q,.35+.05*i,3),(q+.16,0)]
            if q>=4: f=i%2; m+=[(q-.01,1-f,0),(q,f,3)]
            if q in(3,5,6.5): w+=[(q-.02,0),(q,.5,3),(q+.22,0,1)]
        s=tr(s=kn+[(7.5,1.35),(8,1.6,2)],r=[(0,0),(3.98,0),(4,-3,3),(4.98,-2),(5,3,3),(5.98,2),(6,-4,3),(6.98,-2),(7,4,3),(8,0)],j=jj+[(7.5,.5),(8,3)]); w+=[(7.7,0),(8,.3)]; bl+=[(7.5,0),(8,1)]; g+=[(7.6,.7),(8,.4)]
        t=[(0,W_,0),(2.98,W_,0),(3,a,3),(4.98,a,0),(5,b,3),(6.48,b,0),(6.5,z,3),(8,z,0)]; d=[(0,0),(6.48,0),(6.5,1,3),(6.98,1),(7,.2,3),(7.23,.2),(7.25,1,3),(8,1)]
    else:                                                                             # flash cuts: a different frame of the same picture on every half beat
        st=[(1.0,0,0,0),(1.5,.16,-.1,3),(1.35,-.15,.12,-3),(2.0,.05,-.28,0),(1.6,-.2,-.1,5),(1.25,.1,.05,-5),(2.2,0,-.3,2),(1.45,.18,.15,-4),(1.8,-.12,-.22,4),(1.15,0,0,0),(2.4,.03,-.33,-2),(1.5,-.18,.05,6)]
        ts=[0,1,1.75,2.5,3.25,4,4.5,5,5.5,6,6.33,6.66]; k={c:[] for c in 'sxyr'}; jj=[]; g=[(0,0),(.5,.4),(.98,.5)]; w=[(0,0)]; bl=[(0,0)]; m=[(0,0)]
        for i,q in enumerate(ts):
            e=ts[i+1] if i+1<len(ts) else 7
            for c,v in zip('sxyr',st[i]): k[c]+=[(q,v,3),(e-.01,v*(1.07 if c=='s' else 1))]
            if i: jj+=[(q-.01,0),(q,1.4,3),(q+.25,0,1)]; g+=[(q-.01,.8),(q,2.6,3),(q+.2,.95,1)]; bl+=[(q-.01,0),(q,.5,3),(q+.14,0)]
            if i in(2,5,8): m+=[(q-.01,0),(q,1,3),(e-.01,1),(e,0,3)]
            if i in(3,7): w+=[(q-.01,0),(q,.55,3),(q+.25,0,1)]
        k['s']+=[(7,1.1,3),(8,1.35,2)]; k['x']+=[(7,0,3)]; k['y']+=[(7,0,3)]; k['r']+=[(7,0,3),(8,5,2)]
        s=tr(j=jj+[(7,0),(8,2.5,2)],**k); g+=[(6.99,.9),(7,.6,3),(8,.3)]; w+=[(7.75,0),(8,.3)]; bl+=[(7,0),(8,1,2)]
        t=[(0,W_,0),(3.24,W_,0),(3.25,a,3),(4.99,a,0),(5,b,3),(5.99,b,0),(6,z,3),(8,z,0)]; d=[(0,0),(5.99,0),(6,1,3),(6.32,1),(6.33,0,3),(6.65,0),(6.66,1,3),(8,1)]
    c=[(0,.3),(.5,0),(4.4,0),(4.48,1.35,3),(4.72,.15,3),(4.97,1.35,3),(5.3,.8),(5.78,.2,3),(6,1.4,3),(8,1.2)] if way==0 else [(0,0),(2.98,0),(3,1.2,3),(8,1.3)] if way==1 else [(0,0),(3.24,0),(3.25,1.25,3),(8,1.3)]
    s.update(tr(g=g,w=w,m=m,b=bl,c=c,d=d,k=[(0,1.25),(2.2,1.55),(4.2,1.25),(5.5,1.6),(6.5,1.9),(8,1.7)])); s.update(tints(t)); return s
def after(n,calm,start=True,end=True,every=4):
    """The part with the words: white, then a clear picture that thumps with the drum and melts once in every bar."""
    s=[(0,1.12),(.19,1.0,1)] if start else [(0,1)]; j=[(0,2.2),(.6,0,1)] if start else [(0,0)]; w=[(0,.3),(.1,1),(.2,.12,3),(.45,0)] if start else [(0,0)]; g=[(0,1.2),(.3,1)]; b=[(0,.6),(.25,0)] if start else [(0,0)]; r=[(0,0)]; m=[(0,0)]
    for q in range(0,n,every):
        if q or not start: s+=[(q-.01,1.0),(q,1.055 if calm else 1.11,3),(q+.45,1.0,1)]; j+=[(q-.01,0),(q,.5 if calm else 1.6,3),(q+.45,0,1)]; g+=[(q-.01,1),(q,1.12,3),(q+.3,1)]
        if q+1.9<n-2:
            c=q+1.32; b+=[(c-.17,0),(c,1.0,2),(c+.32,0,1)]; g+=[(c-.17,1),(c,1.6,2),(c+.36,1,1)]; j+=[(c-.17,0),(c,.8,0),(c+.3,0)]; s+=[(c-.17,1.0),(c,1.03,2),(c+.3,1,1)]
        if not calm and q+3<n-2:
            for p,sg in((2.46,1),(3,-1)): s+=[(q+p-.01,1.0),(q+p,1.07,3),(q+p+.3,1,1)]; j+=[(q+p-.01,0),(q+p,1.3,3),(q+p+.3,0,1)]; r+=[(q+p-.01,0),(q+p,2.2*sg,3),(q+p+.35,0,1)]
            if q%8==4: m+=[(q+2.45,0),(q+2.46,1,3),(q+2.72,1),(q+2.73,0,3)]
    if end: g+=[(n-2.6,1),(n-.3,0,4)]
    return tr(s=s,j=j,w=w,g=g,b=b,r=r,m=m)
def strobe(id,si,en,song,look,tint,pal,way,rest,one=True):
    tpl("mood-"+id,si,en,song,look,tint,"Mood",[S(8,"full","none","none","none","",.6,score=opening(pal,way))]+rest,one,True)
def P_(n,stage="full",hold="push",calm=True,start=True,end=True,every=4,power=.35): return S(n,stage,"none","none",hold,f"0:dust~{n}",power,score=after(n,calm,start,end,every))
strobe("breath","හුස්ම","Breath","drop-night","warm","3A2E1F","red",0,[P_(24)])
strobe("shake","ගැස්ම","Shaken","drop-rain","moody","4A0D12","red",2,[P_(24,calm=False)])
strobe("heart","හද ගැස්ම","Heartbeat","drop-hope","warm","5A1E2A","rose",1,[P_(24,calm=False)])
strobe("frost","සීතල","Frost","drop-night","teal","16384A","blue",0,[P_(24)])
strobe("storm","අකුණු","Lightning","drop-rain","moody","1C2230","blue",2,[P_(24,calm=False)])
strobe("ember","ගිනි පුපුරු","Embers","drop-night","warm","6B3A12","gold",0,[P_(24)])
strobe("neon","නියොන් රෑ","Neon night","drop-rain","vivid","2A0F45","violet",2,[P_(24,calm=False)])
strobe("sea","මුහුද වගේ","Like the sea","drop-hope","teal","0F3D3A","teal",1,[P_(24)])
strobe("grey","අළු පාට","Grey","drop-hope","moody","2A2A2A","grey",1,[P_(24,calm=False)])
strobe("letter","ලියුම","Letter","drop-rain","warm","4B4033","gold",2,[P_(24,"card","push",power=.8)])
strobe("two","එදා සහ අද","Then and now","drop-night","warm","33302A","red",0,[P_(12,end=False),P_(12)],False)
strobe("three","මතක තුනක්","Three memories","drop-rain","warm","3B2F2F","rose",2,[P_(8,calm=False,end=False),P_(8,calm=False,end=False),P_(8,calm=False)],False)
strobe("four","හතරක්","Four of us","drop-night","teal","223344","violet",0,[P_(4,calm=False,end=False),P_(4,calm=False,end=False),P_(8,calm=False,end=False),P_(8,calm=False)],False)
strobe("six","පොකුර","All together","drop-hope","vivid","402030","red",1,[P_(4,calm=False,end=False),P_(4,calm=False,end=False),P_(4,calm=False,end=False),P_(4,calm=False,end=False),P_(8,calm=False)],False)
strobe("burn","පිච්චුණු ෆිල්ම්","Burnt film","drop-rain","warm","5C2C0C","gold",2,[P_(12,"full","hand",False,end=False,power=1.4),P_(12,"full","hand",False,power=1.4)],False)

def scene(t,pics,W=None):
    b=60/BPM[t["song"]]; out=[]
    for i,s in enumerate(t["shots"]):
        m=dict(s); m["pic"]=0 if t["one"] else i
        if s.get("score"): m["score"]={c:[[q[0]*b,q[1],q[2]] for q in v] for c,v in s["score"].items()}
        m["hits"]=[dict(h,t=h["t"]*b,**({"length":h["length"]*b} if "length" in h else {})) for h in s["hits"]]; out.append(m)
    return dict(shots=out,pics=pics,beat=b,look=t["look"])
if __name__=="__main__":
    for t in T: n=sum(s["beats"] for s in t["shots"]); assert 28<=n<=37 and n==int(n),(t["id"],n)
    if "--film" in sys.argv:
        import glob,render; i=sys.argv.index("--film"); name,out,folder,mus=sys.argv[i+1:i+5]; t=next(x for x in T if x["id"]==name)
        names=sys.argv[i+5:] or sorted(glob.glob(folder+"/*")); pics=render.load([x.split("@")[0] for x in names])
        for p,x in zip(pics,names):
            if "@" in x: render.FOCUS[id(p)]=tuple(float(v) for v in x.split("@")[1].split(","))
        sc=scene(t,pics)
        if t["mood"] and os.environ.get("WORDS"):
            import cv2; b=60/BPM[t["song"]]; W=sorted(glob.glob(os.environ["WORDS"]+"/*.png")); at=8*b+.3; ln=[1,.75,.75,1.5]; sc["words"]=[]
            for k in range(200):
                d=ln[k%4]*b
                if at+d>30*b: break
                im=cv2.imread(W[k%len(W)],-1); sc["words"].append((at,at+d-.04,cv2.resize(im,(render.W,render.H),interpolation=cv2.INTER_AREA).astype("float32"))); at+=d
        render.video(sc,out,f"{mus}/{t['song']}.m4a")
    elif "--json" in sys.argv:
        o=[dict(id=str(uuid.uuid5(uuid.NAMESPACE_URL,"swiftcut.motion/"+t["id"])).upper(),key=t["id"],si=t["si"],en=t["en"],song=t["song"],look=t["look"],tint=t["tint"],group=t["group"],one=t["one"],mood=t["mood"],shots=[{k:v for k,v in s.items()} for s in t["shots"]]) for t in T]
        json.dump(o,open(os.path.join(os.path.dirname(os.path.abspath(__file__)),"..","..","SwiftCut","Resources","motion.json"),"w"),ensure_ascii=False,separators=(",",":"))
    else: print(len(T),[ (t["id"],sum(s["beats"] for s in t["shots"]),len(t["shots"])) for t in T])
