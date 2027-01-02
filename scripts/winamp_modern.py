"""Draw the native Modern design as independent layers for the portable skin renderer.

Coordinates follow peiris/winamp PlayerView, Display and Windowshade (MIT).
The middle slice of the case extends horizontally. Keys keep their aspect.
"""
from PySide6.QtCore import QRectF
from PySide6.QtGui import QColor, QImage, QPainter
from PySide6.QtSvg import QSvgRenderer


def modern(out, preset, index, groups, tone):
    def tint(group, rgb):
        return tone(groups, group, QColor("#"+rgb).getRgb()[:3])

    def gradient(name, group, colors):
        stops = "".join(f'<stop offset="{i/(len(colors)-1)}" stop-color="{tint(group,c)}"/>'
                        for i,c in enumerate(colors))
        return f'<linearGradient id="{name}" x2="0%" y2="100%">{stops}</linearGradient>'

    defs = "".join([
        gradient("case","Backgrounds",["ffffff","dce0ea","a0a9bd","676f87","d6dbea","82899c"]),
        gradient("title","Titlebar",["657692","334367","131c35"]),
        gradient("screen","Display",["314e84","31508a","1a3872","274584","071b49"]),
        gradient("metal","Buttons",["ffffff","f9fbff","d9dfe9","808b9f","cfd3dd"]),
        gradient("pushed","ButtonsActive",["647491","96a3b8","f0f3fa"]),
        gradient("rail","ProgressBar",["101729","495474","9099ac"]),
    ])
    def box(x,y,w,h,r,fill,stroke="#161c2c",line=1):
        paint = fill if fill.startswith("#") else f"url(#{fill})"
        return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{paint}" stroke="{stroke}" stroke-width="{line}"/>'

    def text(x,y,label,size,color="#10131e"):
        return f'<text x="{x}" y="{y}" fill="{color}" font-family="Arial" font-weight="bold" font-size="{size}" text-anchor="middle">{label}</text>'

    def image(name,w,h,svg):
        renderer = QSvgRenderer(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}"><defs>{defs}</defs>{svg}</svg>'.encode())
        assert renderer.isValid(), name
        bitmap = QImage(round(w*3),round(h*3),QImage.Format_ARGB32_Premultiplied)
        bitmap.fill(0)
        with QPainter(bitmap) as painter:
            renderer.render(painter,QRectF(bitmap.rect()))
        filename = f"modern-{index}-{name}.webp"
        assert bitmap.save(str(out/filename),"WEBP",97)
        return filename

    def layout(shade):
        w,h = 425,30 if shade else 194
        parts,labels = [],[]
        def add(action,x,y,a,b,file="",pressed="",anchor="left",when=""):
            parts.append([action,x/w,y/h,a/w,b/h,file,pressed,when,0,anchor])
        case = box(.6,.6,w-1.2,h-1.2,8,"case")
        if not shade:
            case += box(.7,.7,423.6,21,6,"title")
            case += box(1,21,423,21,0,tint("Menubar","f4f6f9"))
            case += box(7,47,364,77,14,"metal","#515970",1.3)
            case += box(10,50,358,71,11,"screen","#0a122e",1.8)
            case += box(13,97,352,21,5,tint("DisplaySongtickerBG","102858"),line=0)
            case += box(10,134,301,9,4,"rail","#e6ebf4",1.1)
            case += box(188,156,236,36,9,"metal","#454f67")
            case += box(314,127,104,25,12,"metal","#515a74")
            case += box(28,9,146,4,2,"metal")+box(251,9,115,4,2,"metal")
        # Slice the empty housing only. Text, meter, switches and caps stay live.
        prefix = "shade" if shade else "main"
        for x,a,anchor in [(0,236,"left"),(236,8,"stretch"),(244,181,"right")]:
            art = image(prefix+anchor,a,h,f'<g transform="translate({-x},0)">{case}</g>')
            add("",x,0,a,h,art,anchor=anchor)

        def key(action,x,y,a,b,glyph,anchor="left",round_key=False):
            def draw(down):
                cap = box(1,1,a-2,b-2,(b-2)/2 if round_key else 2,"pushed" if down else "metal")
                if round_key:
                    cap = box(.6,.6,a-1.2,b-1.2,b/2,"rail","#f1f4ff") + box(2.4,2.4,a-4.8,b-4.8,b/2,"pushed" if down else "metal")
                size = min(13,b*.5)
                if glyph.startswith("M-") or glyph.startswith("M4"):
                    mark = f'<path d="{glyph}" fill="#11172b" transform="translate({a/2},{b/2+down}) scale({b/34})"/>'
                else:
                    mark = text(a/2,b/2+size*.34+down,glyph,size)
                return image(f"{prefix}-{action}-{x}-{down}",a,b,cap+mark)
            add(action,x,y,a,b,draw(0),draw(1),anchor)

        def slider(action,x,y,a,b,tw,th,anchor="left"):
            rail = image(prefix+action+"-rail",a,8,box(1,1,a-2,6,3,"rail","#f6f7ff"))
            cap = image(prefix+action+"-cap",tw,th,box(1,1,tw-2,th-2,th/2,"metal"))
            add(action,x,y,a,b,anchor=anchor)
            parts[-1].append(dict(thumb=cap,track=rail,pressed="",thumbW=tw/a,thumbH=th/b,
                                   trackW=1,trackH=8/b,frames=1,columns=1,opacity=1,
                                   knob=False,vertical=False,reverse=False))

        commands = [("previous","M-7 -6h3v12h-3z M6 -6L-4 0 6 6Z"),
                    ("play","M-5 -7L7 0 -5 7Z"),("pause","M-5 -6h4v12h-4z M1 -6h4v12h-4z"),
                    ("stop","M-6 -6h12v12h-12Z"),("next","M4 -6h3v12h-3z M-6 -6L4 0 -6 6Z")]
        for i,(action,glyph) in enumerate(commands):
            outer = i in (0,4)
            size = (20 if outer else 25) if shade else (30 if outer else 35)
            cx = (43+26*i) if shade else 23+36*i
            cy = 15 if shade else 168 if outer else 170
            key(action,cx-size/2,cy-size/2,size,size,glyph,round_key=True)
        key("mute",174 if shade else 195,5 if shade else 164,20 if shade else 22,20 if shade else 22,
            "M-10 -4h5l7 -6v20l-7 -6h-5Z M5 -2h7v4h-7Z",round_key=True)
        slider("volume",197 if shade else 221,9 if shade else 172,67 if shade else 99,15,20,11)
        key("menu",7,5,15,13,"≡")
        key("shade",390,5,14,13,"=","right")
        key("playlist",350,6 if shade else 129,31,19 if shade else 20,"PL","right",True)
        if shade:
            add("",268,4,78,22,image("mini-lcd",78,22,box(1,1,76,20,5,"screen")),anchor="right")
            labels.append(["{elapsed}",271/w,5/h,72/w,19/h,preset[3],True,"right"])
        else:
            add("menu",177,1,72,19,image("caption",72,19,text(36,15,"WINAMP",14,"#f4f6fe")))
            for x,a,action,label in [(6,25,"open","File"),(40,30,"play","Play"),(85,49,"config","Options"),
                                     (148,35,"menu","View"),(195,30,"info","Info")]:
                add(action,x,23,a,17,image("menu"+label,a,17,text(a/2,13,label,12,tint("MenubarText","171b21"))))
            key("minimize",375,5,14,13,"−","right")
            key("close",405,5,14,13,"×","right")
            key("open",318,129,30,20,"▲","right",True)
            key("library",382,129,32,20,"ML","right",True)
            key("config",332,173,42,17,"CFG","right",True)
            key("spectrum",377,32,40,24,"VIS","right",True)
            key("eq",377,68,29,21,"EQ","right",True)
            add("spectrum",257,61,89,30,anchor="right")
            add("",26,65,14,17,image("playing",14,17,'<path fill="#ffffff" d="M2 2L12 8 2 15Z"/>'),when="playing")
            add("",26,65,14,17,image("paused",14,17,box(2,2,3,13,0,"#ffffff",line=0)+box(8,2,3,13,0,"#ffffff",line=0)),when="!playing")
            add("",120,61,70,30,image("format",70,30,text(35,11,"PANDORA",10,preset[3])))
            labels += [["{elapsed}",43/w,56/h,72/w,37/h,preset[3],True],
                       ["{duration}",120/w,74/h,70/w,16/h,preset[3],True],
                       ["{song}",18/w,97/h,340/w,21/h,preset[3],False,"stretch"]]
            slider("seek",9,131,303,15,40,13,"stretch")
        return [w/h,labels,parts]
    aspect,labels,parts = layout(False)
    preset[1],preset[5],preset[6],preset[16] = aspect,labels,parts,layout(True)
    preset[7] = preset[8] = ""
