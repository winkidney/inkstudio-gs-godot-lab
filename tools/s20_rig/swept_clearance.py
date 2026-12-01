"""Continuous, conservative CCD for the final piecewise linear CAD cage motion.

A fixed separating axis established with positive clearance at both endpoints
separates every affine vertex in between. Broad-phase endpoint swept AABBs
follow the same rule. A triangle pair that cannot be certified at this scale is
returned as a failure, never treated as a clear segment.
"""
import numpy as np
from numba import njit

import geometry_checks as c
import rig as g

GAP = 2.0e-6
DEPTH = 11
TUBE = c.IX[g.SHOULDER_ID]
JAW = c.IX['P03-002']
HEAD = np.array([x in g.HEAD for x in c.IDS], dtype=np.bool_)
SADDLES = np.array([g.ATTACHED.get(x, -1) for x in c.IDS], dtype=np.int32)
STANCE = c.soup(g.DYN, g.VERTS)
SOCKET_RING = np.full(len(c.IDS),25)
for p in ['P03-001','P03-002','P03-010','P03-018']:
    SOCKET_RING[c.IX[p]] = 20 if p in ['P03-001','P03-002'] else 19
JAW_SEAM = np.array([p in ('P03-001','P03-009','P03-017') for p in c.IDS])
TRIANGLES = np.concatenate([np.asarray(g.FACES[k], dtype=np.int32)+sum(len(g.VERTS[p]) for p in g.DYN[:i])
                            for i,k in enumerate(g.DYN)])
