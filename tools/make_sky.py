"""Galaxy sky generator. Run: python3 tools/make_sky.py [seed]  -> assets/textures/sky/space_panorama.jpg (4096x2048)"""
import os, sys, numpy as np
from PIL import Image
W, H = 4096, 2048
rng = np.random.default_rng(int(sys.argv[1]) if len(sys.argv) > 1 else 12)
T = rng.random(1 << 16).astype(np.float32)

def noise(p):                      # 3D value noise: no seam, no pinching at the poles
    i = np.floor(p).astype(np.int32); f = (p - i).astype(np.float32); f = f*f*(3-2*f)
    def h(dx, dy, dz):
        return T[((i[0]+dx)*73 ^ (i[1]+dy)*179 ^ (i[2]+dz)*283) & 65535]
    def mix(a, b, t): return a + (b-a)*t
    return mix(mix(mix(h(0,0,0), h(1,0,0), f[0]), mix(h(0,1,0), h(1,1,0), f[0]), f[1]),
               mix(mix(h(0,0,1), h(1,0,1), f[0]), mix(h(0,1,1), h(1,1,1), f[0]), f[1]), f[2])

def fbm(p, octaves):
    v = 0; a = 0.5
    for o in range(octaves):
        v = v + a*noise(p*(2.03**o) + 17.7*o); a *= 0.55
    return v / sum(0.5*0.55**o for o in range(octaves))

def unit(v): v = np.array(v, np.float32); return v/np.linalg.norm(v)
core = unit([-0.30, -0.50, -0.81])                   # bright centre: in front of the map camera
normal = unit(np.cross(core, unit([1.0, 0.55, 0])))  # tilt of the band
side = unit(np.cross(normal, core))

img = np.zeros((H, W, 3), np.float32)
def col(r, g, b): return np.array([r, g, b], np.float32)/255
for y0 in range(0, H, 128):
    th = (np.arange(y0, y0+128)+0.5)/H*np.pi
    ph = ((np.arange(W)+0.5)/W-0.5)*2*np.pi
    st = np.sin(th)[:, None]
    d = np.stack([st*np.sin(ph), np.repeat(np.cos(th)[:, None], W, 1), -st*np.cos(ph)]).astype(np.float32)
    lat = np.tensordot(normal, d, 1); toward = np.tensordot(core, d, 1)
    lat = lat + (fbm(d*3.0, 4)-0.5)*0.16             # ragged edges
    near = np.clip((toward+1)/2, 0, 1)
    band = np.exp(-(lat/(0.095+0.10*near**3))**2)
    halo = np.exp(-(lat/0.30)**2)
    bulge = np.exp(-((1-toward)/0.075 + (lat/0.14)**2))
    clump = fbm(d*9.0 + 3, 5)
    light = band*(0.17+0.55*near**2)*(0.25+1.6*clump**2)
    c = light[..., None]*col(190, 185, 190) + (halo*(0.03+0.07*near**2))[..., None]*col(130, 140, 170)
    c += bulge[..., None]*col(255, 214, 150)*(0.55+0.8*clump[..., None])
    # dark dust lanes: warped noise, strongest along the middle line
    warp = np.stack([fbm(d*5.0+9, 4), fbm(d*5.0+31, 4), fbm(d*5.0+57, 4)])
    n = fbm(d*11.0 + warp*3.5, 6)
    dust = np.clip((n-0.455)*6.0, 0, 1)*np.exp(-((lat+0.012)/(0.05+0.035*near))**2)
    fine = np.clip((fbm(d*38.0 + warp*6, 4)-0.52)*5, 0, 1)*band
    k = np.clip(dust*0.92 + fine*0.45, 0, 0.95)[..., None]
    c = c*(1-k*col(215, 235, 255)) + (dust*band)[..., None]*col(30, 17, 8)
    pink = np.clip((fbm(d*16.0+80, 4)-0.66)*9, 0, 1)*band*near
    c += pink[..., None]*col(150, 60, 95)*0.2
    grain = noise(d*900.0)
    c *= (1 + (grain-0.5)*0.55*np.clip(band+bulge, 0, 1))[..., None]
    img[y0:y0+128] = c

img = img/(1+0.25*img)
BRIGHTNESS = 0.55   # galaxy brightness (stars are added after, unchanged)
img *= BRIGHTNESS

def stars(count, directions, rmin, rmax, lmin, lmax, power):
    z = directions
    lat = np.arccos(np.clip(z[:, 1], -1, 1))
    cx = (np.arctan2(z[:, 0], -z[:, 2])/(2*np.pi)+0.5)*W; cy = lat/np.pi*H
    tints = [col(255, 205, 165), col(255, 244, 230), col(255, 255, 255), col(190, 215, 255)]
    for x, y, s in zip(cx, cy, np.sin(lat)):
        m = rng.random()**power; r = rmin+(rmax-rmin)*m; L = lmin+(lmax-lmin)*m
        stretch = 1/max(s, 0.08); rx = int(2.5*r*stretch)+1; ry = int(2.5*r)+1
        ys = np.arange(max(int(y)-ry, 0), min(int(y)+ry+1, H)); xs = np.arange(int(x)-rx, int(x)+rx+1)
        g = np.exp(-(((xs+0.5-x)/(r*stretch))**2 + ((ys[:, None]+0.5-y)/r)**2))*L
        ix = np.ix_(ys, xs % W); img[ix] += g[..., None]*tints[rng.integers(4)]

def sphere(n):
    v = rng.normal(size=(n, 3)); return v/np.linalg.norm(v, axis=1)[:, None]
def along_band(n):
    a = rng.normal(0, 1.1, n); b = rng.normal(0, 0.09, n)
    v = np.cos(a)[:, None]*core + np.sin(a)[:, None]*side + b[:, None]*normal
    return v/np.linalg.norm(v, axis=1)[:, None]

stars(22000, sphere(22000), 0.55, 0.9, 0.10, 0.7, 4)
stars(30000, along_band(30000), 0.5, 0.8, 0.08, 0.6, 5)
stars(900, sphere(900), 0.9, 2.1, 0.5, 1.0, 5)
Image.fromarray((np.clip(img, 0, 1)*255+0.5).astype(np.uint8)).save(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "textures", "sky", "space_panorama.jpg"), quality=95)
