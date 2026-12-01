"""L05-A01 neck-ring skin and rigid head. CAD metres, Z up."""
from hashlib import sha256
from pathlib import Path
from zipfile import ZipFile
from math import cos, sin, radians
import json
import numpy as np
from scipy.interpolate import PchipInterpolator

HERE = Path(__file__).resolve().parent
CAD_ZIP = HERE.parents[1] / "docs/design/legendary-creatures/production/L05-A01/L05-A01-cad.zip"
CAD_SHA256 = "cb4701d5d481eb374afa0fa76012cb6e0300ff07a751819db377a41515ac3898"
with ZipFile(CAD_ZIP) as archive:
    cad_bytes = archive.read("L05-A01/mesh.json")
if sha256(cad_bytes).hexdigest() != CAD_SHA256:
    raise ValueError("This collar track requires the original L05-A01 CAD geometry")
SOURCE = json.loads(cad_bytes)
PARTS={p['id']:p for p in SOURCE['parts']}
VERTS={p:np.array(data['v'],dtype=float) for p,data in PARTS.items()}
FACES={p:np.array(data['f'],dtype=np.int32) for p,data in PARTS.items()}
SHOULDER_ID='P02-002'
BASE_MOUTH=np.array([3.20,.14,5.61])
PIVOT_JAW=np.array([1.46,.13,5.54])
BASE_SOCKET=np.array([1.49,.16,5.80])
RING_SIZE=16
RINGS=VERTS[SHOULDER_ID].reshape(-1,RING_SIZE,3)
CENTERS=RINGS.mean(axis=1)
ARC=np.r_[0.,np.cumsum(np.linalg.norm(np.diff(CENTERS,axis=0),axis=1))]
# Lower thorax rings stay in their approved pose, including limb attachment.
ANCHOR=10
U=np.clip((ARC-ARC[ANCHOR])/(ARC[-1]-ARC[ANCHOR]),0.,1.)
REST_TANGENTS=np.gradient(CENTERS,axis=0)
ATTACHED={}
for p in PARTS:
    if p.startswith('P02-') and int(p[-3:])>=3:
        station=VERTS[p].mean(0)
        i=int(np.argmin(np.linalg.norm((CENTERS-station)*[1.,0.2,1.],axis=1)))
        if i>ANCHOR: ATTACHED[p]=i
HEAD=[p for p in PARTS if p.startswith('P03-')]
DYN=[SHOULDER_ID]+list(ATTACHED)+HEAD
FIXED=[p for p in PARTS if p not in DYN]
HEAD_LOCS=np.concatenate([VERTS[k] for k in HEAD])

def unit(v):
    return v/np.maximum(np.linalg.norm(v,axis=-1,keepdims=True),1.e-9)

def rz(a):
    c,s=cos(radians(a)),sin(radians(a))
    return np.array([[c,-s,0],[s,c,0],[0,0,1]])

def ry(a):
    c,s=cos(radians(a)),sin(radians(a))
    return np.array([[c,0,s],[0,1,0],[-s,0,c]])

def rodrigues(v,r):
    aa=float(np.linalg.norm(v))
    if aa<1.e-8:return np.eye(3)
    e=v/aa
    k=np.array([[0,-e[2],e[1]],[e[2],0,-e[0]],[-e[1],e[0],0]])
    return np.eye(3)+sin(r)*k+(1.-cos(r))*(k@k)

def align(a,b):
    a,b=unit(a),unit(b)
    ax=np.cross(a,b)
    return rodrigues(ax,np.arctan2(float(np.linalg.norm(ax)),a@b))

# Exact passage already selected through unchanged kiln. Separate jet axis from small
# head swivel so the rigid original horn tips need not swing farther out.
PASS_MOUTH=np.array([1.4220013561981564,-2.409585378455467,1.8124280442601253])
JET=unit(np.array([.555146956947506,.6744544453361404,-.48674742665805976]))
EXTRA=.23
PEAK=PASS_MOUTH-JET*EXTRA
PEAK_YAW=42.
PEAK_PITCH=-28.
TARGET_AIR=.760+EXTRA
CLIMAX=2.61
HOLD_START=1.92
HOLD_END=3.25

# t, transformed mouth xyz, head yaw/pitch, jaw rotation, optional lateral neck arc
# Key times are seconds in the proposed director sequence.
KEYS=np.array([
 [0.00,*BASE_MOUTH,0.,0.,0.,0.],
 [0.62,3.17,-.05,5.91,4.,8.5,3.,.05],
 [0.90,3.05,-.97,5.68,13.,6.,10.,.10],
 [1.18,2.67,-1.92,5.13,25.,-4.,14.,.24],
 [1.47,2.00,-2.58,3.96,35.,-15.,21.,.74],
 [1.70,1.50,-2.64,2.72,41.,-23.,25.,.96],
 [HOLD_START,*PEAK,PEAK_YAW,PEAK_PITCH,26.,1.],
])
INTERP=PchipInterpolator(KEYS[:,0],KEYS[:,1:],axis=0)

BASE_ARC_VARS=np.array([.53,-.12,-.24,-.42,-.10,-.32,.19,-.03,-.32,-1.4,-1.3,2.9,.26])

def pose_params(p, vars=BASE_ARC_VARS):
    M=p[:3]
    yaw,pitch,jaw,w=p[3:]
    if max(abs(p-np.r_[BASE_MOUTH,0.,0.,0.,0.]))<1.e-10:
        return {k:VERTS[k] for k in DYN}, CENTERS.copy()
    R=rz(yaw)@ry(-pitch)
    Q=ry(jaw)
    amount=np.clip(.56*yaw/PEAK_YAW+.44*(.14-M[1])/(.14-PEAK[1]),0,1)
    bias,late,collar_adj,endvec,taper=vars[:3],vars[3:6],vars[6:9],vars[9:12],vars[12]
    mount=M+R@(CENTERS[-1]-BASE_MOUTH+amount*collar_adj)
    delta=mount-CENTERS[-1]
    u=U[:,None]
    smooth=u*u*(3-2*u)
    deriv=u*u*(u-1)
    arc=16*u*u*(1-u)*(1-u)
    ref=(CENTERS[-1]-CENTERS[-2])/(U[-1]-U[-2])
    want=(1-amount)*(R@ref)+amount*endvec
    C=CENTERS+smooth*delta+deriv*(want-ref)+arc*amount*(bias+(2*u-1)*late)
    C[:ANCHOR+1]=CENTERS[:ANCHOR+1]
    T=np.gradient(C,axis=0)
    result=np.empty_like(RINGS)
    result[:ANCHOR+1]=RINGS[:ANCHOR+1]
    frames=[np.eye(3) for _ in range(len(RINGS))]
    for i in range(ANCHOR+1,len(RINGS)):
        tang=T[i] if i<len(RINGS)-1 else want
        frames[i]=align(REST_TANGENTS[i],tang)
        scale=1-taper*amount*(min(1,U[i]*1.14)**.9)
        result[i]=C[i]+(RINGS[i]-CENTERS[i])@frames[i].T*scale
    output={SHOULDER_ID:result.reshape(-1,3)}
    for k,i in ATTACHED.items():
        output[k]=C[i]+(VERTS[k]-CENTERS[i])@frames[i].T
    for k in HEAD:
        V=VERTS[k]
        if k=='P03-002':
            V=PIVOT_JAW+(V-PIVOT_JAW)@Q.T
        output[k]=M+(V-BASE_MOUTH)@R.T
    return output,C
