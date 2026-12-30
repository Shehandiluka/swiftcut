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

# ---------- moods: one photo or a few, a dark opening that holds its breath, colour at the drop, then the song's words
OPEN=dict(
 breath="0:fadein~2.6+flicker~3.4+mono~5.2 2.6:strike~.6 3.4:strike*.7~.4 4.6:pulse*.5 5.2:amber~.9 5.6:bloom*.8 6.1:cold*.7~.5+flip~.5 6.6:red~1.1 6.8:flip~.2 7.1:flip~.25+bloom*.7 7.7:strike~.3+red~.3",
 storm="0:fadein~1.2+mono~8 1.5:strike~.35 2:flicker~1.4 3.5:strike~.3 3.9:strike*.6~.2 5:flicker~1 6:strike~.5+shake*.5 6.7:flip~.3 7:strike~.2 7.25:blink 7.5:strike~.5",
 blood="0:red~8+fadein~2 1:flicker~2 3:thud~.8 4:thud~.8 5:thud~.8 5.5:flip~.4 6:thud~.8+flip~.2 6.5:bloom*.8 7:flip~.3 7.3:strike~.2 7.6:blink",
 ember="0:amber~8+fadein~3+dust~8 2:bloom*.5 4:bloom*.7 5:flicker~1.2 6.2:flip~.4 6.6:strike*.5~.3 7:bloom 7.6:strike~.4",
 frost="0:cold~8+fadein~2.4+dust~8 2.5:strike*.6~.4 4:bloom*.6 5:flip~.3 5.5:rgb*1.5 6:flicker~1 7:rgb*2+flip~.3 7.5:strike~.5",
 mirror="0:mono~4+fadein~1.5 2:flip~1 3:bloom*.6 4:flip~.5+amber~1 5:flip~.5+cold~1 6:flip~.25+red~.6 6.5:flip~.25 7:flip~.25+rgb*2 7.5:strike~.5",
 heart="0:fadein~1.5+mono~8 0.5:thud~.9 2:thud~.9 3.5:thud~.9 5:thud~.8 6:thud~.6 6.75:thud~.6 7.4:blink")
HIT="0:flash*.8+bloom*1.2+shake*.5"
def swell(n,first="",kind="bloom*.9"): return (HIT+" "+first+" "+" ".join(f"{q}:{kind}" for q in range(4,n,4))+f" 0:dust~{n}").strip()
def mood(id,si,en,song,look,tint,o,after,one=True,hold0="ease"): tpl("mood-"+id,si,en,song,look,tint,"Mood",[S(8,"full","none","none",hold0,OPEN[o],.7)]+after,one,True)
END=lambda n:f" {n-3}:fadeout~3"
mood("breath","හුස්ම","Breath","drop-night","warm","3A2E1F","breath",[S(24,"full","none","none","push",swell(24)+END(24),.8)])
mood("storm","අකුණු","Lightning","drop-rain","moody","1C2230","storm",[S(24,"full","none","none","orbit",swell(24)+END(24),.7)])
mood("blood","රතු රෑ","Red night","drop-night","moody","4A0D12","blood",[S(24,"full","none","none","push",swell(24,"2:thud~.8 6:thud~.8 10:thud~.8 14:thud~.8")+END(24),.8)])
mood("ember","ගිනි පුපුරු","Embers","drop-hope","warm","6B3A12","ember",[S(24,"depth","none","none","none",swell(24)+END(24))])
mood("frost","සීතල","Frost","drop-rain","teal","16384A","frost",[S(24,"depth","none","none","none",swell(24)+END(24))])
mood("mirror","කණ්ණාඩිය","Mirror","drop-night","vivid","2B2140","mirror",[S(24,"full","none","none","tilt",swell(24,"2:rgb 6:rgb 10:rgb 14:rgb")+END(24),.6)])
mood("heart","හද ගැස්ම","Heartbeat","drop-hope","warm","5A1E2A","heart",[S(24,"full","none","none","push",swell(24,"2:thud~.8 6:thud~.8 10:thud~.8 14:thud~.8 18:thud~.8")+END(24),.8)])
mood("letter","ලියුම","Letter","drop-hope","warm","4B4033","ember",[S(24,"card","none","none","push",swell(24)+END(24))])
mood("grey","අළු පාට","Grey","drop-rain","moody","2A2A2A","storm",[S(24,"full","none","none","push",swell(24)+" 0:mono~24"+END(24),.8)])
mood("two","එදා සහ අද","Then and now","drop-night","warm","33302A","breath",[S(12,"full","none","none","push",swell(12),.8),S(12,"full","none","none","orbit",swell(12)+END(12),.8)],False)
mood("three","මතක තුනක්","Three memories","drop-hope","warm","3B2F2F","mirror",[S(8,"full","none","none","push",swell(8),.8),S(8,"depth","none","none","none",swell(8)),S(8,"card","none","none","push",swell(8)+END(8))],False)
mood("four","හතරක්","Four of us","drop-rain","teal","223344","frost",[S(4,"full","none","none","push",HIT+" 0:dust~4"),S(4,"full","none","none","rise","0:bloom+dust~4"),S(4,"full","none","none","orbit","0:bloom+dust~4"),S(4,"full","none","none","tilt","0:bloom+dust~4"),S(8,"depth","none","none","none",swell(8)+END(8))],False)
mood("wall","මතක බිත්තිය","Wall of memories","drop-night","warm","2E2A3D","heart",[S(8,"full","none","none","push",swell(8),.8),S(8,"wall","none","none","push","0:bloom*.7"),S(8,"depth","none","none","none",swell(8)+END(8))],False)
mood("burn","පිච්චුණු ෆිල්ම්","Burnt film","drop-rain","warm","5C2C0C","ember",[S(12,"full","none","none","hand",swell(12,"2:amber~.4 6:amber~.3+flip~.3 9:strike*.5~.3"),.9),S(12,"full","none","none","hand",swell(12,"2:amber~.4 7:strike*.5~.3")+END(12),.9)],False)
mood("neon","නියොන් රෑ","Neon night","drop-night","vivid","2A0F45","frost",[S(24,"full","none","none","orbit",swell(24,"2:rgb*1.4 6:rgb*1.4 10:rgb*1.4+flip~.3 14:rgb*1.4 18:rgb*1.4")+END(24),.8)])

def scene(t,pics,W=None):
    b=60/BPM[t["song"]]; out=[]
    for i,s in enumerate(t["shots"]): m=dict(s); m["pic"]=0 if t["one"] else i; m["hits"]=[dict(h,t=h["t"]*b,**({"length":h["length"]*b} if "length" in h else {})) for h in s["hits"]]; out.append(m)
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