FIXED = c.FRAME_FIXED[0]
FIXED_ACC = c.ACC_FIXED
DYNAMIC_TUBE_FACET = np.min(STANCE[3]//16,axis=1)
PART_LOCAL = STANCE[2]

@njit(cache=True)
def _interval(T, n):
    a,b,d = c.dot(n,T[0]),c.dot(n,T[1]),c.dot(n,T[2])
    return min(a,b,d),max(a,b,d)

@njit(cache=True)
def _certifies(a0,b0,a1,b1,n):
    epsilon=GAP*np.sqrt(c.dot(n,n))
    if epsilon<1.e-13:
        return False
    am0,ax0=_interval(a0,n)
    bm0,bx0=_interval(b0,n)
    if ax0+epsilon<bm0:
        am1,ax1=_interval(a1,n)
        bm1,bx1=_interval(b1,n)
        return ax1+epsilon<bm1
    if bx0+epsilon<am0:
        am1,ax1=_interval(a1,n)
        bm1,bx1=_interval(b1,n)
        return bx1+epsilon<am1
    return False

@njit(cache=True)
def _midpoint_axes(a0,b0,a1,b1,am,bm):
    ea=(am[1]-am[0],am[2]-am[1],am[0]-am[2])
    eb=(bm[1]-bm[0],bm[2]-bm[1],bm[0]-bm[2])
    na=c.cross(ea[0],ea[1])
    nb=c.cross(eb[0],eb[1])
    if _certifies(a0,b0,a1,b1,na) or _certifies(a0,b0,a1,b1,nb):
        return True
    for i in range(3):
        for j in range(3):
            if _certifies(a0,b0,a1,b1,c.cross(ea[i],eb[j])):
                return True
        if _certifies(a0,b0,a1,b1,c.cross(na,ea[i])) or _certifies(a0,b0,a1,b1,c.cross(nb,eb[i])):
            return True
    return False

@njit(cache=True)
def _clear(a0,b0,a1,b1,depth):
    am=(a0+a1)*.5
    bm=(b0+b1)*.5
    if _midpoint_axes(a0,b0,a1,b1,am,bm):
        return True
    # A true midpoint collision is a failure for these two endpoints. The
    # higher-level fitter can replace their bad chord with authored poses.
    if depth<=0 or c.tri_meets(am,bm):
        return False
    return _clear(a0,b0,am,bm,depth-1) and _clear(am,bm,a1,b1,depth-1)

@njit(cache=True)
def _overlap(alo,ahi,blo,bhi):
    for k in range(3):
        if ahi[k]+GAP<blo[k] or bhi[k]+GAP<alo[k]:
            return False
    return True

@njit(cache=True)
def _allow(part_a, part_b, ids_a, ids_b, ra, rb):
    # Adjacent triangles share actual topology, so contact at a common mesh
    # vertex is expected. Rigid sub-assemblies retain the approved CAD seams.
    if part_a==part_b:
        if part_a!=TUBE:
            return True
        for a in ids_a:
            for b in ids_b:
                if a==b:
                    return True
        return False
    if part_a==TUBE:
        if SADDLES[part_b]>=0:
            return SADDLES[part_b]-1 <= ra <= SADDLES[part_b]+1
        if HEAD[part_b]:
            return ra >= SOCKET_RING[part_b]
    if part_b==TUBE:
        if SADDLES[part_a]>=0:
            return SADDLES[part_a]-1 <= rb <= SADDLES[part_a]+1
        if HEAD[part_a]:
            return rb >= SOCKET_RING[part_a]
    if HEAD[part_a] and HEAD[part_b]:
        if part_a==JAW:
            return JAW_SEAM[part_b]
        if part_b==JAW:
            return JAW_SEAM[part_a]
        return True
    return False

@njit(cache=True)
def _scan(A0,A1,B0,B1,pA,iA,rA,pB,iB,rB,bounds,links,leaf,lo,hi,internal,depth):
    out=np.full((8,2),-1,dtype=np.int32)
    count=0
    pairs=0
    stack=np.empty(128,dtype=np.int32)
    for i in range(len(A0)):
        if not internal and pA[i]==TUBE and np.max(iA[i]//16)<=g.ANCHOR:
            # Exact frozen part of the thorax carries original limb seams.
            continue
        a0,a1=A0[i],A1[i]
        alo0=np.minimum(np.minimum(a0[0],a0[1]),a0[2])
        alo1=np.minimum(np.minimum(a1[0],a1[1]),a1[2])
        ahi0=np.maximum(np.maximum(a0[0],a0[1]),a0[2])
        ahi1=np.maximum(np.maximum(a1[0],a1[1]),a1[2])
        alo=np.minimum(alo0,alo1)
        ahi=np.maximum(ahi0,ahi1)
        stack[0]=0
        k=1
        while k:
            k-=1; box=stack[k]
            if not _overlap(alo,ahi,bounds[box,:3],bounds[box,3:]):
                continue
            x,y,typ=links[box]
            if typ==1:
                stack[k]=x;stack[k+1]=y;k+=2
                continue
            for jj in range(x,y):
                j=leaf[jj]
                if internal:
                    if i>=j or _allow(pA[i],pB[j],iA[i],iB[j],rA[i],rB[j]):
                        continue
                if not _overlap(alo,ahi,lo[j],hi[j]):
                    continue
                pairs+=1
                if not _clear(a0,B0[j],a1,B1[j],depth):
                    out[count,0]=i
                    out[count,1]=j
                    count+=1
                    if count>=len(out):
                        return out,pairs
    return out[:count],pairs

def scan(t0,t1):
    labels=STANCE[1]
    verts=STANCE[3]
    rings=DYNAMIC_TUBE_FACET
    T0,T1=t0[TRIANGLES],t1[TRIANGLES]
    # All the moving and fixed triangles use the same source CAD facet indices.
    sta=c.FRAME_FIXED
    outside,outer_n=_scan(T0,T1,FIXED,FIXED,labels,verts,rings,sta[1],sta[3],sta[2],*FIXED_ACC,False,DEPTH)
    if len(outside):
        return [('fixed',c.IDS[labels[a]],int(PART_LOCAL[a]),c.IDS[sta[1][b]],int(sta[2][b])) for a,b in outside],outer_n
    internal,inner_n=_scan(T0,T1,T0,T1,labels,verts,rings,labels,verts,rings,*c.accelerator(np.hstack([T0,T1])),True,DEPTH)
    return [('rig',c.IDS[labels[a]],int(PART_LOCAL[a]),c.IDS[labels[b]],int(PART_LOCAL[b])) for a,b in internal],outer_n+inner_n
