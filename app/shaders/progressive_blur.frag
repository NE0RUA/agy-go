// Continuous per-pixel variable-radius progressive backdrop blur for Impeller
// (ui.ImageFilter.shader inside BackdropFilterLayer).
// Adaptive-ring Gaussian sampling with Interleaved Gradient Noise rotation:
// scales from 1 tap -> 9 taps -> 23 taps depending on pixel blur radius so
// clear transitions stay smooth while keeping GPU memory bandwidth low at 120Hz.

#version 460 core

#include <flutter/runtime_effect.glsl>

precision highp float;

// Engine-populated backdrop texture dimensions in physical pixels.
uniform vec2 u_size;
// Physical-px coordinate of the clear edge (progress = 0).
uniform float u_start;
// Physical-px coordinate of the maximally blurred edge (progress = 1).
uniform float u_end;
// 0.0 = vertical (Y), 1.0 = horizontal (X).
uniform float u_axis;
// Maximum blur disk radius in physical pixels (~2.0 * sigma * dpr).
uniform float u_max_radius;
// Engine-populated backdrop texture.
uniform sampler2D u_texture;

out vec4 frag_color;

float ign(vec2 p) {
  return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

vec4 sampleBackdrop(vec2 uv) {
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return texture(u_texture, uv);
}

void main() {
  vec2 fc = FlutterFragCoord().xy;
  vec2 inv_size = 1.0 / max(u_size, vec2(1.0));
  vec2 half_px = 0.5 * inv_size;
  vec2 uv = clamp(fc * inv_size, half_px, 1.0 - half_px);

  float coord = (u_axis < 0.5) ? fc.y : fc.x;
  float span = u_end - u_start;
  float t = (abs(span) >= 0.5) ? clamp((coord - u_start) / span, 0.0, 1.0) : 0.0;
  // Smooth ease-in power ramp (zero value & zero slope at t = 0).
  float radius = (abs(span) >= 0.5 && u_max_radius > 0.25)
      ? u_max_radius * pow(t, 2.2)
      : 0.0;

  vec4 sum = sampleBackdrop(uv);
  float total_w = 1.0;

  if (radius >= 0.25 && radius < 4.5) {
    // Low-radius band: single IGN-rotated ring (8 taps + center = 9 taps total).
    float angle0 = ign(fc) * 6.2831853;
    float r = radius * 0.65;
    float w = 0.65;
    for (int i = 0; i < 8; i++) {
      float a = angle0 + float(i) * 0.78539816;
      vec2 o = vec2(cos(a), sin(a)) * r * inv_size;
      sum += sampleBackdrop(clamp(uv + o, half_px, 1.0 - half_px)) * w;
      total_w += w;
    }
  } else if (radius >= 4.5) {
    float angle0 = ign(fc) * 6.2831853;
    // Ring 1: inner Gaussian ring (r = 0.36 * radius, 8 taps).
    {
      float r = radius * 0.36;
      float w = 0.78;
      for (int i = 0; i < 8; i++) {
        float a = angle0 + float(i) * 0.78539816;
        vec2 o = vec2(cos(a), sin(a)) * r * inv_size;
        sum += sampleBackdrop(clamp(uv + o, half_px, 1.0 - half_px)) * w;
        total_w += w;
      }
    }
    // Ring 2: outer Gaussian ring (r = 0.85 * radius, 14 taps; 23 taps total).
    {
      float r = radius * 0.85;
      float w = 0.34;
      for (int i = 0; i < 14; i++) {
        float a = angle0 + 0.22439948 + float(i) * 0.44879895;
        vec2 o = vec2(cos(a), sin(a)) * r * inv_size;
        sum += sampleBackdrop(clamp(uv + o, half_px, 1.0 - half_px)) * w;
        total_w += w;
      }
    }
  }

  frag_color = sum / total_w;
}
