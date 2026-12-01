"""Closed kit-of-parts geometry for the three selected creature assemblies."""
from math import cos, pi, sin

import numpy as np

from legendary_spec import SETS
from shrine_geometry import stone, moss_faces
from wonders_geometry import Design, box, extruded, loft, positive

COLORS = {
    'sandstone':'beab8f','cut_sand':'d1bd9b','sand_shade':'ad987e','moss':'8c834a',
    'cloud':'b6adb6','cloud_top':'cec4c2','navy':'505d81','blue_edge':'5c6a8b',
    'belly':'b4a597','brass':'b78c56','whale_eye':'54464a','iris':'b98c63','pupil':'332a39',
    'dragon':'766679','keel':'8c716c','shadow_plate':'665366','wing':'795263',
    'wing_rib':'8d6876','horn':'c5a680','char':'7b6370','char_top':'886e77',
    'brick':'9e6953','brick_alt':'aa765d','mortar':'6b4b49','coal':'e9a64c','core':'f4c963',
    'basalt':'6c7086','basalt_lit':'86869a','basalt_base':'646980','indigo':'545f86',
    'indigo_edge':'7081a5','indigo_dark':'485372','moonstone':'babedb','ice_eye':'aec6d8',
    'silk':'dbd3ba',
}


def setup(number, size, yaw, pitch, height, target):
    _,code,name,*_ = SETS[number]
    return Design(code,name,number+'-views.png',size,
                  {'yaw_deg':yaw,'pitch_deg':pitch,'size':height,'target_y':target,'distance':26.})


def curve(controls, steps):
    """C1 curve through measured section stations, keeping the two end caps."""
    p = np.asarray(controls,dtype=np.float64)
    out = []
    for i in range(len(p)-1):
        a,b,c,d = p[max(0,i-1)],p[i],p[i+1],p[min(len(p)-1,i+2)]
        m,n = (c-a)*.5,(d-b)*.5
        if i == 0: m = c-b
        if i == len(p)-2: n = c-b
        for j in range(steps):
            t=j/steps; u=t*t; v=u*t
            out.append((2*v-3*u+1)*b+(v-2*u+t)*m+(-2*v+3*u)*c+(v-u)*n)
    return np.array(out+[p[-1]])


def sweep(nodes, n=12, steps=2, ref=(0,1,0), twist=0.):
    path = curve(nodes,steps)
    xyz = path[:,:3]; r = np.asarray(ref,dtype=np.float64)
    angles = np.arange(n)*2*pi/n+twist
    rings = []
    for i,k in enumerate(path):
        t = xyz[min(len(xyz)-1,i+1)]-xyz[max(0,i-1)]; t /= np.linalg.norm(t)
        a = r-(r@t)*t
        if np.linalg.norm(a)<.16:
            axis = np.eye(3)[np.argmin(np.abs(t))]
            a = axis - (axis@t)*t
        a /= np.linalg.norm(a); b=np.cross(t,a)
        r = a  # parallel-transport the last cross section around tight curves
        rings.append([k[:3]+max(.008,k[3])*cos(h)*a+max(.008,k[4])*sin(h)*b for h in angles])
    return loft(rings)


def ellipsoid(p, radii, n=16, rings=10, spin=0.):
    """Closed UV ellipsoid, flat tiny end caps instead of degenerate poles."""
    x,y,z = p; a,b,c = radii
    orbit = np.linspace(-pi/2+.065,pi/2-.065,rings)
    q = np.arange(n)*2*pi/n+spin
    return loft([[(x+a*cos(v)*cos(t), y+b*cos(v)*sin(t), z+c*sin(v)) for t in q] for v in orbit])


def slab(d,g,rx,ry,seed,material,cut=.60):
    rng=np.random.default_rng(seed)
    n=30; ang=np.linspace(0,2*pi,n,endpoint=False); r=rng.uniform(.961,1.017,n)
    x,y=rx*np.cos(ang)*r,ry*np.sin(ang)*r
    d.add(g,'cut_basement',loft([[(s*a,s*b,z) for a,b in zip(x,y)]
        for s,z in ((.968,.045),(1.,.127),(.994,cut-.092),(.974,cut))]),material,'platform',0.)


