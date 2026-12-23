"""Crenel desktop match cut for storyboard-animation's motion.py. 6 s at 60 fps."""
from pathlib import Path
import cv2
import numpy as np
from motion import camera, ease, exposure

ROOT = Path(__file__).resolve().parents[1] / "public"
DURATION = 6
CANVAS = (1600, 1200)
# Keep the main window 1360 units wide on both camera rails. The two
# projections coincide first on the timer digits, then on the event title.
def poses(new):
    cx = 800
    top = 600 - 680 * (746 / 1060 if new else 760 / 1240)
    def anchor(u, v, z, pitch, yaw, roll):
        return [120+u*1360/900, top+v*1360/900, z, pitch, yaw, roll]
    title = [anchor(326,147,2.63,-21,17,7) if new else anchor(374,111,3.28,-21,17,7)]
    dial = anchor(733,179,3.04,17,-16,-6) if new else anchor(249,107,4.86,17,-16,-6)
    if new:
        # The selected timer stays centred throughout the exposure.
        keys = [[0,*title[0]],[2.03,*dial],[2.33,*dial],
                [2.74,*anchor(686,176,2.28,10,-8,-3)],
                [3.38,*anchor(480,187,1.69,-13,10,3.5)],
                [4.05,cx,600,1,0,0,0],[5.03,cx,600,1,0,0,0],
                [5.72,*title[0]],[6,*title[0]]]
    else:
        keys = [[0,*title[0]],[.28,*anchor(366,113,3,-17,12,5)],
                [.99,cx,600,1.01,-4,5,1],[1.4,cx,600,1.01,2,2,0],
                [2.03,*dial],[2.33,*dial],[5.72,*title[0]],[6,*title[0]]]
    # During a push-in, interpolate in screen space. Otherwise an enlarged
    # window pans past the anchor before the camera has caught up to it.
    rail = [keys[0]]
    for a,b in zip(keys, keys[1:]):
        if abs(a[3]-b[3])>.45:
            for k in range(1,12):
                f = k/12
                time = a[0]+(b[0]-a[0])*f
                p = ease(f,0,1)
                xyz = np.array(a[1:])*(1-p)+np.array(b[1:])*p
                xyz[:2] = (np.array(a[1:3])*a[3]*(1-p)+np.array(b[1:3])*b[3]*p)/xyz[2]
                rail.append([time,*xyz])
        rail.append(b)
    return [rail]

def load(new):
    path = ROOT / ('redesign/d-today.webp' if new else 'desktop-today.png')
    ui = cv2.cvtColor(cv2.imread(str(path)), cv2.COLOR_BGR2RGB)
    h,w = ui.shape[:2]
    ratio = 1360/w
    pad = 156
    r = 40
    mask = np.zeros((h+2*pad,w+2*pad),np.uint8)
    for x in (pad+r,pad+w-r):
        for y in (pad+r,pad+h-r):
            cv2.circle(mask,(x,y),r,255,-1,cv2.LINE_AA)
    mask[pad:pad+h,pad+r:pad+w-r] = 255
    mask[pad+r:pad+h-r,pad:pad+w] = 255
    shadow = np.roll(mask,34,axis=0)
    shadow = cv2.GaussianBlur(cv2.resize(shadow,None,fx=.25,fy=.25),(0,0),12)
    alpha = cv2.resize(shadow,mask.shape[::-1]).astype(np.float32)*.28
    full = cv2.copyMakeBorder(ui,pad,pad,pad,pad,cv2.BORDER_REPLICATE)
    full = cv2.bitwise_and(full,full,mask=mask)
    plane = np.dstack((full,np.maximum(mask,alpha).astype(np.uint8)))
    placement = np.array([[ratio,0,120-pad*ratio],[0,ratio,600-(h/2+pad)*ratio],[0,0,1]])
    return plane, placement, poses(new)

layers = [load(False),load(True)]
# Sweep only the luminous scale. Leave the value and type untouched.
gy,gx = np.mgrid[-206:206,-206:206].astype(np.float32)
radius = np.hypot(gx,gy)
phase = (np.arctan2(gy,gx)+np.pi*1.20)%(np.pi*2)
ring = np.exp(-((radius-180)/19)**2)

def illuminate(plane,t):
    if not 2.12<t<2.88: return plane
    image = plane.copy()
    patch = image[156+417-206:156+417+206,156+1725-206:156+1725+206,:3]
    p = ease(t,2.12,2.88)
    energy = np.exp(-((phase-4.2*p)/.43)**2)*ring*np.sin(np.pi*p)
    patch[:] = np.minimum(255,patch + energy[...,None]*([75,48,12]+patch*.9))
    return image
matte = None
def render(t,w,h,new,focus):
    global matte
    if matte is None or matte.shape[:2] != (h,w):
        y,x = np.mgrid[-1:1:complex(0,h),-1:1:complex(0,w)]
        shade = np.clip(.5+.36*y+.25*x+.11*np.cos(4*x+3*y),0,1)
        matte = np.uint8([241,245,248]-shade[...,None]*[45,34,23])
    plane,placement,rail = layers[new]
    if new: plane = illuminate(plane,t)
    projection = camera(t,rail,w,h,canvas=CANVAS) @ placement
    fg = cv2.warpPerspective(plane,projection,(w,h),flags=cv2.INTER_LINEAR)
    rgb = cv2.add(fg[:,:,:3],cv2.multiply(matte,cv2.cvtColor(255-fg[:,:,3],cv2.COLOR_GRAY2RGB),scale=1/255))
    if focus < .03:
        return rgb
    # Tilt focus falls off at the edges. Clear the lens for each wide hold.
    y,x = np.mgrid[-1:1:80j,-1:1:80j]
    blur = cv2.resize(np.float32(np.clip(((y+.14*x)**2+.2*x*x-.13)*1.1,0,1)*focus),(w,h))
    softened = cv2.GaussianBlur(rgb,(0,0),2.8*w/1600)
    return cv2.blendLinear(rgb,softened,1-blur,blur)

def sample(t,w,h):
    t %= DURATION
    focus = 1-ease(t,.3,1)+ease(t,1.42,1.96)-ease(t,3.38,4.05)+ease(t,5.03,5.7)
    # Diagonal exposure in screen space across the two matched anchors.
    progress = ease(t,2.055,2.305)-ease(t,5.73,5.973)
    if progress<=0: return render(t,w,h,0,focus)
    if progress>=1: return render(t,w,h,1,focus)
    return exposure(render(t,w,h,0,focus),render(t,w,h,1,focus),progress)

def frame(t,width,height):
    base = sample(t,width,height)
    if any(a<t<b for a,b in ((.32,.96),(1.44,2.01),(2.41,4),(5.04,5.69))):
        shutter = 0.00235
        sides = cv2.addWeighted(sample(t-shutter,width,height),.5,sample(t+shutter,width,height),.5,0)
        return cv2.addWeighted(base,.5,sides,.5,0)
    return base
