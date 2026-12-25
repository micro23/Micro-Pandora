#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
  mat4 qt_Matrix;
  float qt_Opacity;
  vec4 uDrive;
  float uPixel;
  vec2 globeSpin;
};
layout(binding=1) uniform sampler2D uAtmosphere;
layout(binding=2) uniform sampler2D paletteStrip;
void main(){
  vec2 p=(vec2(qt_TexCoord0.x,1.-qt_TexCoord0.y)*2.-1.)*1.22;
  float distance=length(p);
  float beat=uDrive.y;
  float radius=.935 + .024*beat;
  float edgeWidth=max(uPixel,1.14*fwidth(distance));
  float litEdge=smoothstep(-.35,.65,dot(normalize(p+vec2(.0001)), vec2(-.64,.77)));
  float halo=exp(-abs(distance-radius)*27.)*(.23+.43*litEdge+.10*beat);
  float area=clamp(.5+.30*p.x+.16*p.y+.020*sin(p.y*13.+p.x*4.),0.,1.);
  vec3 mineral=texture(paletteStrip,vec2(area,uDrive.w > .5 ? .875 : .5)).rgb+vec3(.025);
  vec3 rimTone=mix(mineral,vec3(.52,.95,1.),.56);
  if (distance > radius+edgeWidth) {
    vec3 rim=rimTone*halo;
    fragColor=vec4(rim,halo)*qt_Opacity;
    return;
  }
  if (uDrive.w > .5) {
    // The true 3D mesh provides the Apple planet. This pass is only its rim.
    float shell = halo * smoothstep(radius - edgeWidth, radius + edgeWidth, distance);
    fragColor = vec4(rimTone * shell, shell) * qt_Opacity;
    return;
  }
  vec2 v=p/radius;
  float z=sqrt(max(0.,1.-dot(v,v)));
  vec3 n=vec3(v,z);
  // Camera-space lighting stays on n. Only the atlas normal rolls
  // about the tilted local X axis at the center of this 3D sphere.
  vec3 local = vec3(.923879533*n.x+.382683432*n.y, .923879533*n.y-.382683432*n.x, n.z);
  vec3 surface = vec3(local.x, globeSpin.x*local.y+globeSpin.y*local.z,
                               globeSpin.x*local.z-globeSpin.y*local.y);
  float longitude = atan(surface.x, surface.z + 1e-7);
  float latitude = asin(clamp(surface.y,-1.,1.));
  float u = .50 + longitude*.159154943;
  vec2 uv = vec2(fract(u),.5-latitude*.318309886);
  vec3 cloud=texture(uAtmosphere,uv).rgb;
  float day=clamp(dot(n,vec3(-.66,.55,.51)),0.,1.);
  float ember=clamp(dot(n,vec3(.30,-.35,.15)),0.,1.);
  float shoulder=(1.-z)*(1.-z);
  // The texture supplies the storm shapes and fine contrast, not a fixed color.
  float atlas=dot(cloud,vec3(.299,.587,.114));
  float streak=smoothstep(.31,.79,atlas);
  vec3 cloudTone=mix(mineral,mix(mineral,vec3(1.),.34),streak*.57);
  vec3 lit=cloudTone*(.24+.91*atlas)*(.28+day*1.02);
  vec3 dusk=mineral*(.075+.19*atlas)+rimTone*(.036+.11*ember);
  vec3 base=mix(dusk,lit,smoothstep(.05,.70,day))+mineral*ember*.095;
  base+=rimTone*shoulder*(.30+.74*litEdge+.15*beat);
  float opaque=1.-smoothstep(radius-edgeWidth,radius+edgeWidth,distance);
  fragColor=vec4(base*opaque+rimTone*halo*(1.-opaque),opaque+halo*(1.-opaque))*qt_Opacity;
}
