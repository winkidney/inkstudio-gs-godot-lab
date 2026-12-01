"""Broad phase BVH and triangle SAT on original CAD topology."""
from collections import Counter
import numpy as np
from numba import njit
import rig as g

IDS=list(g.PARTS)
IX={x:i for i,x in enumerate(IDS)}
EPS=2e-8

@njit(cache=True)
def cross(a,b):
    return np.array([a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]])

@njit(cache=True)
def dot(a,b):
    return a[0]*b[0]+a[1]*b[1]+a[2]*b[2]

@njit(cache=True)
def separated(a,b,n):
    epsilon=EPS*np.sqrt(dot(n,n))
    if epsilon<1.e-15:
        return False
    k0,k1,k2=dot(a[0],n),dot(a[1],n),dot(a[2],n)
    l0,l1,l2=dot(b[0],n),dot(b[1],n),dot(b[2],n)
    return max(k0,k1,k2)+epsilon<min(l0,l1,l2) or max(l0,l1,l2)+epsilon<min(k0,k1,k2)

@njit(cache=True)
def tri_meets(a,b):
    ea=(a[1]-a[0],a[2]-a[1],a[0]-a[2])
    eb=(b[1]-b[0],b[2]-b[1],b[0]-b[2])
    na=cross(ea[0],ea[1]); nb=cross(eb[0],eb[1])
    if separated(a,b,na) or separated(a,b,nb):
        return False
    for i in range(3):
        for j in range(3):
            if separated(a,b,cross(ea[i],eb[j])):
                return False
    # For parallel, overlapping planes the standard edge cross products
    # are perpendicular to both triangles and do not separate their 2D footprints.
    n=cross(na,nb)
    if dot(n,n)<1.e-15*dot(na,na)*dot(nb,nb):
        for i in range(3):
            if separated(a,b,cross(na,ea[i])) or separated(a,b,cross(nb,eb[i])):
                return False
    return True

def soup(parts,verts):
    tris=[]; labels=[]; rows=[]; indices=[]
    for k in parts:
        fi=g.FACES[k]
        T=verts[k][fi]
        tris.extend(T);labels.extend([IX[k]]*len(fi));rows.extend(range(len(fi)));indices.extend(fi)
    return (np.asarray(tris,dtype=float),np.array(labels,dtype=np.int32),np.array(rows,dtype=np.int32),np.array(indices,dtype=np.int32))

def accelerator(t):
    node_bounds=[];links=[];flatten=[]
    lo=t.min(1);hi=t.max(1)
    def add(indices):
        i=len(links)
        bound=np.r_[lo[indices].min(0),hi[indices].max(0)]
        node_bounds.append(bound);links.append(None)
        if len(indices)<=7:
            a=len(flatten);flatten.extend(indices)
            links[i]=[a,len(flatten),-1]
        else:
            dim=np.argmax(bound[3:]-bound[:3])
            order=indices[np.argsort(lo[indices,dim]+hi[indices,dim],kind='stable')]
            m=len(order)//2
            a,b=add(order[:m]),add(order[m:])
            links[i]=[a,b,1]
        return i
    if len(t)==0: raise ValueError("empty soup")
    add(np.arange(len(t)))
    return np.asarray(node_bounds),np.asarray(links,dtype=np.int32),np.asarray(flatten,dtype=np.int32),lo,hi

@njit(cache=True)
def overlap(alo,ahi,blo,bhi):
    for axis in range(3):
        if ahi[axis]+EPS<blo[axis] or alo[axis]-EPS>bhi[axis]:
            return False
    return True

@njit(cache=True)
def many_pairs(A,partA,indicesA,B,partB,indicesB,D,L,leaf,los,his,skip_adjacent,ngroups):
    out=np.zeros((ngroups,ngroups),dtype=np.int32)
    pair_list=np.empty((len(A)*30+1,2),dtype=np.int32)
    cursor=0
    stack=np.empty(128,dtype=np.int32)
    for i,tri in enumerate(A):
        alo=np.minimum(np.minimum(tri[0],tri[1]),tri[2])
        ahi=np.maximum(np.maximum(tri[0],tri[1]),tri[2])
        stack[0]=0
        k=1
        while k:
            k-=1; box=stack[k]
            if not overlap(alo,ahi,D[box,:3],D[box,3:]):
                continue
            x,y,typ=L[box]
            if typ==1:
                stack[k]=x;stack[k+1]=y;k+=2;continue
            for jj in range(x,y):
                j=leaf[jj]
                if skip_adjacent and partA[i]==partB[j]:
                    if i>=j:continue
                    shared=False
                    for aa in indicesA[i]:
                        for bb in indicesB[j]:
                            if aa==bb:shared=True
                    if shared:continue
                if overlap(alo,ahi,los[j],his[j]) and tri_meets(tri,B[j]):
                    out[partA[i],partB[j]]+=1
                    if cursor<len(pair_list):
                        pair_list[cursor,0]=i;pair_list[cursor,1]=j;cursor+=1
    return out,pair_list[:cursor]

FRAME_FIXED=soup(g.FIXED,g.VERTS)
ACC_FIXED=accelerator(FRAME_FIXED[0])

def pairs(A,B,acc=None,skip=False):
    Ta,pa,ra,ia=A
    Tb,pb,rb,ib=B
    acc=acc if acc is not None else accelerator(Tb)
    summary,detail=many_pairs(Ta,pa,ia,Tb,pb,ib,*acc,skip,len(IDS))
    return summary,detail

def isolate(A,mask):
    return tuple(x[mask] for x in A)

def format_pairs(t):
    return {f'{IDS[a]} / {IDS[b]}':int(t[a,b]) for a,b in np.argwhere(t)}

def scan_pose(t,d):
    handles=soup(g.DYN,d)
    a,b=pairs(handles,FRAME_FIXED,ACC_FIXED)
    head=isolate(handles,np.isin(handles[1],[IX[x] for x in g.HEAD]))
    neck=isolate(handles,~np.isin(handles[1],[IX[x] for x in g.HEAD]))
    s1,raw=pairs(head,neck)
    # Neck ring/face spatial coordinate for diagnosing proximity to the socket.
    detail={}
    for i,j in raw:
        key=f'{IDS[head[1][i]]} / {IDS[neck[1][j]]}'
        k=neck[3][j]//16 if neck[1][j]==IX[g.SHOULDER_ID] else np.array([g.ATTACHED[IDS[neck[1][j]]]])
        detail.setdefault(key,[]).append(int(np.min(k)))
    tube=isolate(handles,handles[1]==IX[g.SHOULDER_ID])
    _,selftouch=pairs(tube,tube,skip=True)
    # Ignore none of the disjoint original ring faces for this self-fold check.
    frozen_neck=handles[1]==IX[g.SHOULDER_ID]
    settled=np.all(handles[3]//16<=g.ANCHOR,axis=1)&frozen_neck
    exclude=frozenset((int(i),int(j)) for i,j in b if settled[i])
    new_dynamic=Counter(f'{IDS[handles[1][i]]} / {IDS[FRAME_FIXED[1][j]]}' for i,j in b if (int(i),int(j)) not in exclude)
    return {'t':round(float(t),5),'fixed_all':format_pairs(a),'moved_to_fixed':dict(new_dynamic),
            'head_to_neck':{k:[len(v),min(v),max(v)] for k,v in detail.items()},
            'tube_self_hits':int(len(selftouch))}
