#!/usr/bin/env python3
"""Generate Michael's branded Android launcher icon in all density buckets."""
from __future__ import annotations
import argparse
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

SIZES = {"mipmap-mdpi": 48, "mipmap-hdpi": 72, "mipmap-xhdpi": 96,
         "mipmap-xxhdpi": 144, "mipmap-xxxhdpi": 192}

def font(size: int):
    for path in ("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
                 "/usr/share/fonts/truetype/liberation2/LiberationSans-Bold.ttf"):
        try: return ImageFont.truetype(path, size)
        except OSError: pass
    return ImageFont.load_default()

def render_icon(size: int = 512) -> Image.Image:
    image=Image.new("RGB",(size,size))
    px=image.load(); cx,cy=size*.5,size*.43
    for y in range(size):
        for x in range(size):
            d=(((x-cx)**2+(y-cy)**2)**.5)/(size*.72); g=max(0.,1.-d)
            px[x,y]=(int(3+4*g),int(10+32*g),int(35+105*g))
    d=ImageDraw.Draw(image)
    d.ellipse((24,22,size-24,size-22),outline=(0,194,255),width=5)
    for x,y,r in [(70,82,4),(430,75,4),(455,245,3),(55,270,3),(390,38,2),(115,40,2)]:
        d.ellipse((x-r,y-r,x+r,y+r),fill=(120,235,255))
    # Antennae and illuminated side headphones.
    d.line((155,120,145,65),fill=(30,190,255),width=12); d.ellipse((130,48,160,78),fill=(110,245,255),outline="white",width=3)
    d.line((355,120,368,65),fill=(30,190,255),width=12); d.ellipse((353,48,383,78),fill=(110,245,255),outline="white",width=3)
    d.rounded_rectangle((54,155,135,310),radius=34,fill=(8,30,80),outline=(0,205,255),width=9)
    d.rounded_rectangle((377,155,458,310),radius=34,fill=(8,30,80),outline=(0,205,255),width=9)
    d.ellipse((75,195,116,270),outline=(0,225,255),width=8); d.ellipse((397,195,438,270),outline=(0,225,255),width=8)
    # Torso and chest emblem.
    d.rounded_rectangle((190,320,322,430),radius=36,fill=(13,28,66),outline=(0,180,255),width=5)
    d.rounded_rectangle((112,338,400,460),radius=58,fill=(220,238,255),outline=(35,145,255),width=8)
    d.rounded_rectangle((205,365,307,425),radius=22,fill=(5,25,75),outline=(0,210,255),width=5)
    d.text((256,395),"M",font=font(43),fill=(0,235,255),anchor="mm")
    # Robot face.
    d.rounded_rectangle((112,88,400,350),radius=100,fill=(235,245,255),outline=(35,155,255),width=9)
    d.rounded_rectangle((218,78,294,126),radius=17,fill=(5,24,75),outline=(0,205,255),width=5)
    d.text((256,102),"M",font=font(36),fill=(0,235,255),anchor="mm")
    d.arc((155,150,230,194),195,340,fill=(8,20,48),width=9); d.arc((282,150,357,194),195,340,fill=(8,20,48),width=9)
    for x in (195,317):
        d.ellipse((x-47,190,x+47,278),fill="white",outline=(8,28,70),width=6)
        d.ellipse((x-34,201,x+34,268),fill=(0,115,235),outline=(0,210,255),width=4)
        d.ellipse((x-24,210,x+24,260),fill=(2,10,32)); d.ellipse((x-11,214,x+2,228),fill="white")
    d.arc((205,260,307,328),10,170,fill=(5,25,65),width=12)
    d.arc((219,270,293,320),10,170,fill=(0,175,255),width=6)
    # Waving hand and palm M.
    d.rounded_rectangle((27,265,113,365),radius=35,fill=(235,245,255),outline=(0,170,255),width=6)
    for x,top in [(32,220),(53,204),(76,211),(96,235)]:
        d.rounded_rectangle((x,top,x+22,303),radius=11,fill=(240,248,255),outline=(15,35,75),width=3)
    d.ellipse((48,300,94,346),fill=(5,30,85),outline=(0,220,255),width=5)
    d.text((71,323),"M",font=font(27),fill=(0,235,255),anchor="mm")
    # Wordmark plate.
    d.rounded_rectangle((28,424,484,500),radius=34,fill=(3,15,55),outline=(0,190,255),width=6)
    f=font(52); box=d.textbbox((0,0),"Michael",font=f)
    if box[2]-box[0]>420: f=font(44)
    d.text((256,461),"Michael",font=f,fill=(245,251,255),anchor="mm",stroke_width=1,stroke_fill=(0,105,220))
    d.arc((42,430,470,492),185,350,fill=(0,225,255),width=3)
    return image

def generate(res_dir: Path, manifest_path: Path) -> list[Path]:
    res_dir.mkdir(parents=True,exist_ok=True); source=render_icon()
    outputs=[]
    for folder,pixels in SIZES.items():
        target=res_dir/folder; target.mkdir(parents=True,exist_ok=True)
        path=target/"ic_launcher.png"
        source.resize((pixels,pixels),Image.Resampling.LANCZOS).save(path,format="PNG",optimize=True)
        outputs.append(path)
    # Keep the full wordmark intact; use density-specific legacy bitmap icons.
    for folder in ("mipmap-anydpi-v26","mipmap-anydpi-v33"):
        for name in ("ic_launcher.xml","ic_launcher_monochrome.xml"):
            p=res_dir/folder/name
            if p.exists(): p.unlink()
    manifest=manifest_path.read_text(encoding="utf-8")
    if 'android:icon="@mipmap/ic_launcher"' not in manifest:
        manifest=manifest.replace("<application",' <application android:icon="@mipmap/ic_launcher"',1)
    manifest_path.write_text(manifest,encoding="utf-8")
    return outputs

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--res-dir",type=Path,required=True)
    p.add_argument("--manifest",type=Path,required=True)
    a=p.parse_args(); out=generate(a.res_dir,a.manifest)
    print("Generated Michael launcher icons: "+", ".join(str(x) for x in out))

if __name__=="__main__": main()