def rock(d,g,name,p,foot,crest,seed,mat):
    x,y,z=p; a,b=foot; xx,yy,rx,ry=crest
    h=z-.53; j=min(1.,h)
    levels = [(x,y,.53,a,b,0.,0.),(x-.08,y+.11,.53+.49*h,a*.988,b*.96,.08*j,.06*j),
              (x+xx*.74,y+yy*.80,z-.24*h,rx*1.10,ry*1.09,.10*j,.07*j),
              (x+xx,y+yy,z,rx,ry,.042*j,.047*j)]
    mesh=stone(levels,seed,8)
    d.add(g,name,mesh,mat,'rock',0.)
    return mesh


def whale_surface(nodes, bottom):
    stations=curve(nodes,3)
    theta=np.linspace(pi,2*pi,17) if bottom else np.linspace(0,pi,17)
    return loft([[(x,y+a*cos(t),z+b*sin(t)) for t in theta] for x,y,z,a,b in stations])


def whale():
    d=setup('03',[12.6,8.7],-16.,18.5,10.80,3.65)
    base=d.object('cutaway','淺砂岩切邊')
    cliffs=d.object('opposed_promontories','左右斷崖')
    flats=d.object('plates_and_moss','崖頂碎片與苔坪')
    clouds=d.object('basin_cloud_lobes','谷底雲團')
    body=d.object('sky_whale_torso','鯤背與腹片')
    features=d.object('facial_assembly','眼、口線與額冠')
    fins=d.object('paired_pectorals','左右胸鰭')
    tail=d.object('raised_tail','尾柄與雙葉尾鰭')
    slab(d,base,6.02,4.04,31,'sandstone')
    land=[
        (-4.41,.96,2.31,1.55,1.57,.02,.0,1.35,1.29,36,'cut_sand'),
        (-4.71,-1.12,1.81,1.31,1.48,-.08,.1,1.07,1.06,42,'sandstone'),
        (-3.28,2.42,2.20,1.48,.98,-.22,.03,1.13,.83,47,'cut_sand'),
        (-2.93,1.24,1.72,.83,1.14,-.13,-.17,.68,.80,52,'sand_shade'),
        (-3.48,-2.50,1.03,1.25,.83,.05,0.,1.08,.72,66,'sandstone'),
        (4.19,.13,2.00,1.48,1.77,.23,.24,1.22,1.48,75,'cut_sand'),
        (3.13,-1.21,1.39,1.19,1.52,.02,.12,.91,1.09,86,'sandstone'),
        (4.53,-1.89,1.34,1.09,1.23,.21,.14,.82,.99,30,'sandstone'),
        (4.04,2.13,1.62,1.27,1.14,.09,.12,1.03,.82,54,'sand_shade'),
        (2.27,-2.61,.85,1.13,.73,-.02,.08,.83,.55,40,'cut_sand'),
    ]
    for i,(x,y,z,a,b,dx,dy,aa,bb,s,m) in enumerate(land):
        mesh=rock(d,cliffs,f'headland_{i+1:02}',(x,y,z),(a,b),(dx,dy,aa,bb),s,m)
        if i not in (3,7,9): moss_faces(d,flats,mesh,2,f'ledge_{i+1}','moss')
    for i,(x,y,z,a,b,c) in enumerate([
        (-.8,.98,1.05,1.23,.73,.52),(.21,1.22,1.10,1.12,.70,.54),(.91,.72,.90,.97,.92,.46),
        (-1.20,-.34,.82,1.29,.72,.38),(-.38,-1.17,.76,.93,.66,.31),
        (.55,-1.30,.75,1.19,.79,.35),(1.66,-.87,.77,1.,.80,.36),(1.04,2.43,.93,1.10,.75,.37)]):
        d.add(clouds,f'cloud_{i+1:02}',ellipsoid((x,y,z),(a,b,c),14,8), 'cloud_top' if i in (0,2,5) else 'cloud','cloud',0.)

    nodes=[(-5.40,-.08,5.36,.17,.18),(-5.10,-.11,5.38,.73,.49),
           (-4.53,-.11,5.31,1.16,.78),(-3.57,-.04,5.21,1.47,1.08),
           (-2.55,.06,5.02,1.67,1.37),(-1.31,.18,4.90,1.67,1.47),
           (.08,.22,4.91,1.41,1.26),(1.34,.22,5.05,1.04,.94),
           (2.47,.22,5.27,.70,.59),(3.45,.22,5.58,.41,.40),
           (4.19,.22,6.01,.25,.28),(4.61,.22,6.22,.15,.19)]
    d.add(body,'navy_dorsal_cast',whale_surface(nodes,False),'navy','whale',0.)
    d.add(body,'ventral_shell',whale_surface(nodes,True),'belly','whale',0.)
    d.add(body,'raked_dorsal_fin',extruded([(1.50,5.79),(2.08,5.91),(2.74,6.43),
          (3.06,6.44),(2.93,6.22),(3.00,5.88)],lambda x,z,w:(x,.31+(w-.5)*.19,z)),
          'blue_edge','whale',0.)
    # Raised ventral rails follow sections, not hand-drawn lines in a picture.
    mid=curve(nodes,3)
    for i,k in enumerate(np.linspace(pi+.28,2*pi-.28,7)):
        path=[]
        for x,y,z,a,b in mid[3:26:2]:
            path.append((x,y+(a+.015)*cos(k),z+(b+.009)*sin(k),.023,.019))
        d.add(body,f'ventral_groove_rim_{i+1}',sweep(path,7,1,ref=(0,0,1)),'belly','whale',0.)
    for sign,key in ((-1,'left'),(1,'right')):
        # Eyes protrude only a little from the sides of the actual jaw shell.
        d.add(features,key+'_orbital_plate',ellipsoid((-3.43,sign*1.39,5.394),(.36,.174,.231)), 'blue_edge','whale',0.)
        d.add(features,key+'_eye',ellipsoid((-3.52,sign*1.535,5.417),(.185,.102,.128)), 'whale_eye','whale',0.)
        d.add(features,key+'_iris',ellipsoid((-3.54,sign*1.62,5.42),(.115,.034,.080),14,7), 'iris','whale',0.)
        d.add(features,key+'_pupil',ellipsoid((-3.57,sign*1.65,5.427),(.052,.025,.064),10,7), 'pupil','whale',0.)
        d.add(features,key+'_lip',sweep([(x,sign*y,z,r,r*.94) for x,y,z,r in
              [(-5.32,.44,5.32,.030),(-4.93,.94,5.31,.050),(-4.11,1.37,5.197,.048),
               (-3.34,1.55,5.107,.046),(-2.54,1.66,4.925,.033)]],9,3), 'pupil','whale',0.)
        p=[(-2.30,sign*1.23,4.72,.54,.165),(-1.79,sign*1.91,4.51,.78,.162),
           (-.94,sign*2.69,3.97,.69,.142),(.09,sign*3.53,3.47,.49,.107),
           (.91,sign*4.07,3.32,.22,.075),(1.30,sign*4.22,3.36,.030,.025)]
        d.add(fins,key+'_flipper',sweep(p,16,3,ref=(1,0,0)),'navy','flipper',0.)
        d.add(fins,key+'_flipper_crest',sweep([(x-a*.712,y,z+b*.74,.029,.021) for x,y,z,a,b in p],
              8,3,ref=(0,0,1)),'brass','flipper',0.)
        # The bank is built into the tail geometry. The two lobes diverge
        # visibly in the hero, while the side and rear retain the true fork.
        fluke=[(4.17,.22+sign*.084,6.05,.49,.114),
                (4.41,.22+sign*.52,6.31,.69,.148),
                (4.68-.34*sign,.22+sign*1.19,6.67,.70,.137),
                (4.93-.56*sign,.22+sign*1.83,6.96,.53,.104),
                (5.21-.65*sign,.22+sign*2.32,7.19,.30,.071),
                (5.42-.69*sign,.22+sign*2.71,7.62,.030,.023)]
        axis=(.45,0,1) if sign<0 else (1,0,0)
        d.add(tail,key+'_fluke',sweep(fluke,14,3,ref=axis),'navy','fluke',0.)
        d.add(tail,key+'_fluke_burnished_edge',sweep([
              (x-.29*a if sign<0 else x-.67*a,y,z+.53*a if sign<0 else z+.72*b,.035,.025)
              for x,y,z,a,b in fluke],8,3,ref=(0,0,1)),'brass','fluke',0.)
    return d


