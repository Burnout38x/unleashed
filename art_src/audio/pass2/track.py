"""Pitch tracker for engine recordings: harmonic sum over candidate firing
frequencies, then the smoothest path through them (Viterbi), so the track does not
jump between harmonics. Returns (time, hz, dB) per hop."""
import sys, numpy as np, soundfile as sf
def scores(x, sr, hop, win, lo, hi, nc=240):
    w=int(sr*win); h=int(sr*hop); N=1<<int(np.ceil(np.log2(w*4)))
    cands=np.exp(np.linspace(np.log(lo),np.log(hi),nc)); bin_=sr/N
    I=np.round(np.outer(cands,np.arange(1,9))/bin_).astype(int)
    J=np.round(np.outer(cands,np.arange(1,8)+0.5)/bin_).astype(int)
    V=[]; T=[]; R=[]
    for i in range(0,len(x)-w,h):
        seg=x[i:i+w]; S=np.abs(np.fft.rfft(seg*np.hanning(w),N)); S=np.log1p(S/(S.max()+1e-9)*100)
        v=S[I].sum(1)/np.sqrt(8)-0.6*S[J].sum(1)/np.sqrt(7)
        V.append((v-v.mean())/(v.std()+1e-9)); T.append(i/sr+win/2)
        R.append(20*np.log10(np.sqrt((seg**2).mean())+1e-9))
    return np.array(V), np.array(T), np.array(R), cands
def track(x, sr, hop=0.05, win=0.2, lo=20, hi=420, jump=1.5):
    V,T,R,c=scores(x,sr,hop,win,lo,hi)
    nc=len(c); step=np.log(c[1]/c[0])
    d=np.abs(np.arange(nc)[:,None]-np.arange(nc)[None,:])*step/np.log(2**(1/12))  # semitones
    P=-jump*(d/ (12*hop/0.1))**2  # cost: squared semitones scaled by hop
    acc=V[0].copy(); back=[]
    for t in range(1,len(V)):
        m=acc[None,:]+P  # [to, from]
        b=np.argmax(m,1); back.append(b); acc=m[np.arange(nc),b]+V[t]
    k=int(np.argmax(acc)); path=[k]
    for b in reversed(back):
        k=int(b[k]); path.append(k)
    path=path[::-1]
    return [(float(T[i]),float(c[path[i]]),float(R[i])) for i in range(len(T))]
if __name__=="__main__":
    a=sys.argv[1:]; p=a[0]; t0=float(a[1]) if len(a)>1 else 0; t1=float(a[2]) if len(a)>2 else 1e9
    lo=float(a[3]) if len(a)>3 else 20; hi=float(a[4]) if len(a)>4 else 420
    d,sr=sf.read(p,always_2d=True); x=d.mean(1)[int(t0*sr):int(min(t1,len(d)/sr)*sr)]
    t=track(x,sr,lo=lo,hi=hi)
    print("==",p.split('/')[-1][:45])
    print(" ".join("%.1f:%d/%d"%(t0+a_,b,c) for a_,b,c in t[::4]))
