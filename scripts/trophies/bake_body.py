# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
# Copyright Abdeen Industries.
"""Shapes the athlete from the CC0 body of MakeHuman and saves it with its skeleton in body.npz.

Needs the core assets of MakeHuman: base.obj, the targets named below, rig.mixamo.json and weights.mixamo.json in one folder.

    python bake_body.py path/to/that/folder
"""
import json
import sys
from figure import *

root = Path(sys.argv[1])


def subdivision(f, n):
    """Catmull-Clark, once, as a matrix for the points and the new faces."""
    a, b = f.ravel(), np.roll(f, -1, 1).ravel()
    edges, inv = np.unique(np.sort(np.c_[a, b], axis=1), axis=0, return_inverse=True)
    inv = inv.ravel()
    m = len(f)
    q = np.repeat(np.arange(m), 4)

    def avg(i, j, shape):
        M = sparse.csr_matrix((np.ones(len(i)), (i, j)), shape=shape)
        return sparse.diags(1 / np.maximum(1, np.asarray(M.sum(1)).ravel())) @ M

    F = avg(q, a, (m, n))
    mid = avg(np.repeat(np.arange(len(edges)), 2), edges.ravel(), (len(edges), n))
    E = (mid + avg(inv, q, (len(edges), m)) @ F) * .5
    r = 1 / np.maximum(1, np.bincount(a, minlength=n))
    P = sparse.diags(1 - 3 * r) + sparse.diags(r) @ (avg(a, q, (n, m)) @ F + 2 * avg(a, inv, (n, len(edges))) @ mid)
    return sparse.vstack([P, F, E]).tocsr(), np.c_[a, n + m + inv, n + q, n + m + np.roll(inv.reshape(-1, 4), 1, 1).ravel()]


def build(amounts):
    v=[];f=[];cubes={}
    for l in open(root/'base.obj'):
        if l.startswith('v '): v.append(list(map(float,l.split()[1:])))
        if l.startswith('g '): group=l.split()[1]
        if l.startswith('f ') and group=='body': f.append([int(x.split('/')[0])-1 for x in l.split()[1:]])
        if l.startswith('f ') and group.startswith('joint-'): cubes.setdefault(group,set()).update(int(x.split('/')[0])-1 for x in l.split()[1:])
    v=np.array(v); f=np.array(f)
    for key,w in amounts.items():
        d=np.loadtxt(root/(key+'.target.gz')); v[d[:,0].astype(int)]+=d[:,1:]*w
    n=f.max()+1
    v[:,1]-=v[:n,1].min()
    bones=json.load(open(root/'rig.mixamo.json'))['bones']; wt=json.load(open(root/'weights.mixamo.json'))['weights']
    names=[];joints=[];wi=[];wj=[];ww=[]
    for k,b in bones.items():
        names.append(k.split(':')[1])
        joints.append([v[b[t].get('vertex_indices',list(cubes.get(b[t].get('cube_name'),[])))].mean(0) for t in ('head','tail')])
        for i,val in wt.get(k,[]):
            if i<n: wi.append(i);wj.append(len(names)-1);ww.append(val)
    W=np.zeros((n,len(names))); W[wi,wj]=ww
    # Hands a little larger than life, so that they can be read in a small picture
    joints=np.array(joints)
    for side in ('Left','Right'):
        c=joints[names.index(side+'Hand')][0].copy(); k=[i for i,m in enumerate(names) if m.startswith(side+'Hand')]
        v[:n]+=np.minimum(1,W[:,k].sum(1))[:,None]*.16*(v[:n]-c)
        for i in k: joints[i]=c+1.16*(joints[i]-c)
    S,q=subdivision(f,n)
    v=carve(S@v[:n],q); W=S@W
    v,cloth=dress(v,q,W[:,[i for i,m in enumerate(names) if 'Arm' in m or 'Hand' in m]].sum(1))
    wi,wj=np.nonzero(W>1e-4)
    return dict(cloth=cloth.astype('f4'),v=v.astype('f4'),f=q.astype('i4'),names=np.array(names),joints=np.array(joints,'f4'),wi=wi.astype('i4'),wj=wj.astype('i2'),ww=W[wi,wj].astype('f4'))

def normals(v,q):
    nr=np.zeros_like(v); d=np.cross(v[q[:,2]]-v[q[:,0]],v[q[:,3]]-v[q[:,1]])
    for k in range(4): np.add.at(nr,q[:,k],d)
    return unit(nr)

