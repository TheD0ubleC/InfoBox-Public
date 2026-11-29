#version 320 es
precision highp float;
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec2 uTilt;
uniform float uFinish;
out vec4 fragColor;

float hash(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}

// Light moves in reflection space. The microscopic texture stays on the print.
void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec2 p = (uv - 0.5) * vec2(1.58, 1.0);
  vec2 reflected = p + vec2(0.68, 0.52) * uTilt;
  float across = dot(reflected, vec2(0.84, -0.54));
  float along = dot(reflected, vec2(0.54, 0.84));
  float softbox = exp(-5.8 * pow(abs(across + 0.32), 2.0)
                      -1.2 * pow(abs(along + 0.36), 2.0));
  float grain = hash(floor(uv * vec2(680.0, 430.0))) - 0.5;
  float light;
  float shade;
  vec3 illuminant = vec3(0.98, 0.987, 1.0);
  if (uFinish < 1.5) {
    // A clear laminate reflects the shape and feathered edges of the softbox.
    float window = (1.0 - smoothstep(0.095, 0.17, abs(across + 0.31)))
                 * (1.0 - smoothstep(0.31, 0.65, abs(along + 0.27)));
    light = 0.065 * softbox + 0.20 * window;
    shade = 0.055 * smoothstep(-0.2, 0.7, across);
  } else if (uFinish < 2.5) {
    // Broad diffuse light, broken up by fine, fixed granules.
    light = 0.13 * softbox + 0.075 * grain;
    shade = 0.042 * (1.0 - softbox) - 0.048 * grain;
    illuminant = vec3(1.0, 0.985, 0.96);
  } else {
    // A brushed finish spreads reflected light along the machining direction.
    float band = reflected.y + 0.21 * reflected.x;
    float mainLight = exp(-32.0 * pow(abs(band + 0.20), 2.0));
    float rimLight = exp(-65.0 * pow(abs(band - 0.49), 2.0));
    vec2 brush = uv * vec2(9.0, 620.0);
    vec2 cell = floor(brush);
    float fibre = mix(hash(cell), hash(cell + vec2(1.0, 0.0)),
                      smoothstep(0.0, 1.0, fract(brush.x))) - 0.5;
    light = 0.32 * mainLight + 0.15 * rimLight + 0.068 * fibre + 0.014 * grain;
    shade = 0.13 * exp(-19.0 * pow(abs(band - 0.13), 2.0)) - 0.032 * fibre;
  }
  // Premultiplied source-over preserves the ink colours of the underlying art.
  light = clamp(light, 0.0, 0.42);
  shade = clamp(shade, 0.0, 0.22);
  fragColor = vec4(illuminant * light, light + shade * (1.0 - light));
}
