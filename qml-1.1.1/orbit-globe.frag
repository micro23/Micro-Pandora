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
  float halo=exp(-abs(distance-radius)*27.)*(.14+.23*litEdge+.10*beat);
  float area=clamp(.5+.30*p.x+.16*p.y+.020*sin(p.y*13.+p.x*4.),0.,1.);
  vec3 mineral=texture(paletteStrip,vec2(area,.5)).rgb+vec3(.025);
  vec3 rimTone=mix(mineral,vec3(1.),.12);
  if (distance > radius+edgeWidth) {
    vec3 rim=rimTone*halo;
    fragColor=vec4(rim,halo)*qt_Opacity;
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
  vec3 dusk=mineral*(.065+.18*atlas);
  vec3 base=mix(dusk,lit,smoothstep(.05,.70,day))+mineral*ember*.095;
  // A few broad, asymmetric surface contours give small Apple displays a
  // clear rotational landmark. They are painted on the curving sphere, not
  // on the viewport, so they travel over the limb and emerge on the far side.
  if (uDrive.z > .5) {
    float seam = abs(surface.y + .14 * sin(longitude * 2. + .45) - .14);
    float seam2 = abs(dot(surface, normalize(vec3(.81,.22,.38))) + .18);
    float fine = 1. - smoothstep(.014,.062,min(seam,seam2));
    float band = smoothstep(.46,.75,atlas) - .34;
    float facing = .38 + .62 * smoothstep(0.,.65,n.z);
    vec3 cloudLight = mix(mineral, vec3(.85,.91,.99), .47);
    base *= 1. + .37 * band;
    base += cloudLight * fine * (.14 + .22 * day) * facing;
  }
  base+=rimTone*shoulder*(.13+.42*litEdge+.15*beat);
  float opaque=1.-smoothstep(radius-edgeWidth,radius+edgeWidth,distance);
  fragColor=vec4(base*opaque+rimTone*halo*(1.-opaque),opaque+halo*(1.-opaque))*qt_Opacity;
}
