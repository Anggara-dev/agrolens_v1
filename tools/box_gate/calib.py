import json, os, sys, glob, random
import numpy as np
from PIL import Image
sys.path.insert(0,'/home/claude/stage6'); import refine_ref as F
G=52; S=416
def grid(im):
    a=np.asarray(im.convert('RGB').resize((S,S), Image.Resampling.BOX)).astype(np.float64)
    c=a.reshape(G,S//G,G,S//G,3).mean(axis=(1,3))
    r,g,b=c[...,0],c[...,1],c[...,2]
    mx=c.max(-1); mn=c.min(-1); d=mx-mn
    ok=(mx>=46)&(d>0)&(d/np.maximum(mx,1e-9)>0.25)
    h=np.zeros_like(mx); dd=np.where(d==0,1,d)
    hr=60*(((g-b)/dd)%6); hg=60*((b-r)/dd+2); hb=60*((r-g)/dd+4)
    h=np.where(mx==r,hr,np.where(mx==g,hg,hb))
    return (ok&(h>=28)&(h<=170)).astype(np.uint8)
def region_ratio(gr,box,expand=1.5,minfrac=0.25):
    x1,y1,x2,y2=box; cx,cy=(x1+x2)/2,(y1+y2)/2
    w=max((x2-x1)*expand,minfrac); h=max((y2-y1)*expand,minfrac)
    ax1,ax2=max(0,cx-w/2),min(1,cx+w/2); ay1,ay2=max(0,cy-h/2),min(1,cy+h/2)
    i1,i2=int(ax1*G),max(int(ax1*G)+1,int(np.ceil(ax2*G))); j1,j2=int(ay1*G),max(int(ay1*G)+1,int(np.ceil(ay2*G)))
    sub=gr[j1:j2,i1:i2]; return sub.mean()
