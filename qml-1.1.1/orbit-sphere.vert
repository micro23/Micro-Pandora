#version 440
layout(location=0) in vec4 qt_Vertex;
layout(location=1) in vec2 qt_MultiTexCoord0;
layout(location=0) out vec2 materialUV;
layout(location=1) out vec3 cameraNormal;

layout(std140,binding=0) uniform buf {
  mat4 qt_Matrix;
  float qt_Opacity;
  vec4 sphereGeometry;
  vec2 globeSpin;
  vec4 glowColor;
};

void main() {
  // GridMesh supplies the UV topology of a genuine latitude/longitude sphere.
  float lon = (qt_MultiTexCoord0.x - .5) * 6.2831853072;
  float lat = (.5 - qt_MultiTexCoord0.y) * 3.1415926536;
  vec3 point = vec3(sin(lon) * cos(lat), sin(lat), cos(lon) * cos(lat));
  // Rotate every mesh vertex about the sphere's local X axis, then tilt
  // that axis in camera space. Every material coordinate stays on its vertex.
  vec3 rolled = vec3(point.x,
                      globeSpin.x * point.y - globeSpin.y * point.z,
                      globeSpin.y * point.y + globeSpin.x * point.z);
  vec3 view = vec3(.923879533 * rolled.x - .382683432 * rolled.y,
                   .382683432 * rolled.x + .923879533 * rolled.y, rolled.z);
  vec2 center = qt_Vertex.xy + sphereGeometry.xy * (1. - 2. * qt_MultiTexCoord0);
  vec2 screen = center + sphereGeometry.z * vec2(view.x, -view.y);
  gl_Position = qt_Matrix * vec4(screen, 0., 1.);
  materialUV = qt_MultiTexCoord0;
  cameraNormal = view;
}
