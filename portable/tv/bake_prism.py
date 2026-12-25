"""Bake the shared glass optics with OpenGL 3.3. The moving rays stay live on TV.

Run python3 portable/tv/bake_prism.py with the desktop PySide6 environment
when changing the shared Prism geometry. A normal APK build uses the shipped
texture and requires neither a window system nor a desktop GPU.
"""
from pathlib import Path
import json

from PySide6.QtGui import QGuiApplication, QOffscreenSurface, QOpenGLContext, QSurfaceFormat
from PySide6.QtOpenGL import (
    QOpenGLFramebufferObject, QOpenGLShader, QOpenGLShaderProgram, QOpenGLVertexArrayObject,
)

TV = Path(__file__).resolve().parent
ROOT = TV.parents[1]
PANEL = json.loads((ROOT / "manifest.json").read_text())["entryPoints"]["panel"]
SHARED = (ROOT / PANEL).with_name("prism-beam.frag")


def bake():
    app = QGuiApplication([])
    fmt = QSurfaceFormat()
    fmt.setVersion(3, 3)
    fmt.setProfile(QSurfaceFormat.CoreProfile)
    ctx = QOpenGLContext()
    ctx.setFormat(fmt)
    if not ctx.create():
        raise RuntimeError("Need OpenGL 3.3 to bake Prism")
    surface = QOffscreenSurface()
    surface.setFormat(ctx.format())
    surface.create()
    if not ctx.makeCurrent(surface):
        raise RuntimeError("Could not activate offscreen surface")
    gl = ctx.functions()
    vao = QOpenGLVertexArrayObject()
    vao.create()
    vao.bind()
    program = QOpenGLShaderProgram()
    vertex = """#version 330 core
out vec2 qt_TexCoord0;
void main() {
    vec2 p=vec2(float((gl_VertexID<<1)&2),float(gl_VertexID&2));
    qt_TexCoord0=vec2(p.x,1.-p.y);
    gl_Position=vec4(p*2.-1.,0.,1.);
}"""
    shared = SHARED.read_text().split("};", 1)[1].split("void main() {", 1)[0]
    fragment = """#version 330 core
in vec2 qt_TexCoord0;
out vec4 fragColor;
const vec4 music=vec4(.65,0.,2.61,0.);
const vec4 spread=vec4(0.), lowerBands=vec4(0.), upperBands=vec4(0.);
const vec4 lowTravel=vec4(0.), highTravel=vec4(0.), lowAttack=vec4(0.), highAttack=vec4(0.);
""" + shared + (TV / "prism-glass.glsl").read_text()
    if not (program.addShaderFromSourceCode(QOpenGLShader.Vertex, vertex)
            and program.addShaderFromSourceCode(QOpenGLShader.Fragment, fragment)
            and program.link() and program.bind()):
        raise RuntimeError(program.log())
    side = 1024
    target = QOpenGLFramebufferObject(side, side)
    if not target.bind():
        raise RuntimeError("Prism framebuffer unavailable")
    gl.glViewport(0, 0, side, side)
    gl.glDrawArrays(0x0004, 0, 3)  # GL_TRIANGLES
    if gl.glGetError() or not target.toImage().save(str(TV / "prism-plate.png")):
        raise RuntimeError("Could not render Prism plate")
    target.release()
    program.release()
    vao.release()
    ctx.doneCurrent()


if __name__ == "__main__":
    bake()
