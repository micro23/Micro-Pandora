"""Compile peiris/winamp 40e8c165's declarative skin layers, without loading skin scripts.
Run with the upstream source directory as argument. See winamp/LICENSE.txt.
"""
import json
import math
import sys
from winamp_modern import modern
from pathlib import Path

from PySide6.QtCore import QRectF
from PySide6.QtGui import QColor, QGuiApplication, QImage, QPainter
from PySide6.QtSvg import QSvgRenderer

app = QGuiApplication([])
src = Path(sys.argv[1])
out = Path(__file__).resolve().parents[1] / "qml-1.1.1/winamp"
out.mkdir(exist_ok=True)
(out / "LICENSE.txt").write_bytes((src / "LICENSE").read_bytes())


def color(value):
    if isinstance(value, list):
        value = value[len(value)//2]
    return QColor(value).name()


def face(path, index):
    skin = json.loads(path.read_text())
    layout = skin["layout"]
    w,h = layout["size"]
    colors = skin["colors"]
    def ink(key, default):
        return color(colors.get(key,default))

    assets = {}
    def export(key, width, height):
        data = skin["art"].get(key)
        art = data.get("image") if isinstance(data,dict) else data
        if not art or art == "none":
            return ""
        if art in assets:
            return assets[art]
        asset = path.parent / art
        scale = min(3.0, 1000 / max(width,height))
        canvas = QImage(max(1,round(width*scale)),max(1,round(height*scale)), QImage.Format_ARGB32_Premultiplied)
        canvas.fill(0)
        painter = QPainter(canvas)
        painter.setRenderHint(QPainter.SmoothPixmapTransform)
        rect = QRectF(canvas.rect())
        if asset.suffix == ".svg":
            QSvgRenderer(str(asset)).render(painter,rect)
        else:
            image = QImage(str(asset))
            assert not image.isNull(),asset
            if isinstance(data,dict) and data.get("frames",1)>1:
                count = data["frames"]
                if image.width()/image.height() > width/height:
                    image = image.copy(0,0,image.width()//count,image.height())
                else:
                    image = image.copy(0,0,image.width(),image.height()//count)
            painter.drawImage(rect,image)
        painter.end()
        name = f"s{index:02}-{len(assets):02}.webp"
        assert canvas.save(str(out/name),"WEBP",94)
        assets[art] = name
        return name

    def control(key, part, width, height, compact):
        # Preserve the source dial, slider travel and all progress frames.
        knob = part.get("style") == "knob"
        vertical = part.get("vertical", False)
        tw, th = part.get("thumb", [width, height])
        depth = part.get("track", width if vertical else height)
        gw, gh = (depth, height) if vertical else (width, depth)
        prefix = f"control-{index:02}-{'strip' if compact else 'main'}-{key}"
        spec = dict(knob=knob, vertical=vertical, reverse=part.get("reverse", False),
                    thumbW=tw/width, thumbH=th/height, trackW=gw/width, trackH=gh/height,
                    opacity=part.get("opacity", 1), frames=1, columns=1)

        def sheet(role, name, w, h):
            data = skin["art"].get(name)
            if data is None:
                data = skin["art"].get(name.replace("."+key, ""))
            image = data.get("image") if isinstance(data, dict) else data
            if not image or image == "none":
                return ""
            count = data.get("frames", 1) if isinstance(data, dict) else 1
            assert 1 <= count <= 100 and (role == "track" or count == 1)
            # Pack tall source strips into a texture small enough for mobile GPUs.
            columns = min(range(1, count+1), key=lambda n: max(n*w, math.ceil(count/n)*h))
            rows = math.ceil(count/columns)
            scale = min(3, 1536/(columns*w), 1536/(rows*h), math.sqrt(900000/(columns*rows*w*h)))
            fw, fh = max(1, int(w*scale)), max(1, int(h*scale))
            if role == "track":
                spec.update(frames=count, columns=columns)
            source = path.parent/image
            if source.suffix == ".svg":
                svg = QSvgRenderer(str(source))
                assert svg.isValid(), source
                strip = QImage(fw, fh*count, QImage.Format_ARGB32_Premultiplied)
                strip.fill(0)
                with QPainter(strip) as painter:
                    svg.render(painter, QRectF(strip.rect()))
            else:
                strip = QImage(str(source))
            assert not strip.isNull() and strip.height() % count == 0, source
            frame = strip.height()//count
            atlas = QImage(fw*columns, fh*rows, QImage.Format_ARGB32_Premultiplied)
            atlas.fill(0)
            with QPainter(atlas) as painter:
                painter.setRenderHint(QPainter.SmoothPixmapTransform)
                for n in range(count):
                    painter.drawImage(QRectF((n%columns)*fw, (n//columns)*fh, fw, fh),
                                      strip, QRectF(0, n*frame, strip.width(), frame))
            file = f"{prefix}-{role}.webp"
            assert atlas.save(str(out/file), "WEBP", 98)
            return file

        spec["thumb"] = sheet("thumb", "thumb."+key, tw, th)
        spec["pressed"] = sheet("pressed", "thumb."+key+":pressed", tw, th)
        spec["track"] = "" if knob else sheet("track", "groove."+key, gw, gh)
        assert spec["thumb"] or spec["track"], (path, key)
        return spec

    def compile_layout(layout, compact=False):
        w, h = layout["size"]
        labels,parts = [],[]
        raw = [(key, {"frame":v} if isinstance(v,list) else v) for key,v in layout["parts"].items()]
        for key, part in sorted(raw,key=lambda item:item[1].get("layer",0)):
            when = part.get("when","")
            if when not in ("","active","!drawer","playing","!playing","!stopped","stereo"):
                continue
            x,y,a,b = part["frame"]
            if y >= h or a <= 0 or b <= 0:
                continue
            bounds = [round(v,6) for v in (x/w,y/h,a/w,b/h)]
            if key in ("clock","title") or key.startswith("text."):
                value = {"clock":"{elapsed}","title":"{song}"}.get(key,part.get("text",""))
                if not value or ("{" in value and value not in ("{title}", "{artist}", "{song}", "{elapsed}", "{duration}", "{remaining}")):
                    continue
                c = part.get("color", colors.get("displayText","#ffffff"))
                labels.append([value,*bounds,color(colors.get(str(c),c)),part.get("align")=="center"])
                continue
            data = skin["art"].get(key,{})
            spin = data.get("spin",0) if isinstance(data,dict) else 0
            if not isinstance(spin,(int,float)): spin=0
            action = part.get("action",key.split(".")[-1])
            if not compact and (key.startswith("transport.") or key.startswith("button.") and not index):
                action = key.split(".")[-1]
            if key.startswith("picture."): action = ""
            if key in ("seek","spectrum","cover","volume"): action = key
            normal = export(key,a,b)
            pushed = export(key+":pressed",a,b)
            if not normal and key not in ("seek","spectrum","cover","volume") and not key.startswith(("transport.","button.small")):
                continue
            parts.append([action,*bounds,normal,pushed,when,spin,key])
            if key in ("volume", "seek"):
                parts[-1].append(control(key, part, a, b, compact))
        if compact:
            strip = export("windowshade.player", w, h)
            if strip:
                parts.insert(0, ["", 0, 0, 1, 1, strip, "", "", 0, "windowshade.player"])
        return [w/h, labels, parts]

    _, labels, parts = compile_layout(layout)
    playlist = export("window.playlist",400,320) or export("window",400,320) or export("window.video",400,320)
    video = export("window.video",480,340) or playlist
    return [path.parent.name, w/h, ink("case","#28283d"),ink("displayText","#00ff00"),
            ink("progress","#ffd54a"),labels,parts,playlist,video,ink("list","#000000"),
            ink("listText","#00ff00"),ink("selection","#0000c6"),ink("selectionText","#ffffff"),
            ink("buttons","#bdced6"),ink("buttonText","#393942"),ink("display","#000000"),
            compile_layout(skin["windows"]["windowshade"], compact=True)]


def tone(groups, key, channels):
    # SkinTheme.swift Tone.apply
    r,g,b,gray,boost = groups.get(key,[0]*5)
    if gray:
        channels = [max(channels) if gray==1 else sum(channels)/3]*3
    if boost:
        channels = [127.5+c/2 for c in channels]
    return QColor(*(max(0,min(255,round(c*(1+gain/4096)))) for c,gain in zip(channels,[r,g,b]))).name()


def luminance(hex_color):
    rgb = QColor(hex_color).getRgbF()[:3]
    return sum(w*(x/12.92 if x <= .04045 else ((x+.055)/1.055)**2.4)
               for w,x in zip((.2126,.7152,.0722),rgb))


def palette(stops, ink):
    # Match SkinTheme.swift's legibility fallback across the whole menu face.
    levels = [luminance(stop) for stop in stops]
    def contrast(text):
        fg = luminance(text)
        return min((max(fg,bg)+.05)/(min(fg,bg)+.05) for bg in levels)
    if contrast(ink) < 3:
        ink = max(("#000000","#ffffff"), key=contrast)
    if contrast(ink) < 3:
        stops = [stops[1]]*3
        ink = "#000000" if levels[1] > .179 else "#ffffff"
    return [*stops,ink]


def desktop_menus():
    # The desktop popups have their own colors, independent of playlist rows.
    classic = json.loads((src/"apps/mac/Skins/Winamp Classic/skin.json").read_text())
    body = QColor(classic["colors"]["case"])
    surface = QColor(*(round(ch*.8+255*.2) for ch in body.getRgb()[:3])).name()
    result = {"Winamp Classic": palette([surface]*3,"#ffffff")}
    shades = {}
    for index,path in enumerate(sorted((src/"packages/skins").glob("*/skin.json")),1):
        spec = json.loads(path.read_text())
        colors = spec["colors"]
        strip = spec["art"].get("windowshade.playlist")
        if strip:
            image = path.parent / (strip["image"] if isinstance(strip,dict) else strip)
            assert image.suffix == ".webp" and not QImage(str(image)).isNull()
            name = f"playlist-{index:02}.webp"
            (out/name).write_bytes(image.read_bytes())
            shades[path.parent.name] = name
        bg = colors["menu"]
        stops = bg if isinstance(bg,list) else [bg]*3
        result[path.parent.name] = palette([color(x) for x in stops],color(colors["menuText"]))
    for item in [*themes, {"name":"Winamp Modern","groups":{}}]:
        g = item["groups"]
        stops = [tone(g,"Menubar",rgb) for rgb in ([244,246,250],[225,228,236],[203,210,223])]
        result[item["name"]] = palette(stops,tone(g,"MenubarText",[0,0,0]))
    assert len(result) == 74
    text = json.dumps(result,ensure_ascii=False,indent=2)
    (out.parent/"WinampMenus.js").write_text("// Generated by scripts/winamp_catalog.py\nvar palettes = "+text+"\nvar shades = "+json.dumps(shades,indent=2)+"\n")


themes = json.loads((src/"apps/mac/Assets/ColorThemes.json").read_text())
desktop_menus()
if "--menus-only" in sys.argv:
    sys.exit(0)

catalog = [face(src/"apps/mac/Skins/Winamp Classic/skin.json",0)]
for path in sorted((src/"packages/skins").glob("*/skin.json")):
    catalog.append(face(path,len(catalog)))
for item in [*themes, {"name":"Winamp Modern","groups":{}}]:
    g = item["groups"]
    preset = catalog[0].copy()
    preset[0] = item["name"]
    for i,group,rgb in [(2,"Backgrounds",[66,66,87]), (3,"DisplayElements",[229,240,255]),
                        (4,"Titlebar",[210,182,135]),(9,"ListBackground",[29,60,122]),
                        (10,"ListText",[245,248,255]),(11,"ListSelBackground",[60,66,118]),
                        (12,"ListTextSelected",[245,245,245]),(13,"Buttons",[180,183,190]),
                        (14,"ButtonText",[26,26,26]),(15,"Display",[11,32,70])]:
        preset[i] = tone(g,group,rgb)
    modern(out,preset,len(catalog),g,tone)
    # Display.swift paints the scrolling song separately from the clock.
    background = tone(g,"DisplaySongtickerBG",[16,40,88])
    ticker = tone(g,"DisplaySongticker",[255,255,255])
    song, = (field for field in preset[5] if field[0]=="{song}")
    song[5] = palette([background]*3,ticker)[3]
    catalog.append(preset)
assert len(catalog)==74
(out/"Catalog.js").write_text("var skins = "+json.dumps(catalog,ensure_ascii=False,separators=(",",":"))+"\n")
