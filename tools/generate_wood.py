"""Uygulamanın ahşap dokularını üretir (zemin ve dolap kapağı, açık/koyu).

Dokular fotoğraf değildir: ağacın büyüme halkaları, lifleri ve gözenekleri
matematikle modellenir, bu yüzden telif sorunu yoktur.

Kullanım (depo kökünde): python tools/generate_wood.py
Gerekenler: numpy, scipy, pillow
"""
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, zoom
W,H=1080,2400
OUT=Path(__file__).resolve().parent.parent/'mobile'/'assets'/'wood'
def noise(r,sx,sy,w=W,h=H):
    a=r.standard_normal((max(4,int(h/sy)+4),max(4,int(w/sx)+4))).astype('f4')
    a=zoom(a,(h/(a.shape[0]-3),w/(a.shape[1]-3)),order=3)[:h,:w]; return a
def plank(seed,w,kind):
    r=np.random.default_rng(seed); y=np.arange(H,dtype='f4')[:,None]; x=np.arange(w,dtype='f4')[None,:]
    # gövde kesiti: tahtanın ekseni ağacın merkezine hafif eğik -> "katedral" damarlar
    cx=w*(r.uniform(.3,.7) if kind else r.uniform(-.9,-.4)); 
    lx=noise(r,w*.9,520,w)*w*.055+noise(r,60,260,w)*3.0
    y0=r.uniform(-.2,1.2)*H; z=(y-y0)*r.uniform(.045,.07)+noise(r,w,420,w)*9+22
    rad=np.sqrt(((x-cx+lx)*.55)**2+z**2)
    t=rad/r.uniform(8.5,12.5)+noise(r,w,900,w)*.5
    t=t+.25*np.sin(t*.7); f=t-np.floor(t)
    late=np.where(f<.80,(f/.80)**2.6,1-(f-.80)/.20)           # yaz odunu: yavaş koyulaşır, birden açılır
    amp=.65+.35*np.tanh(noise(r,w*.6,500,w))
    fib=noise(r,1.6,70,w)*.5+noise(r,3.5,190,w)*.5             # lifler
    p=noise(r,1.5,16,w); pores=np.clip(p-1.35,0,1)*(.5+late)   # gözenekler
    tone=noise(r,w*.8,700,w)*.10+r.uniform(-.16,.16)
    return late*amp*.62+fib*.10+pores*.55+tone
def board(seed,n,gap=True):
    out=np.zeros((H,W),'f4'); e=np.linspace(0,W,n+1).astype(int); g=np.zeros((H,W),'f4')
    for i in range(n):
        w=e[i+1]-e[i]; out[:,e[i]:e[i+1]]=plank(seed+i*7,w,(i+seed)%2)
        if gap and i: 
            g[:,e[i]-2:e[i]+2]=1.; 
    return gaussian_filter(out,(.6,.45)),gaussian_filter(g,(0,.8)),np.roll(gaussian_filter(g,(0,1.2)),4,1)
def paint(v,g,hl,base,dark,light,k,kg,name):
    base,dark,light=(np.array([int(c[i:i+2],16) for i in(0,2,4)],'f4') for c in(base,dark,light))
    v=(v-v.mean())*k; d=np.clip(v,0,1)[...,None]; l=np.clip(-v,0,1)[...,None]
    im=base*(1-d-l)+dark*d+light*l
    im=im*(1-g[...,None]*kg)+dark*g[...,None]*kg; im+= (light-im)*hl[...,None]*kg*.35
    im+=np.random.default_rng(1).normal(0,.6,im.shape[:2])[...,None]
    Image.fromarray(np.clip(im,0,255).astype('uint8')).save(OUT/name,quality=88)
if __name__=='__main__':
    b=board(11,4)
    paint(*b,'EBDDD5','BE9584','F9F0EA',.62,.55,'background_light.jpg')
    paint(*b,'291B16','0D0705','5A3D30',.95,.75,'background_dark.jpg')
    d=board(41,3)
    paint(*d,'BB8C77','713F33','DDB7A2',1.0,.5,'door_light.jpg')
    paint(*d,'5A382A','22100A','86593F',1.0,.6,'door_dark.jpg')
