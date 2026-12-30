"""The reference for SwiftCut's motion engine (Engine/Moves.swift draws the same thing on the phone).
It exists so that a template's look can be judged as a real video without an iPhone:  python3 render.py <template> out.mp4 --pics folder"""
import cv2, numpy as np, sys, json, glob, subprocess, math, os
from multiprocessing import Pool
W=int(os.environ.get('WIDE',540)); H=W*16//9; FPS=30; A=H/W; SHUTTER=.8/FPS; LENS=1.7
cv2.setNumThreads(1)

# ---------- pace
def out(x,k=5.5): x=min(1,max(0,x)); return (1-math.exp(-k*x))/(1-math.exp(-k))            # fast, then settling
def inn(x,k=5.5): x=min(1,max(0,x)); return (math.exp(k*x)-1)/(math.exp(k)-1)              # still, then gone
def back(x): x=min(1,max(0,x)); return 1-math.exp(-6.2*x)*math.cos(7.6*x)*(1-x)            # settles past the mark once
def soft(x): x=min(1,max(0,x)); return x*x*(3-2*x)
def hash1(i,s=0): return (math.sin(i*127.1+s*311.7)*43758.5453)%1

# ---------- a plate in space: x,y,z in canvas widths (y down, z away), turns in degrees, scale
def plate(x=0,y=0,z=0,rx=0,ry=0,rz=0,s=1): return dict(x=x,y=y,z=z,rx=rx,ry=ry,rz=rz,s=s)
def rot(rx,ry,rz):
    a,b,c=(math.radians(v) for v in (rx,ry,rz)); ca,sa,cb,sb,cc,sc=math.cos(a),math.sin(a),math.cos(b),math.sin(b),math.cos(c),math.sin(c)
    X=np.array([[1,0,0],[0,ca,-sa],[0,sa,ca]]); Y=np.array([[cb,0,sb],[0,1,0],[-sb,0,cb]]); Z=np.array([[cc,-sc,0],[sc,cc,0],[0,0,1]]); return Y@X@Z
def homography(p,cam=None):
    R=rot(p['rx'],p['ry'],p['rz']); T=np.array([p['x'],p['y'],p['z']]); M=np.column_stack([R[:,0]*p['s'],R[:,1]*p['s'],T])
    if cam is not None: C=rot(cam['rx'],cam['ry'],cam['rz']); M=C@(M-np.array([[0,0,cam['x']],[0,0,cam['y']],[0,0,cam['z']]])); M=M.copy(); M[:,:]*=1; M[0]*=cam['s']; M[1]*=cam['s']
    return np.array([LENS*M[0],LENS*M[1],M[2]+np.array([0,0,LENS])])          # plate -> canvas, homogeneous

ys,xs=np.mgrid[0:H,0:W].astype(np.float32); CX=(xs+.5)/W-.5; CY=((ys+.5)/H-.5)*A
def back_uv(M):
    I=np.linalg.inv(M); w=I[2,0]*CX+I[2,1]*CY+I[2,2]
    # a point behind the lens has the wrong sign of depth
    u=(I[0,0]*CX+I[0,1]*CY+I[0,2])/w; v=(I[1,0]*CX+I[1,1]*CY+I[1,2])/w
    d=M[2,0]*u+M[2,1]*v+M[2,2]; return u.astype(np.float32),v.astype(np.float32),(d>.05)

def shot(img,half,Ms,tile=True,n=14,rgb=0.,round_=.0,border=0.,shade=1.):
    """Draws a picture on a plate whose half size is `half` (canvas widths), blurred by how far it moves while the shutter is open."""
    (u0,v0,k0),(um,vm,km),(u1,v1,k1)=(back_uv(M) for M in Ms); ih,iw=img.shape[:2]; hw,hh=half
    move=max(float(np.abs(u1-u0)[::40,::40].max()),float(np.abs(v1-v0)[::40,::40].max())); n=1 if move<.0015 or n==1 else n
    n=min(26,max(n,int(4+move*44))) if n>1 else 1; step=move/max(1,n)*iw/(2*hw)
    while step>3 and min(img.shape[:2])>40: img=half_of(img); step/=2
    ih,iw=img.shape[:2]
    acc=np.zeros((H,W,3),np.float32); al=np.zeros((H,W),np.float32); px=1/(W*max(.05,abs(np.linalg.det(Ms[1][:2,:2]))**.5/LENS))
    for i in range(n):
        f=(i+.5)/n if n>1 else .5; a,b,c=(1-f)*(1-2*f),4*f*(1-f),f*(2*f-1); u=a*u0+b*um+c*u1; v=a*v0+b*vm+c*v1
        def look(e):
            s=1+e; X=(u*s/hw*.5+.5)*iw-.5; Y=(v*s/hh*.5+.5)*ih-.5; return cv2.remap(img,X,Y,cv2.INTER_LINEAR,borderMode=cv2.BORDER_REFLECT if tile else cv2.BORDER_REPLICATE)
        if rgb>0: r,g,b_=look(rgb),look(0),look(-rgb); c3=np.dstack([b_[...,0],g[...,1],r[...,2]])
        else: c3=look(0)
        c3=c3.astype(np.float32)
        if tile: m=km.astype(np.float32)
        else:
            R=round_; qx=np.abs(u)-(hw-R); qy=np.abs(v)-(hh-R); d=np.hypot(np.maximum(qx,0),np.maximum(qy,0))+np.minimum(np.maximum(qx,qy),0)-R
            m=np.clip(.5-d/px,0,1)*km
            if border>0: e=np.clip(.5-(d+border)/px,0,1)[...,None]; c3=c3*e+np.array([245,248,250],np.float32)*(1-e)
        acc+=c3*m[...,None]; al+=m
    return acc*shade/n,al/n                                                          # premultiplied