def kiln_piece(cx,cy,a,b,lo,hi,r0,r1,t0,t1):
    def ring(z,r,t):
        return [(cx+rad*cos(w),cy+rad*sin(w),z)
                for w,rad in ((a,r-t),(b,r-t),(b,r),(a,r))]
    return loft([ring(lo,r0,t0),ring(hi,r1,t1)])


def dragon():
    d=setup('05',[11.9,8.8],19.,21.,9.56,3.34)
    base=d.object('black_stone_deck','玄岩切邊盤')
    body=d.object('torso_and_neck','胸腔、後胯與長頸')
    crest=d.object('head_and_spurs','吻、雙角與額冠')
    fore=d.object('front_limbs','前肢與腳爪')
    hind=d.object('rear_limbs','後肢與腳爪')
    wings=d.object('paired_folded_wings','成對折翼')
    tail=d.object('kiln_wrapping_tail','盤繞窯壁的長尾')
    kiln=d.object('kiln_wall_and_flue','磚窯身與排口')
    arch=d.object('open_kiln_entry','窯口拱券')
    fire=d.object('hearth_contents','窯內炭床')
    slab(d,base,5.69,3.77,82,'char',.61)
    d.add(base,'kiln_support',box(.61,3.90,-2.03,1.70,.59,.71,.23),'char_top','platform',.024)
    d.add(body,'haunch_mass',sweep([(-3.38,.10,1.78,.65,.55),(-2.91,.12,2.12,1.01,.96),
            (-2.08,.13,2.36,1.16,1.29),(-1.11,.12,2.51,1.16,1.22),(-.54,.11,2.66,.96,1.01)],
            16,3),'dragon','dragon_breath',0.)
    d.add(body,'swept_thorax_and_neck',sweep([(-1.71,.12,2.21,.79,.79),(-1.12,.12,2.50,1.12,.96),
             (-.47,.12,2.91,1.01,.79),(.18,.13,3.37,.73,.71),(.65,.17,3.86,.59,.55),
             (.85,.17,4.41,.53,.45),(1.01,.15,5.01,.51,.45),(1.26,.15,5.51,.50,.44),
             (1.49,.16,5.80,.40,.39)],16,3),'dragon','dragon_breath',0.)
    for j,(x,z,a,b) in enumerate(((.39,3.24,.34,.23),(.83,3.57,.37,.25),(1.04,3.97,.35,.22),
                                  (1.21,4.35,.33,.24),(1.33,4.73,.31,.22),(1.41,5.08,.26,.21))):
        d.add(body,f'keel_armor_{j+1}',ellipsoid((x,.16,z),(.164,a+.134,b*.69),12,8),'keel','dragon_breath',0.)
    for j,(x,y,z) in enumerate(((-2.04,.14,3.43),(-1.36,.13,3.65),(-.73,.12,3.87),(-.17,.13,4.17),(.37,.12,4.64))):
        d.add(body,f'dorsal_scute_{j+1}',extruded([(x-.43,z-.17),(x-.48,z+.42),(x-.15,z+.34),
              (x+.25,z-.05)],lambda u,v,w:(u,y+(w-.5)*.25,v)),'shadow_plate','dragon_breath',0.)
    d.add(crest,'angular_skull',sweep([(1.19,.14,5.63,.42,.40),(1.56,.14,5.79,.68,.50),
        (2.05,.14,5.83,.66,.44),(2.51,.14,5.76,.46,.32),(2.95,.14,5.76,.36,.219),
        (3.18,.14,5.66,.21,.117)],12,3),'dragon','dragon_breath',0.)
    d.add(crest,'lower_jaw',sweep([(1.38,.13,5.49,.36,.24),(1.85,.14,5.54,.53,.227),
        (2.40,.14,5.53,.41,.133),(2.95,.14,5.54,.30,.080),(3.14,.14,5.59,.173,.055)],
        10,3),'shadow_plate','dragon_breath',0.)
    for sign,key in ((-1,'left'),(1,'right')):
        y=lambda v:.14+sign*v
        d.add(crest,key+'_socket',ellipsoid((2.10,y(.583),5.944),(.29,.127,.173),12,8),'shadow_plate','dragon_breath',0.)
        d.add(crest,key+'_gold_eye',ellipsoid((2.15,y(.702),5.948),(.153,.032,.092),12,7),'core','dragon_breath',0.)
        d.add(crest,key+'_pupil',ellipsoid((2.201,y(.729),5.948),(.064,.018,.076),10,7),'pupil','dragon_breath',0.)
        d.add(crest,key+'_eyebrow',sweep([(1.76,y(.54),6.04,.12,.115),(2.02,y(.68),6.051,.129,.089),
               (2.29,y(.63),6.041,.092,.071),(2.47,y(.51),6.01,.027,.027)],9,2),'dragon','dragon_breath',0.)
        d.add(crest,key+'_nostril',ellipsoid((2.925,y(.332),5.828),(.104,.025,.055),10,7),'pupil','dragon_breath',0.)
        d.add(crest,key+'_crown_horn',sweep([(1.64,y(.43),6.05,.24,.26),(1.26,y(.64),6.24,.30,.26),
               (.63,y(.83),6.33,.241,.22),(.02,y(.90),6.43,.18,.16),
               (-.48,y(.89),6.69,.123,.109),(-.71,y(.84),7.02,.033,.032)],11,3),'horn','dragon_breath',0.)
        for j in range(2):
            pos=1.66-.22*j
            d.add(crest,f'{key}_jaw_spur_{j+1}',sweep([(pos,y(.56),5.65-.29*j,.18,.134),
                (pos-.29,y(.75),5.52-.27*j,.142,.105),(pos-.61,y(.76),5.27-.25*j,.017,.019)],8,2),
                'shadow_plate','dragon_breath',0.)
        for group,x,z,key2 in ((fore,-.16,2.98,'fore'),(hind,-2.14,2.56,'hind')):
            hx=x+(.36 if group==fore else -.51)
            d.add(group,key+'_'+key2+'_upper',sweep([(x,y(.69),z,.50,.54),
                  (hx-.10,y(1.19),z-.42,.48 if group==fore else .71,.45),
                  (hx,y(1.45),z-.91,.285,.289)],12,2),'dragon','creature_stock',0.)
            fx=hx+(.37 if group==fore else 1.18)
            d.add(group,key+'_'+key2+'_shin',sweep([(hx,y(1.45),z-.95,.296,.270),
                  (fx-.27,y(1.69),1.05,.260,.235),(fx,y(1.81),.78,.290,.173)],
                  11,3),'dragon','creature_stock',0.)
            d.add(group,key+'_'+key2+'_pad',ellipsoid((fx+.10,y(1.81),.755),(.47,.43,.166),12,7),
                  'dragon','creature_stock',0.)
            for j,diff in enumerate((-.261,0.,.251)):
                d.add(group,f'{key}_{key2}_claw_{j+1}',sweep([(fx+.24,y(1.81+diff),.866,.107,.114),
                     (fx+.49,y(1.84+diff),.828,.115,.103),(fx+.68,y(1.86+diff),.651,.028,.022)],8,3),
                      'horn','creature_stock',0.)
        pts=[(-.06,3.19),(-.21,4.04),(-.56,4.83),(-.86,4.97),(-1.91,4.78),
             (-2.88,4.34),(-3.80,3.54),(-4.58,2.34),(-4.48,1.68),(-4.01,2.39),
             (-3.52,2.70),(-3.54,2.22),(-2.98,2.66),(-2.39,2.96),(-2.14,2.69),
             (-1.65,2.96),(-.95,3.09),(-.27,3.01)]
        def lift(z):
            return .48*max(0.,min(1.,(z-3.2)/1.55)) if sign>0 else 0.
        def wing_y(x,z):
            return y(1.07+(-x)*.29+(z-3.)*.15+.21*sin(pi*(-x)/4.7)*(z-1.7)/3.3)
        d.add(wings,key+'_wing_membrane',extruded(pts,lambda x,z,w:(x,wing_y(x,z)+sign*.15*w,z+lift(z))),
              'wing','creature_stock',0.)
        d.add(wings,key+'_wing_shoulder',sweep([(-.01,y(.69),3.18,.41,.39),
              (-.14,wing_y(-.14,3.70),3.71+lift(3.71),.28,.26),(-.68,wing_y(-.68,4.74),4.77+lift(4.77),.18,.16),
              (-.87,wing_y(-.87,4.97),4.96+lift(4.96),.071,.053)],12,3),'dragon','creature_stock',0.)
        for j,(tx,tz) in enumerate(((-4.58,2.34),(-3.53,2.27),(-2.15,2.74))):
            controls=[]
            for a,r in ((0.,.115),(.35,.108),(.68,.081),(1.,.026)):
                x=-.75+(tx+.75)*a; z=4.83+(tz-4.83)*a+.16*sin(pi*a)
                controls.append((x,wing_y(x,z)+sign*.17,z+lift(z),r,r*.83))
            d.add(wings,f'{key}_finger_{j+1}',sweep(controls,9,2),'wing_rib','creature_stock',0.)
    d.add(tail,'continuous_tail',sweep([(-2.85,.52,1.63,.70,.58),(-3.75,.11,1.30,.59,.52),
         (-4.16,-.90,1.18,.52,.47),(-3.35,-2.18,1.09,.47,.41),(-2.03,-2.76,1.03,.41,.37),
         (-.43,-3.02,.92,.35,.29),(1.36,-2.95,.86,.315,.26),(2.93,-2.47,.91,.272,.258),
         (4.08,-1.55,1.14,.230,.226),(4.27,-.41,1.16,.187,.186),(4.12,.59,1.29,.129,.153),
         (3.72,1.22,1.54,.049,.068)],15,3,ref=(0,0,1)), 'dragon','creature_stock',0.)
    for j,(x,y,z,w) in enumerate(((-3.95,-1.12,1.51,.32),(-3.44,-1.96,1.43,.31),
         (-2.64,-2.54,1.36,.29),(-1.55,-2.89,1.28,.26),(-.34,-3.02,1.16,.23),
         (1.02,-2.98,1.10,.20),(2.25,-2.71,1.10,.18))):
        d.add(tail,f'dorsal_tail_scale_{j+1}',ellipsoid((x,y,z),(w,w*.72,.133),9,7),
              'shadow_plate','creature_stock',0.)
    cx,cy=2.12,-.27
    tiers=[(.66,1.52),(.99,1.62),(1.30,1.56),(1.58,1.44),(1.83,1.25),(2.06,1.02),(2.30,.72),(2.48,.67)]
    # Leave an actual portal in the shell; the visible fire is behind, not on a flat decal.
    for i,((z0,r0),(z1,r1)) in enumerate(zip(tiers,tiers[1:])):
        n=14 if i<5 else 11
        for j in range(n):
            a=(j-.5)*2*pi/n-pi/2; b=a+2*pi/n
            if i<4 and min(j,n-j)<=1: continue
            d.add(kiln,f'course_{i+1:02}_{j+1:02}',kiln_piece(cx,cy,a+.006,b-.006,z0+.004,z1-.004,r0,r1,.20,.18),
                  'brick_alt' if (i*11+j*17)%7 in (0,1) else 'brick','hearth_wall',.017)
    y0,y1=-1.89,-1.35
    zc,inner,outer=1.043,.647,.900
    for j in range(9):
        a=pi*j/9+.006; b=pi*(j+1)/9-.006
        profile=[(cx+r*cos(k),zc+r*sin(k)) for r,k in ((inner,a),(outer,a),(outer,b),(inner,b))]
        d.add(arch,f'voussoir_{j+1}',extruded(profile,lambda x,z,w:(x,y0+(y1-y0)*w,z)),
              'brick_alt','hearth_wall',.015)
    for sign,key in ((-1,'left'),(1,'right')):
        x=cx+sign*.782
        d.add(arch,key+'_jamb',box(x-.13,x+.13,y0,y1,.705,1.047,.026),'brick_alt','hearth_wall',.018)
    d.add(arch,'firestone_sill',box(1.38,2.86,-1.92,-.77,.639,.746,.036),'mortar','hearth_wall',.020)
    d.add(fire,'char_bed',ellipsoid((cx,-1.03,.818),(.69,.64,.145),13,7),'mortar','hearth_wall',0.)
    for j,(dx,dy,z,a,b,c) in enumerate([(-.41,-.24,.91,.34,.31,.19),(-.08,-.19,1.01,.41,.32,.26),
                (.34,-.29,.90,.32,.36,.17),(.16,.10,1.12,.31,.27,.32),(-.27,.16,1.16,.26,.25,.31),
                (.46,.13,1.03,.22,.26,.26)]):
        d.add(fire,f'coal_{j+1}',ellipsoid((cx+dx,-1.05+dy,z),(a,b,c),9,7), 'core' if j in (1,3) else 'coal','coal',0.)
    return d


