"""Bake the Orbit body's landmarks and the Qt software X-roll frames.

Run from any directory with Pillow installed. The real-time GPU shaders use
the same color-neutral body chart and projection; the software scene merely
looks up preprojected frames to keep older systems responsive.
"""
from math import asin, atan2, cos, exp, floor, pi, sin, sqrt, tau
from pathlib import Path

ART = Path(__file__).resolve().parents[1] / "qml-1.1.1"
TILE, COLS, FRAMES = 192, 12, 96
TILT_C, TILT_S = .923879533, .382683432

# Each storm is at a different body latitude and longitude. Large spots make
# movement visible in seconds; small asymmetric arms let the eye track it.
STORMS = (
    (.447, .409, .040, .056, .03, .82),
    (.546, .595, .030, .050, .35, .72),
    (.577, .273, .028, .041, .21, .76),
    (.879, .423, .039, .073, .63, .81),
    (.165, .644, .041, .046, .14, .77),
)


def body_point(x, y, z, c, s):
    a, b = TILT_C*x + TILT_S*y, TILT_C*y - TILT_S*x
    return a, c*b+s*z, c*z-s*b


def project(x, y, z, angle):
    a, b, c = body_point(x, y, z, cos(angle), sin(angle))
    return (.5+atan2(a,c)/tau) % 1, .5-asin(max(-1,min(1,b)))/pi


def sample(data, width, height, u, v):
    x = (u % 1)*width - .5
    y = max(0,min(height-1,v*height-.5))
    x1, y1 = floor(x), floor(y)
    dx, dy = x-x1, y-y1
    x0, nx = x1 % width, (x1+1) % width
    y0, ny = y1*width, min(height-1,y1+1)*width
    return round((1-dy)*((1-dx)*data[y0+x0]+dx*data[y0+nx])+dy*((1-dx)*data[ny+x0]+dx*data[ny+nx]))


def add_storms(source):
    from PIL import Image

    w,h = source.size
    result = bytearray(source.tobytes())
    for u, v, rx, ry, tilt, intensity in STORMS:
        for y in range(max(0,int((v-2*ry)*h)), min(h,int((v+2*ry)*h)+1)):
            for xx in range(int((u-3*rx)*w), int((u+3*rx)*w)+1):
                x = xx % w
                px,py = (xx/w-u)/rx,(y/h-v-tilt*(xx/w-u))/ry
                r2 = px*px+py*py
                if r2>3:
                    continue
                r = sqrt(r2)
                theta = atan2(py,px)
                # Bright cyclone rims, dark eye, and a wrapped spiral tail.
                eye = exp(-5.2*r2)
                curl = (.5+.5*cos(2*theta+5.6*r+.9))**3
                rim = exp(-((r-.62)/.20)**2)
                wake = .5+.5*cos(3*theta-7.3*r)
                strength = intensity*exp(-1.1*r2)
                storm = 47 + 135*rim + 98*curl + 46*wake - 36*eye
                i = y*w+x
                result[i]=round(min(255,max(0,(1-strength)*result[i]+strength*storm)))
    return Image.frombytes("L", (w,h), bytes(result))


def software_atlas(body):
    from PIL import Image

    w,h = body.size
    source = body.tobytes()
    all_frames = Image.new("L", (TILE*COLS,TILE*(FRAMES//COLS)),128)
    grid = []
    for y in range(TILE):
        for x in range(TILE):
            sx, sy = 2*(x+.5)/TILE-1, 1-2*(y+.5)/TILE
            square = sx*sx+sy*sy
            if square<1:
                grid.append((y*TILE+x, sx, sy, sqrt(1-square)))
    for turn in range(FRAMES):
        c,s = cos(turn*tau/FRAMES),sin(turn*tau/FRAMES)
        data=bytearray([128])*(TILE*TILE)
        for i,x,y,z in grid:
            a,b,d = body_point(x,y,z,c,s)
            data[i] = sample(source,w,h,.5+atan2(a,d)/tau,.5-asin(max(-1,min(1,b)))/pi)
        frame=Image.frombytes("L",(TILE,TILE),bytes(data))
        all_frames.paste(frame, (turn%COLS*TILE,turn//COLS*TILE))
    return all_frames


if __name__ == "__main__":
    from PIL import Image

    body = add_storms(Image.open(ART/"orbit-albedo.jpg").convert("L"))
    body.convert("RGB").save(ART/"orbit-spin-albedo.jpg", quality=93, optimize=True)
    software_atlas(body).save(ART/"orbit-roll-atlas.jpg", quality=91, optimize=True)