_half={}
def half_of(i):
    k=id(i)
    if k not in _half: _half[k]=(cv2.resize(i,(i.shape[1]//2,i.shape[0]//2),interpolation=cv2.INTER_AREA),i)
    return _half[k][0]
def over(top,al,base): return top+base*(1-al[...,None])
def size(img,fill=True,k=1.):
    r=img.shape[1]/img.shape[0]                                                      # half size of a plate
    if fill: return (.5*max(1,A*r)*k,.5*max(A,1/r)*k)
    return (.5*k,.5*k/r) if r>1/A*.98 or True else None
def fit(img,w,h): r=img.shape[1]/img.shape[0]; s=min(w,h*r); return (s/2,s/2/r)
_soft={}
def blurred(i,img):
    if i not in _soft: s=cv2.resize(img,(max(8,img.shape[1]//8),max(8,img.shape[0]//8)),interpolation=cv2.INTER_AREA); _soft[i]=cv2.GaussianBlur(s,(0,0),s.shape[1]/28)
    return _soft[i]
FOCUS={}
def cover(img,ar):
    h,w=img.shape[:2]; r=w/h; fx,fy=FOCUS.get(id(img),(.5,.5))
    if r>ar: k=int(h*ar); x=int(min(w-k,max(0,fx*w-k/2))); return img[:,x:x+k]
    k=int(w/ar); y=int(min(h-k,max(0,fy*h-k/2))); return img[y:y+k]
def aim(img):
    """Slides a picture that fills the canvas so that what matters stays in it."""
    fx,fy=FOCUS.get(id(img),(.5,.5)); hx,hy=size(img); return np.array([[1,0,min(hx-.5,max(.5-hx,(.5-fx)*2*hx))],[0,1,min(hy-A/2,max(A/2-hy,(.5-fy)*2*hy))],[0,0,1]])

# ---------- how a shot comes in and goes out: a = how far it still is from rest (1 = just cut)
def swing(kind,a,going):
    s=-1 if going else 1                                                              # out one way, in from the other: it reads as one movement
    p=plate()
    if kind=='left': p['x']=1.15*a*s
    elif kind=='right': p['x']=-1.15*a*s
    elif kind=='up': p['y']=1.5*a*s
    elif kind=='down': p['y']=-1.5*a*s
    elif kind=='zoom': p['s']=math.exp(math.log(3.2)*a) if going else math.exp(math.log(.38)*a)     # through the picture
    elif kind=='pull': p['s']=math.exp(math.log(.38)*a) if going else math.exp(math.log(3.2)*a)
    elif kind=='spin': p['rz']=-100*a*s; p['s']=1+.9*a
    elif kind=='unspin': p['rz']=100*a*s; p['s']=1+.9*a
    elif kind=='twist': p['rz']=-70*a*s; p['s']=math.exp(math.log(3.4)*a) if going else math.exp(math.log(.4)*a)
    elif kind=='diag': p['x']=.9*a*s; p['y']=-1.1*a*s; p['rz']=-22*a*s
    elif kind=='flip': p['ry']=-88*a*s; p['s']=1+.25*a
    elif kind=='tumble': p['rx']=80*a*s; p['s']=1+.3*a
    elif kind=='pop': p['s']=1+(.45*a if going else -.5*a)
    return p
def add(p,q):
    o={k:p[k]+q[k] for k in ('x','y','z','rx','ry','rz')}; o['s']=p['s']*q['s']; return o
def hold(kind,f,t,pw,seed=0):
    p=plate(); e=f
    if kind=='push': p['s']=1.02+.16*e*pw
    elif kind=='ease': p['s']=1.22-.18*soft(e)*pw
    elif kind=='driftl': p['s']=1.16; p['x']=(.06-.12*e)*pw
    elif kind=='driftr': p['s']=1.16; p['x']=(-.06+.12*e)*pw
    elif kind=='rise': p['s']=1.16; p['y']=(.08-.16*e)*pw
    elif kind=='orbit': p['s']=1.12; p['ry']=(-13+26*e)*pw; p['rx']=5*math.sin(e*math.pi)*pw
    elif kind=='tilt': p['s']=1.1+.1*e; p['rz']=(-5+10*e)*pw; p['rx']=(8-14*e)*pw
    elif kind=='hand': p['s']=1.1; p['x']=.014*math.sin(t*2.3+seed)*pw; p['y']=.018*math.sin(t*1.7+seed*2)*pw; p['rz']=1.1*math.sin(t*1.3+seed)*pw
    else: p['s']=1.03
    return p
REST=dict(s=1,x=0,y=0,r=0,g=1,k=1,c=1,tr=1,tg=1,tb=1,w=0,b=0,m=0,d=0,j=0)
def cue(score,ch,t):
    """A channel of the score at a moment. Each cue is [time, value, how it is reached]: 0 evenly, 1 fast then settling, 2 slow then rushing, 3 at once, 4 gently."""
    l=score.get(ch) if score else None
    if not l: return REST[ch]
    if t<=l[0][0]: return l[0][1]
    for a,b in zip(l,l[1:]):
        if t<b[0]:
            f=(t-a[0])/max(1e-5,b[0]-a[0]); e=b[2]; f=0 if e==3 else out(f,5) if e==1 else inn(f,5) if e==2 else soft(f) if e==4 else f; return a[1]+(b[1]-a[1])*f
    return l[-1][1]
def scored(score,t):
    if not score: return plate()
    j=cue(score,'j',t); n=lambda q,o:math.sin(t*q+o)+.6*math.sin(t*q*1.73+o*2.1)
    return plate(x=cue(score,'x',t)+.011*j*n(61,1),y=cue(score,'y',t)+.013*j*n(53,2),rz=cue(score,'r',t)+.7*j*n(47,3),s=cue(score,'s',t)*(1+.012*abs(j)))
def hits(l,t):
    """What the beats do: a movement, and light, colour split and glow."""
    p=plate(); g=dict(light=0.,rgb=0.,glow=0.,dark=0.,mono=0.,bloom=0.,wash=0.,red=0.,amber=0.,cold=0.,flip=0,level=1.,dust=0.)
    for h in l:
        d=t-h['t']; n=h.get('length',.2); w=h.get('power',1); k=h['kind']; on=-.0005<=d<n
        if k=='bloom':                                                                # swells into the beat and falls away after it
            if -.13<d<1: e=(1+d/.13)**2 if d<0 else math.exp(-d*8.5); g['bloom']=max(g['bloom'],e*w); p['s']*=1+.05*e*w
            continue
        if k=='fadein': g['level']*=soft(d/n) if d>=0 else 0; continue
        if on:
            if k=='strike': g['wash']=max(g['wash'],w*(1-d/n)**.5)
            elif k=='flicker': g['level']*=.18+.82*hash1(int(d*13),h['t'])
            elif k=='fadeout': g['level']*=1-soft(d/n)
            elif k in('red','amber','cold'): g[k]=max(g[k],w)
            elif k=='flip': g['flip']=1
            elif k=='dust': g['dust']=w
            elif k=='thud': e=math.exp(-d*11)+.7*math.exp(-abs(d-.24)*14)*(d>.2); p['s']*=1+.07*e*w; g['level']*=1-.25*(1-min(1,e))*w
        if d<-.0005: continue
        w=h.get('power',1); k=h['kind']; e=math.exp(-d*8.5)*w
        if k=='pulse': p['s']*=1+.13*e
        elif k=='dip': p['s']*=1-.0*e; p['z']+=.32*e
        elif k=='shake': q=math.exp(-d*7)*w; p['x']+=.035*q*math.sin(d*88); p['y']+=.045*q*math.cos(d*71+1); p['rz']+=2.6*q*math.sin(d*63+2); p['s']*=1+.05*q
        elif k=='swingl': q=math.exp(-d*5.5)*w; p['rz']+=9*q*math.cos(d*13); p['s']*=1+.12*q
        elif k=='swingr': q=math.exp(-d*5.5)*w; p['rz']-=9*q*math.cos(d*13); p['s']*=1+.12*q
        elif k=='kickl': q=math.exp(-d*7)*w; p['ry']+=24*q; p['s']*=1+.1*q
        elif k=='kickr': q=math.exp(-d*7)*w; p['ry']-=24*q; p['s']*=1+.1*q
        elif k=='flash': g['light']+=.62*math.exp(-d*15)*w
        elif k=='rgb': g['rgb']+=.035*math.exp(-d*9)*w
        elif k=='glow': g['glow']+=.9*math.exp(-d*4.5)*w
        elif k=='blink': g['dark']=max(g['dark'],w if (d*24)%2<1 and d<.21 else 0)
        elif k=='mono': g['mono']=max(g['mono'],w if d<n else 0)
    return p,g

def stage(sc,i,t,L):
    """One shot at `t` seconds from its cut, on black. Returns the picture and its light."""
    m=sc['shots'][i]; pics=sc['pics']; n=len(sc['shots']); img=pics[m['pic']%len(pics)]; pw=m.get('power',1); st=m.get('stage','full'); beat=sc['beat']
    Te=min(m.get('te',.42),L*.62); Tl=min(m.get('tl',.24),L*.36); en,lv=m.get('enter','none'),m.get('leave','none')
    def body(tt,stay=True):
        a=1-(back(tt/Te) if en=='pop' else out(tt/Te)); b=inn((tt-(L-Tl))/Tl)
        p=hold(m.get('hold','push'),min(1,max(0,tt/L)),tt,pw,i) if stay else plate()
        if en!='none': p=add(p,swing(en,a,False))
        if lv!='none': p=add(p,swing(lv,b,True))
        return add(add(p,scored(m.get('score'),tt)),hits(m.get('hits',[]),tt)[0])
    _,g=hits(m.get('hits',[]),t); g['score']={ch:cue(m['score'],ch,t) for ch in REST} if m.get('score') else None; T3=(t-SHUTTER/2,t,t+SHUTTER/2); base=np.zeros((H,W,3),np.float32)
    other=lambda k:pics[(m['pic']+k)%len(pics)]
    def back_drop(k=1.25,dim=.62,pic=None,idx=None):
        q=img if pic is None else pic; s=blurred(m['pic']%len(pics) if idx is None else idx,q)
        c,a=shot(s,size(q),[homography(add(plate(s=k),plate(ry=-hold('orbit',min(1,tt/L),tt,.5)['ry'],s=1+.05*tt/L))) for tt in T3],n=1); return c*dim*min(2.2,max(.75,105/max(12,float(q[::16,::16].mean()))))
    if st=='full':
        c,a=shot(img,size(img),[homography(body(tt))@aim(img) for tt in T3],rgb=g['rgb']); base=over(c,a,base)
    elif st=='card':                                                                  # a framed print turning in front of its own blurred self
        base=back_drop(); hf=fit(img,.84,A*.74)
        def cd(tt): p=body(tt,False); f=tt/L; return add(p,plate(ry=(-20+40*f)*pw,rx=7*math.sin(f*3)*pw,rz=(-2.5+5*f)*pw,s=.96+.08*f))
        for dx,sh in ((.035,0),(0,1)):
            c,a=shot(img,hf,[homography(add(cd(tt),plate(x=dx*(1-sh),y=dx*1.4*(1-sh),z=.06*(1-sh)))) for tt in T3],tile=False,rgb=g['rgb']*sh,round_=.02,border=.018*sh,shade=1)
            if not sh: a=cv2.GaussianBlur(a,(0,0),W*.022)*.6; c=c*0
            base=over(c,a,base)
    elif st=='cube':                                                                  # the last picture and this one on two sides of a turning box
        T=min(.62,L*.7); d=.5
        def face(tt,off):
            q=out(tt/T,4.2); q=q if en!='right' else q; an=math.radians((-90*(1-q)+off)*(-1 if en=='right' else 1)); zoom=-.28*math.sin(q*math.pi)
            h=hits(m.get('hits',[]),tt)[0]; f=hold('push',tt/L,tt,pw)['s']
            return dict(x=math.sin(-an)*d,y=0,z=d-math.cos(an)*d-zoom*1.4,rx=0,ry=math.degrees(-an),rz=0,s=1),dict(plate(),s=(f if q>.999 else 1+(f-1)*q)*h['s'],x=0,rz=0)
        base=back_drop(1.3,.4)
        prev=pics[sc['shots'][i-1]['pic']%len(pics)] if i else img; L2=[]
        for off,pc in ((90,prev),(0,img)):
            Ms=[]
            for tt in T3: a_,b_=face(tt,off); b_=dict(b_); h=hits(m.get('hits',[]),tt)[0]; Ms.append(np.diag([b_['s'],b_['s'],1])@homography(a_))
            z=face(t,off)[0]; vis=math.cos(math.radians(z['ry'])); L2.append((z['z'],pc,Ms,vis))
        for z,pc,Ms,vis in sorted(L2,key=lambda q:-q[0]):
            if vis<.02: continue
            cv=cover(pc,1/A); c,a=shot(cv,(.5,A/2),Ms,tile=False,shade=.35+.65*max(0,vis)**.7,rgb=g['rgb']); base=over(c,a,base)
        if lv!='none' and t>L-Tl:                                                    # leave like any other shot
            c,a=shot(img,size(img),[homography(body(tt))@aim(img) for tt in T3]); base=over(c,a,base)
    elif st=='ring':                                                                  # prints on a wheel; each beat brings the next one round
        base=back_drop(1.3,.5); N=7; Rr=1.12; bt=[h['t'] for h in m.get('hits',[]) if h['kind']=='turn'] or [0]
        def ang(tt): return sum(back((tt-b)/.5) for b in bt if tt>=b)+.12*(tt/L-.5)
        def pos(k,tt):
            an=(k-ang(tt)+len(bt))*2*math.pi/N; e=body(tt,False); return an,e
        L2=[]
        for k in range(N):
            pc=cover(other(k),.76); hf=(.35,.35/.76); Ms=[]
            for tt in T3:
                an,e=pos(k,tt); p=dict(x=math.sin(an)*Rr,y=.03*math.sin(tt*2+k),z=Rr*(1-math.cos(an))+.12,rx=0,ry=-math.degrees(an)*.9,rz=0,s=1.12); cam=dict(plate(),rx=-5+2*math.sin(tt),s=e['s'],rz=e['rz'],x=-e['x'],y=-e['y'],z=0); Ms.append(homography(p,cam))
            an,_=pos(k,t); L2.append((1-math.cos(an),pc,hf,Ms))
        for z,pc,hf,Ms in sorted(L2,key=lambda q:-q[0]):
            if z>1.55: continue
            c,a=shot(pc,hf,Ms,tile=False,round_=.025,border=.012,shade=max(.15,1-.5*z)); base=over(c,a,base)
    elif st=='wall':                                                                  # a wall of prints: the camera pulls away, crosses it, and falls into one
        cols,rows=7,7; cw,ch=.46,.62; gap=.035; mid=(3,3)
        def cam(tt):
            f=tt/L; q=soft(min(1,f/.8)); d=inn((f-.72)/.28,4); o=out(f/.35,4); s=2.05*(1-o)+.62*o; s=math.exp(math.log(s)*(1-d)+math.log(2.35)*d)
            h=hits(m.get('hits',[]),tt)[0]
            return dict(x=(-.75+1.5*q)*(1-d)*o,y=(.7-1.3*q)*(1-d)*o,z=0,rx=(-24*o+10*q)*(1-d),ry=(22-40*q)*o*(1-d),rz=(-14+24*q)*o*(1-d),s=s*h['s'])
        for r in range(rows):
            for c_ in range(cols):
                pc=cover(other(0 if (c_,r)==mid else 1+(c_*3+r*5)%max(1,len(pics)-1)),cw/ch); p=plate(x=(c_-mid[0])*(cw+gap)+(0 if r%2 else 0),y=(r-mid[1])*(ch+gap)); Ms=[homography(p,cam(tt)) for tt in T3]
                P=Ms[1]@np.array([[-cw/2,cw/2,-cw/2,cw/2],[-ch/2,-ch/2,ch/2,ch/2],[1,1,1,1]]); 
                if (P[2]<.1).any(): continue
                X,Y=P[0]/P[2],P[1]/P[2]
                if X.min()>.6 or X.max()<-.6 or Y.min()>A*.6 or Y.max()<-A*.6: continue
                c,a=shot(pc,(cw/2,ch/2),Ms,tile=False,round_=.02,n=8,rgb=g['rgb']); base=over(c,a,base)
    elif st=='tunnel':                                                                # prints fly past; the last one is this picture and fills the screen
        base=back_drop(1.6,.34); K=m.get('count',9); L2=[]
        def zed(k,tt): f=soft(min(1,tt/(L*.86)))*.55+min(1,tt/(L*.86))*.45; return (k+1)*.95-f*(K*.95)
        for k in range(K):
            z=zed(k,t); last=k==K-1
            if z<-LENS+.12 and not last: continue
            a_=k*2.4+.6; pc=img if last else other(1+k); 
            def P(tt):
                zz=zed(k,tt); 
                if last: zz=max(0,zz); h=hits(m.get('hits',[]),tt)[0]; return add(plate(z=zz,rz=6*zz),dict(h))
                return plate(x=.52*math.cos(a_),y=.78*math.sin(a_),z=max(-LENS+.1,zz),ry=-26*math.cos(a_),rx=20*math.sin(a_),rz=9*math.sin(k*3.1))
            hf=size(img) if last else fit(pc,.8,.9); L2.append((z,pc,hf,[homography(P(tt)) for tt in T3],last))
        for z,pc,hf,Ms,last in sorted(L2,key=lambda q:-q[0]):
            fog=min(1,max(0,1.25-z/6.5))
            if last: cv=cover(pc,1/A); c,a=shot(cv,(.5,A/2),Ms,tile=False,shade=fog,rgb=g['rgb'])
            else: c,a=shot(pc,hf,Ms,tile=False,round_=.02,border=.012,shade=fog)
            base=over(c,a,base)
        if lv!='none' and t>L-Tl: c,a=shot(img,size(img),[homography(body(tt))@aim(img) for tt in T3]); base=over(c,a,base)
    elif st=='pile':                                                                  # a print slaps down on every beat
        base=back_drop(1.3,.6); hs=[h for h in m.get('hits',[]) if h['kind']=='drop'] or [dict(t=0)]
        cam=dict(plate(),rx=-10,rz=(-4+8*t/L),s=.95+.12*t/L)
        lastd=max([h['t'] for h in hs if h['t']<=t],default=0); q=math.exp(-(t-lastd-.13)*9)*(t-lastd>.13); cam['s']*=1+.05*q; e=body(t,False); cam['s']*=e['s']; cam['x']-=e['x']; cam['y']-=e['y']; cam['rz']+=e['rz']
        for k,h in enumerate(hs):
            if t<h['t']: break
            pc=other(k) if k<len(hs)-1 else other(k); hf=fit(pc,.72,.9); r=(hash1(k,1)-.5)*26; dx=(hash1(k,2)-.5)*.3; dy=(hash1(k,3)-.5)*.62
            def P(tt): q=min(1,max(0,(tt-h['t'])/.15)); z=-1.15*(1-q**1.6); return plate(x=dx*q,y=dy*q+(1-q)*.2,z=z,rz=r+(1-q)*(28 if k%2 else -28),rx=(1-q)*30)
            Ms=[homography(P(tt),cam) for tt in T3]; lift=1-min(1,(t-h['t'])/.15)
            _,a=shot(pc,(hf[0]+.03,hf[1]+.03),[np.array([[1,0,.02+.12*lift],[0,1,.03+.2*lift],[0,0,1]])@M for M in Ms],tile=False,round_=.01,n=6); a=cv2.GaussianBlur(a,(0,0),W*(.012+.05*lift))*(.55-.3*lift); base=over(base*0,a,base)
            hb=(hf[0]+.026,hf[1]+.026); c,a=shot(pc,hb,Ms,tile=False,round_=.008,border=.03); base=over(c,a,base)
    elif st=='slats':                                                                 # the picture falls in as strips, one after another
        prev=pics[sc['shots'][i-1]['pic']%len(pics)] if i else img; c,a=shot(prev,size(prev),[homography(plate(s=1.18))@aim(prev)]*3,n=1); base=c*(1-.6*soft(t/.4)); N=5
        for k in range(N):
            lag=k*.055 if en!='right' else (N-1-k)*.055
            def P(tt): q=out((tt-lag)/.5,6); return add(body(tt) if tt>L-Tl or q>=.9999 else add(hold(m.get('hold','push'),tt/L,tt,pw),hits(m.get('hits',[]),tt)[0]),plate(y=(1-q)*(2.1 if k%2 else -2.1)))
            if t<lag: continue
            c,a=shot(img,size(img),[homography(P(tt))@aim(img) for tt in T3],rgb=g['rgb']); x0,x1=k/N,(k+1)/N
            if t>=lag+.5: x0,x1=0,1
            mk=((CX+.5>=x0)&(CX+.5<x1)).astype(np.float32); base=over(c*mk[...,None],a*mk,base)
            if x1-x0==1: break
    elif st=='trio':                                                                  # three bands; each beat puts a picture in the next one
        hs=[h['t'] for h in m.get('hits',[]) if h['kind']=='drop'] or [0,beat,2*beat]; N=len(hs); gap=.012; pv=pics[sc['shots'][i-1]['pic']%len(pics)] if i else other(3); base=back_drop(1.3,.45,pv,sc['shots'][i-1]['pic']%len(pics) if i else (m['pic']+3)%len(pics))
        for k in range(N):
            if t<hs[k]: continue
            pc=other(k); hgt=A/N; cy=-A/2+hgt*(k+.5); cv=cover(pc,1/hgt)
            def P(tt): q=out((tt-hs[k])/.4,6); f=(tt-hs[k])/L; return q,1.06+.12*f
            q,s=P(t); sd=1 if k%2 else -1; Ms=[homography(plate(x=(1-P(tt)[0])*1.3*sd,s=P(tt)[1]*(1+.6*(1-P(tt)[0])))) for tt in T3]
            c,a=shot(cv,(.5,hgt/2),[np.array([[1,0,0],[0,1,cy],[0,0,1]])@M for M in Ms]); fl=math.exp(-(t-hs[k])*10)*.7; c=c*(1+fl)+a[...,None]*60*fl
            mk=((np.abs(CY-cy)<hgt/2-gap/2)).astype(np.float32); base=over(c*mk[...,None],a*mk,base)
        if t>L-Tl and lv!='none': e=swing(lv,inn((t-(L-Tl))/Tl),True); c,a=shot(base.clip(0,255),(.5,A/2),[homography(swing(lv,inn((tt-(L-Tl))/Tl),True)) for tt in T3]); base=c
    elif st=='depth':                                                                 # the person comes forward, the place falls back
        mk=sc['masks'][m['pic']%len(pics)]; hole=sc['holes'][m['pic']%len(pics)]
        def B(tt): f=tt/L; return add(body(tt),plate(x=-.075*(f-.5)*2*pw,s=1.02+.03*f))
        def F(tt): f=tt/L; return add(body(tt),plate(x=.075*(f-.5)*2*pw,s=1.03+.27*f*pw,y=.03*f,rz=(-1.5+3*f)*pw))
        c,a=shot(hole,size(img),[homography(B(tt))@aim(img) for tt in T3],rgb=g['rgb']); base=c
        c,_=shot(img,size(img),[homography(F(tt))@aim(img) for tt in T3],rgb=g['rgb']); mm,_=shot(np.dstack([mk]*3),size(img),[homography(F(tt))@aim(img) for tt in T3]); al=mm[...,0]/255; base=over(c*al[...,None],al,base)
    return base,g

def finish(c,g,sc,t):
    c=np.clip(c,0,400)
    if g['dust']>0:
        for i in range(18):
            q=(t*.09*(1+hash1(i,5))+hash1(i,1))%1; x=(hash1(i,2)+.12*math.sin(t*.7+i))*W; y=(1.1-1.2*q)*H; r=W*(.0011+.0022*hash1(i,3)); a=g['dust']*(.35+.65*abs(math.sin(t*1.6+i*2)))*min(1,q*6,(1-q)*6)
            y0,y1,x0,x1=int(y-6*r),int(y+6*r)+1,int(x-4*r),int(x+4*r)+1
            if y0<0 or x0<0 or y1>=H or x1>=W: continue
            yy,xx=np.mgrid[y0:y1,x0:x1]; c[y0:y1,x0:x1]+=(np.exp(-(((xx-x)/r)**2+((yy-y)/(r*1.6))**2)/2)*230*a)[...,None]
    if g['flip']: c=c[:,::-1]
    z=g.get('score')
    if z:                                                                             # the grade: mirror, blur, exposure, contrast, colour, haze
        if z['m']>.01: q=min(1,z['m']); c=c*(1-q)+c[:,::-1]*q
        if z['b']>.01: e=z['b']; c=cv2.GaussianBlur(cv2.blur(c.astype(np.float32),(1,max(1,int(H*.085*e)|1))),(0,0),max(.3,W*.011*e))
        y=c@np.array([.11,.59,.3],np.float32); y=y[...,None]; c=y+(c-y)*z['c']; c=((c/255*z['g']-.32)*z['k']+.32)*255; c=np.clip(c,0,255)
        tint=np.array([z['tb'],z['tg'],z['tr']]); q=z['d']
        if q>0: v=np.clip(((c@np.array([.11,.59,.3],np.float32))/255-.2)*1.7,0,1)[...,None]; hi=.22*tint/tint.max()+.74; du=255*(tint/tint.max()*(.13*(1-v)+1.5*v*(1-v))+hi*v*v); c=c*tint*(1-q)+du*q
        else: c=c*tint
        c=c*(1-z['w'])+(150+105*z['w'])*z['w']
    if g['bloom']>.01: e=min(1.3,g['bloom']); m=cv2.blur(c.astype(np.float32),(1,max(1,int(H*.075*e)|1))); c=cv2.GaussianBlur(m,(0,0),max(.3,W*.012*e))*(1+.45*e)
    if g['glow']>.01: s=cv2.resize(np.clip(c-90,0,255),(W//6,H//6),interpolation=cv2.INTER_AREA); s=cv2.GaussianBlur(s,(0,0),7); c=c+cv2.resize(s,(W,H))*1.5*min(1.2,g['glow'])
    if g['mono']>0: y=c@np.array([.11,.59,.3],np.float32); c=np.dstack([np.clip((y-128)*1.35+128,0,255)]*3)
    if g['red']>0: y=np.clip(((c@np.array([.11,.59,.3],np.float32))/255-.30)*3.2,0,1)[...,None]; c=c*(1-g['red'])+g['red']*255*(np.array([.03,0,.2])*(1-y)+np.array([.7,.72,1.])*y)
    if g['amber']>0: c=c*(1-g['amber'])+g['amber']*c*np.array([.2,.62,1.18])
    if g['cold']>0: c=c*(1-g['cold'])+g['cold']*c*np.array([1.3,.8,.5])
    if g['wash']>0: q=.62*g['wash']; c=c*(1-q)+190*q
    if g['level']<1: c=c*max(0,g['level'])
    if g['light']>.004: l=min(1.2,g['light']); c=c*(1+.8*l)+120*l*l
    if g['dark']>0: c=c*(1-.94*min(1,g['dark']))
    lk=sc.get('look'); c=np.clip(c,0,255)
    if lk and not (g.get('score') and (g['score']['c']<.6 or g['score']['d']>.3 or abs(g['score']['tr']-g['score']['tb'])>.2)):
        x=c/255; y=(x@np.array([.11,.59,.3],np.float32))[...,None]
        if lk=='vivid': x=y+(x-y)*1.28; x=x+(x-.5)*.14
        if lk=='teal': x=x+(x-.5)*.16; x=x+np.array([.05,0,-.045])*(1-y)*1.2+np.array([-.05,.005,.05])*y
        if lk=='warm': x=x*np.array([.9,1.0,1.07])+np.array([.0,.012,.025]); x=y+(x-y)*1.1
        if lk=='moody': x=x*.92+(x-.5)*.25; x=y+(x-y)*.82
        c=np.clip(x,0,1)*255
    r=np.hypot(CX*1.25,CY/A*1.25); c=c*(1-.38*np.clip((r-.38)/.5,0,1)**2)[...,None]
    return c
SC=None
def frame(n):
    t=n/FPS; at=0
    for i,m in enumerate(SC['shots']):
        L=m['beats']*SC['beat']
        if t<at+L-1e-6 or i==len(SC['shots'])-1: break
        at+=L
    c,g=stage(SC,i,t-at,L); c=finish(c,g,SC,t)
    for a,b,img in SC.get('words',[]):                                                # words come one at a time, on top of everything
        if a<=t<b: k=min(1,(t-a)/.07); al=img[...,3:]/255.*k*max(0,g['level']); c=c*(1-al)+img[...,:3]*al
    return c.astype(np.uint8)
def init(s): global SC; SC=s
def load(pics):
    out=[]
    for f in pics: i=cv2.imread(f) if isinstance(f,str) else f; k=1000/max(i.shape[:2]); out.append(cv2.resize(i,None,fx=k,fy=k,interpolation=cv2.INTER_CUBIC if k>1 else cv2.INTER_AREA))
    return out
def person(img):
    """Stands in for the phone's own person mask."""
    s=cv2.resize(img,None,fx=.25,fy=.25); h,w=s.shape[:2]; m=np.zeros((h,w),np.uint8); cv2.grabCut(s,m,(int(w*.14),int(h*.04),int(w*.74),int(h*.95)),np.zeros((1,65)),np.zeros((1,65)),6,cv2.GC_INIT_WITH_RECT)
    a=((m==1)|(m==3)).astype(np.uint8)*255; a=cv2.morphologyEx(a,cv2.MORPH_CLOSE,np.ones((7,7))); a=cv2.GaussianBlur(cv2.resize(a,(img.shape[1],img.shape[0]),interpolation=cv2.INTER_CUBIC),(0,0),3); return a
def hole(img,mask):
    m=cv2.dilate(mask,np.ones((25,25)))/255.; k=1-m; num,den=img*0.,k*0.
    x=img*k[...,None]; 
    for s in (6,18,50,120):
        n_=cv2.GaussianBlur(x,(0,0),s); d=cv2.GaussianBlur(k,(0,0),s); w=np.exp(-s/40)+.02; num+=n_*w; den+=d*w
    f=num/np.maximum(den,1e-4)[...,None]; return (img*k[...,None]+f*m[...,None]).clip(0,255).astype(np.uint8)
def video(sc,path,music=None,at=0):
    if any(s.get('stage')=='depth' for s in sc['shots']): sc['masks']=[person(p) for p in sc['pics']]; sc['holes']=[hole(p,m) for p,m in zip(sc['pics'],sc['masks'])]
    T=sum(s['beats'] for s in sc['shots'])*sc['beat']; N=int(round(T*FPS))
    cmd=['ffmpeg','-y','-loglevel','error','-f','rawvideo','-pix_fmt','bgr24','-s',f'{W}x{H}','-r',str(FPS),'-i','-']+(['-ss',str(at),'-i',music,'-map','0:v','-map','1:a','-c:a','aac','-af',f'afade=t=out:st={T-.7}:d=0.7','-shortest'] if music else [])+['-c:v','libx264','-crf','19','-pix_fmt','yuv420p','-movflags','+faststart',path]
    p=subprocess.Popen(cmd,stdin=subprocess.PIPE)
    with Pool(2,init,(sc,)) as po:
        for f in po.imap(frame,range(N),chunksize=4): p.stdin.write(f.tobytes())
    p.stdin.close(); p.wait(); return N
def sheet(sc,times,path,cols=8):
    init(sc); fr=[]
    if any(s.get('stage')=='depth' for s in sc['shots']) and 'masks' not in sc: sc['masks']=[person(p) for p in sc['pics']]; sc['holes']=[hole(p,m) for p,m in zip(sc['pics'],sc['masks'])]
    for t in times: f=cv2.resize(frame(int(round(t*FPS))),(180,320),interpolation=cv2.INTER_AREA); cv2.putText(f,f'{t:.2f}',(4,14),0,.42,(0,255,255),1); fr.append(f)
    while len(fr)%cols: fr.append(fr[0]*0)
    cv2.imwrite(path,np.vstack([np.hstack(fr[i:i+cols]) for i in range(0,len(fr),cols)]))