def dress(v,q,arm):
    """Plain shorts: smooth, with an edge at the waist and at the thighs."""
    x,y,z=v.T; a=abs(x)
    hem=7.35-.10*(a-1.1); waist=10.12+.10*z*0
    inside=np.minimum(y-hem,waist-y); inside=np.where(arm>.3,-1,inside)
    i=q.ravel(); j=np.roll(q,1,1).ravel()
    A=sparse.csr_matrix((np.ones(len(i)),(i,j)),shape=(len(v),)*2); A=((A+A.T)>0).astype(float)
    A=sparse.diags(1/np.asarray(A.sum(1)).ravel())@A
    calm=step(-.05,.35,inside)[:,None]
    p=v.copy()
    for _ in range(90):                       # smooth without getting thinner
        p+=.60*calm*(A@p-p); p-=.62*calm*(A@p-p)
    for _ in range(12): p+=.5*calm*(A@p-p)
    p+=(.11*step(0,.5,inside)+.10*step(-.04,.05,inside))[:,None]*normals(p,q)
    # No gap between the thighs at the top
    gap=step(.50,.12,abs(p[:,0]))*step(7.7,8.0,y)*step(9.2,8.8,y)*(arm<.1)
    p[:,0]*=1-.85*gap
    return p,step(-.25,.1,inside)

def carve(v,q):
    """Muscles with clear borders, cut into the resting body."""
    nr=np.zeros_like(v); d=np.cross(v[q[:,2]]-v[q[:,0]],v[q[:,3]]-v[q[:,1]])
    for k in range(4): np.add.at(nr,q[:,k],d)
    nr=unit(nr); x,y,z=v.T; a=abs(x); s=np.sign(x)
    front=step(.05,.45,nr[:,2]); back=step(-.05,-.4,nr[:,2]); trunk=step(2.35,2.0,a+.0*y)*(y>8.5)
    push=np.zeros(len(v))
    # Chest
    low=12.62+.20*(a-.85)**2+.10*step(1.4,2.1,a)
    push+=.25*front*trunk*step(-.03,.24,y-low)*step(14.55,13.3,y)*step(.03,.24,a)*step(2.2,1.7,a)
    push-=.07*front*trunk*np.exp(-((y-low+.07)/.09)**2)*step(1.75,1.3,a)
    # Abdomen: three rows of two, and the long pair below them
    rows=[12.42,11.76,11.10,10.42,9.05]
    for hi,lo in zip(rows,rows[1:]):
        c=(hi+lo)/2+.05; h=(hi-lo)/2-.045; w=.335 if lo>10 else .335*step(8.9,10.2,y)+.02
        u=(a-.40)/np.maximum(w,.05); t=(y-c-.06*a)/h
        r=(abs(u)**3.2+abs(t)**3.2)**(1/3.2)
        push+=.115*front*trunk*np.sqrt(np.clip(1-r**2.2,0,1))
    push-=.05*front*trunk*np.exp(-(a/.06)**2)*step(9.3,9.9,y)*step(14.2,13.6,y)
    push-=.05*front*trunk*np.exp(-((a-.83-.07*(y-11.2))/.07)**2)*step(9.6,10.2,y)*step(12.5,12.0,y)
    # Ribs under the arms
    for k in range(3):
        c=12.35-.42*k+.0*a; t=y-c-.42*(a-1.45)
        push+=.06*front*np.exp(-(t/.13)**2)*np.exp(-((a-1.42+.05*k)/.22)**2)
    # Back: the spine, the columns beside it, the shoulder blades, the lats and the trapezius
    push-=.10*back*trunk*np.exp(-(a/.085)**2)*step(9.6,10.3,y)*step(14.6,14.0,y)
    push+=.13*back*trunk*np.exp(-((a-.36)/.20)**2)*step(9.6,10.4,y)*step(12.6,11.6,y)
    edge=.16+.62*step(11.4,14.2,y)
    push+=.12*back*trunk*step(edge+.05,edge-.16,a)*step(11.3,11.9,y)*step(15.0,14.3,y)*step(.05,.2,a)
    blade=np.hypot((a-1.28)/.55,(y-13.45-.25*(a-1.28))/.42)
    push+=.13*back*trunk*np.sqrt(np.clip(1-blade**2.4,0,1))
    lat=.50+.80*step(10.7,12.9,y)*0
    under=y-(12.72-.35*(a-.8))
    push+=.14*back*trunk*step(.04,-.18,under)*step(.42+.0*a,.70,a-.55*step(11.9,10.6,y)*0)*step(10.5,11.5,y+.55*(a-.6))
    return v+push[:,None]*nr

A={'caucasian-male-young':1,'universal-male-young-maxmuscle-averageweight':1.15,'male-young-maxmuscle-averageweight-idealproportions':.7,
   'torso-muscle-pectoral-incr':1.0,'torso-muscle-dorsi-incr':1.0,'stomach-tone-incr':1.2}
for s in 'lr':
    for m,a in dict(upperarm=1.1,lowerarm=.8,upperleg=.9,lowerleg=.8).items(): A[f'{s}-{m}-muscle-incr']=a
    A[f'{s}-upperarm-shoulder-muscle-incr']=1.0
np.savez_compressed(Path(__file__).parent/'body.npz',**build(A))
