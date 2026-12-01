"""Author and independently pose the opt-in s19 performance at 60 Hz."""
from __future__ import annotations

import numpy as np
from scipy.interpolate import CubicHermiteSpline, PchipInterpolator


PERIOD = 480
SPLINE_WIDTH = 26
PIVOT = np.array([0., 5., 0.])
X = np.array([-5.4, -3.70, -1.75, 0., 1.70, 3.20, 4.55])
AMP = np.array([.06, .091, .138, .191, .263, .337, .435])
LAG = np.deg2rad([0., 17., 34., 59., 84., 111., 136.])
WAVE_PERIOD = 160.0
TAU = 2.0 * np.pi

KEYS = np.array([
    [0, -1.80,-.20,.95,-18.,0.,-1.],
    [18,-1.64,-.29,.86,-18.,0.,-1.],
    [49,-1.53,.03,-.56,-15.,-4.,-2.],
    [88,-.48,.47,-1.67,-4.,-3.,-8.],
    [112,.49,.88,-1.72,2.,-1.,-12.],
    [134,1.00,1.07,-1.47,7.,1.,-14.],
    [160,1.39,.80,-.76,16.,3.,-12.],
    [190,1.66,.53,.28,27.,6.,-9.],
    [219,1.59,.16,1.53,34.,7.,-6.1],
    [260,.50,.13,1.80,26.,5.,-5.],
    [310,-.60,.09,1.63,7.,3.,-3.],
    [360,-1.48,-.10,1.34,-8.,2.,-1.5],
    [408,-1.80,-.20,.95,-18.,0.,-1.],
    [480,-1.80,-.20,.95,-18.,0.,-1.],
])
CAMERA_KEYS = [(0,1.179), (28,1.150), (44,1.164), (76,1.255), (111,1.296),
               (155,1.296), (204,1.270), (235,1.25), (265,1.26)]
_TANGENTS = PchipInterpolator(KEYS[:,0], KEYS[:,1:], axis=0).derivative()(KEYS[:,0])
_TANGENTS[[0,-1]] = 0.0
ORBIT = CubicHermiteSpline(KEYS[:,0], KEYS[:,1:], _TANGENTS, axis=0)


def smooth(a, b, v):
    x = np.clip((v-a)/(b-a),0.,1.)
    return x*x*(3.-2.*x)


def camera_zoom(frame):
    for (fa,a),(fb,b) in zip(CAMERA_KEYS,CAMERA_KEYS[1:]):
        if frame < fb:
            return float(a+(b-a)*smooth(fa,fb,frame))
    return CAMERA_KEYS[-1][1]


def pectoral_pass(frame):
    # Prepare, sweep down and forward, then taper out. The leading visible
    # fin settles during the full fluke downstroke, well before the cut.
    phases=[(139,0.0),(154,-.36),(183,1.0),(214,0.0)]
    for (fa,a),(fb,b) in zip(phases,phases[1:]):
        if frame <= fb:
            return a+(b-a)*smooth(fa,fb,frame)
    return 0.0


def controls(frame):
    phase = TAU*(frame % PERIOD)/WAVE_PERIOD+.60
    wave = phase-LAG
    stations = AMP*np.sin(wave)
    tangents = np.gradient(stations,X,edge_order=1)
    # Keep the zero crossings a quarter period behind the tail stock while
    # spending less time descending than recovering.
    fluke_phase = wave[-1]-.25*TAU
    fluke = np.sin(fluke_phase-.23*np.sin(fluke_phase))
    a,b = max(0.,frame-10.),min(float(PERIOD),frame+10.)
    yaw_rate = (ORBIT(b)[3]-ORBIT(a)[3])/(b-a)
    turn = np.sign(yaw_rate)*smooth(.065,.33,abs(yaw_rate))
    glide = TAU*(frame % PERIOD)/PERIOD
    heave = .5-.5*np.cos(glide)
    return np.r_[stations,tangents,.79*np.sin(glide),.18*heave,.12*heave,
                 .067*np.sin(phase-.78),.044*np.sin(phase-1.36),
                 .21*fluke-.064*fluke**2,.48*fluke-.23*fluke**2,
                 .042*np.sin(wave[-1]-.36*TAU),turn,np.sin(phase-.72),np.sin(phase-1.58),
                 pectoral_pass(frame)]


def tracks():
    samples = np.arange(PERIOD+1)
    poses = ORBIT(samples).astype("<f4")
    rig = np.stack([controls(k) for k in samples]).astype("<f4")
    assert rig.shape == (PERIOD+1,SPLINE_WIDTH)
    assert np.array_equal(poses[0],poses[-1]) and np.array_equal(rig[0],rig[-1])
    return poses,rig


def spine(at,r):
    x = np.clip(at,X[0],X[-1])
    j = np.clip(np.searchsorted(X,x,side="right")-1,0,len(X)-2)
    w = X[j+1]-X[j]
    t = (x-X[j])/w
    q = 1.-t
    return (1.+2.*t)*q*q*r[j] + t*t*(3.-2.*t)*r[j+1] + t*q*q*r[j+7]*w - t*t*q*r[j+8]*w


def _rotate(p, angle, axis):
    a,b = (axis+1)%3,(axis+2)%3
    c,s = np.cos(angle),np.sin(angle)
    q = p.copy()
    q[:,a] = c*p[:,a]-s*p[:,b]
    q[:,b] = s*p[:,a]+c*p[:,b]
    return q


def local(points,r,articulate=True):
    at = points[:,:3].astype(np.float64).copy()
    tags = points[:,3]
    active = tags>0
    x,y,z = at.T.copy()
    if articulate:
        flukes = tags==2
        wing = tags==3
        hinge = np.array([4.22,6.06,-.22])
        p = at[flukes]-hinge
        w = smooth(.33,1.64,np.linalg.norm(p[:,[0,2]]*[1.,.84],axis=1))
        p = _rotate(_rotate(p,w*r[21],0),w*r[19],2)
        p[:,1] += w*r[20]
        at[flukes] = p+hinge
        side = np.sign(z[wing])
        hinge = np.c_[np.full(len(side),-1.82),np.full(len(side),4.71),side*1.07]
        p = at[wing]-hinge
        w = smooth(.0,1.18,np.abs(z[wing])-1.025)
        drive = side*r[22]
        p[:,2] *= 1.-.14*drive*w
        p = _rotate(p,side*(.02+.08*r[23]+.206*drive+.077*r[25])*w,0)
        p = _rotate(p,side*(-.125*drive+.062*r[24]+.175*r[25])*w,1)
        p = _rotate(p,(.048+.088*r[24]+.104*r[25])*w,2)
        at[wing] = p+hinge
    lower = 1.-smooth(4.63,5.28,y)
    jaw = (1.-smooth(-5.05,-2.01,x))*lower
    folds = smooth(-5.25,-3.61,x)*(1.-smooth(1.24,3.02,x))*lower
    at[active,1] += (spine(x,r)+jaw*r[17]+folds*r[18])[active]
    at[active] += r[14:17]
    return at


def pose(points,orbit,rig):
    p = local(points,rig)
    live = points[:,3]>0
    yaw,bank,pitch = np.radians(orbit[3:])
    r = p[live]-PIVOT
    p[live] = _rotate(_rotate(_rotate(r,bank,0),pitch,2),yaw,1)+PIVOT+orbit[:3]
    return p