def spider():
    d=setup('07',[12.4,8.6],9.,17.5,10.32,3.63)
    base=d.object('basalt_basin','玄武岩裂谷切片')
    pillars=d.object('left_and_right_crags','雙柱與落足台')
    center=d.object('carapace_and_face','頭胸甲與前口')
    gem=d.object('moonstone_abdomen','月石腹與托甲')
    slab(d,base,5.98,4.02,61,'basalt_base')
    for i,(x,y,rx,ry,z) in enumerate(((-3.31,-2.5,1.82,.94,.95),(3.28,-2.39,1.77,1.01,.95),
           (-3.05,2.04,1.63,1.11,1.02),(3.34,2.05,1.46,1.16,1.15),
           (-.92,.62,1.37,1.15,.71),(1.66,-.74,1.21,1.15,.79))):
        rock(d,base,f'basalt_foot_{i+1}',(x,y,z),(rx,ry),(.05,.03,rx*.90,ry*.84),50+i*13,'basalt')
    d.add(center,'low_cephalothorax',sweep([(0,.85,4.68,.62,.43),(0,.48,4.78,1.0,.61),
         (0,-.21,4.68,1.19,.67),(0,-.92,4.57,.93,.57),(0,-1.39,4.43,.56,.38)],
          14,3,ref=(1,0,0)), 'indigo','spider_body',0.)
    d.add(center,'chin_plate',ellipsoid((0,-1.19,4.23),(.57,.46,.282),12,8),'indigo_dark','spider_body',0.)
    d.add(gem,'abdomen_socket',ellipsoid((0,.77,4.97),(1.37,1.11,.82),14,9),'indigo','spider_body',0.)
    d.add(gem,'single_opaline_abdomen',ellipsoid((0,.84,5.91),(1.46,1.24,1.49),30,20),'moonstone','spider_body',0.)
    for k in range(6):
        t=2*pi*k/6+.3
        def shell(z,r,a,b):
            return (cos(t)*r,.82+sin(t)*r,z,a,b)
        d.add(gem,f'cradling_scute_{k+1}',sweep([shell(4.82,1.,.29,.20),shell(5.20,1.18,.42,.19),
             shell(5.67,1.37,.31,.146),shell(5.99,1.38,.031,.041)],9,2,ref=(-sin(t),cos(t),0)),
             'indigo' if k%2 else 'indigo_edge','spider_body',0.)
    for s,key in ((-1,'left'),(1,'right')):
        d.add(center,key+'_brow_shard',extruded([(s*.08,4.60),(s*.40,5.02),(s*.72,4.86),
                    (s*.64,4.45),(s*.33,4.37)],lambda x,z,w:(x,-1.42+.267*w,z)),
              'indigo_edge','spider_body',.009)
        for k in (0,1):
            x=s*(.38+.26*k); y=-1.496+.186*k; z=4.59+.06*k
            d.add(center,f'{key}_eye_rim_{k+1}',ellipsoid((x,y,z),(.179-.035*k,.105,.157-.04*k),14,8),
                  'indigo_dark','spider_body',0.)
            d.add(center,f'{key}_small_eye_{k+1}',ellipsoid((x,y-.089,z),(.111-.024*k,.050,.095-.02*k),14,8),
                  'ice_eye','spider_body',0.)
        d.add(center,key+'_palp',sweep([(s*.36,-1.31,4.27,.163,.161),(s*.435,-1.52,4.09,.128,.113),
                  (s*.38,-1.67,3.91,.064,.074),(s*.23,-1.67,3.80,.018,.018)],9,3,ref=(1,0,0)),
                  'horn','spider_body',0.)
        rock(d,pillars,key+'_buttress',(s*4.39,.48,3.49),(1.26,2.37),
             (-s*.18,.62,.90,1.18),81+(s+1)*16,'basalt')
        sites=[(4.54,1.85,4.05,2.59,6.99),(4.57,.59,3.79,2.70,6.31),
               (4.29,-.69,3.10,2.62,5.66),(3.88,-1.98,2.53,2.40,5.13)]
        for j,(fx,fy,fz,kx,kz) in enumerate(sites):
            group=d.object(f'{key}_walking_leg_{j+1}',f'{key} 第 {j+1} 足')
            foot=np.array([s*fx,fy,fz-.064])
            p0=np.array([s*(.67+.085*j),.59-.403*j,4.77-.102*j])
            p1=np.array([s*(1.38+.074*j),fy*.40,5.17-.074*j])
            p2=np.array([s*kx,fy*.73,kz])
            p3=np.array([s*(fx-.77),fy*.91,kz-.72+.09*j])
            rock(d,pillars,f'{key}_seat_{j+1}',(s*fx,fy,fz-.025),(.74,.86),
                 (.0,.0,.58,.62),190+11*j+(s+1)*42,'basalt_lit' if j in (0,3) else 'basalt')
            # Four repeatable kinematic modules: hip, femur, tibia and tarsus.
            for k,p in enumerate((p0,p1,p2,p3)):
                a=(.29,.24,.217,.178)[k]-.008*j
                d.add(group,f'joint_{k+1}',ellipsoid(p,(a,a*.91,a*.96),10,8),'indigo_dark','spider_leg',0.)
            path=[p0,p1,p2,p3,foot]
            for i,(a,b) in enumerate(zip(path,path[1:])):
                delta=b-a; rad=(.26,.30,.252,.187)[i]-.012*j
                end=.031 if i==3 else .74*rad
                seg=[(*a,*[rad*.75,rad*.64]),(*(a+delta*.27),rad,rad*.83),
                     (*(a+delta*.75),rad*.86,rad*.69),(*b,end,end*.88)]
                d.add(group,('hip','femur','tibia','pointed_tarsus')[i],
                    sweep(seg,8,2,ref=(0,1,0),twist=.32),'indigo_edge' if i==2 else 'indigo','spider_leg',0.)
    for j,(span,y,z,sag) in enumerate(((4.18,1.85,3.96,.84),(4.20,.59,3.69,1.03),(3.92,-.69,2.99,.81))):
        group=d.object(f'silk_span_{j+1}',f'絲弦 {j+1}')
        ps=[(span*u,y+.11*sin(pi*u),z-sag*(1-u*u),.054-.003*j,.054-.003*j)
            for u in np.linspace(-1,1,25)]
        d.add(group,'continuous_silk',sweep(ps,8,1,ref=(0,0,1)),'silk','silk',0.)
        for sign,key in ((-1,'left'),(1,'right')):
            d.add(group,key+'_crag_eyelet',ellipsoid((sign*span,y,z),(.170,.13,.11),10,7),
                'silk','silk_anchor',0.)
    return d


BUILD = {'03':whale,'05':dragon,'07':spider}
