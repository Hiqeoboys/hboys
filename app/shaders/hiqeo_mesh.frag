#version 460 core

#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uPhase;
uniform float uIsBright;
uniform vec3 uColor0;
uniform vec3 uColor1;
uniform vec3 uColor2;
uniform vec3 uColor3;

out vec4 fragColor;

float hash21(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

void main() {
  const float TWO_PI = 6.28318530718;
  float a = uPhase * TWO_PI;

  vec2 uv = FlutterFragCoord().xy / max(uSize, vec2(1.0));

  // Organic silk domain warp using seamless periodic harmonics (phase 0.0 == 1.0).
  vec2 warp = vec2(
    0.075 * sin(uv.y * 3.1 + a) + 0.045 * cos(uv.x * 2.4 - a),
    0.075 * cos(uv.x * 2.9 + a) + 0.045 * sin(uv.y * 2.6 + a)
  );
  vec2 p = uv + warp;

  // Four drifting Gaussian light fields anchored with bright silk hues near text zones.
  vec2 c0 = vec2(0.24 + 0.13 * sin(a + 0.30), 0.28 + 0.11 * cos(a + 0.50));
  vec2 c1 = vec2(0.45 + 0.14 * cos(a + 1.40), 0.56 + 0.12 * sin(a + 1.10));
  vec2 c2 = vec2(0.84 + 0.11 * sin(a + 2.60), 0.24 + 0.13 * cos(a + 2.20));
  vec2 c3 = vec2(0.76 + 0.13 * cos(a + 4.10), 0.84 + 0.11 * sin(a + 3.70));

  vec2 d0 = p - c0;
  vec2 d1 = p - c1;
  vec2 d2 = p - c2;
  vec2 d3 = p - c3;

  float w0 = exp(-2.9 * dot(d0, d0)) * mix(1.0, 1.38, uIsBright);
  float w1 = exp(-2.6 * dot(d1, d1)) * mix(1.0, 1.26, uIsBright);
  float w2 = exp(-3.4 * dot(d2, d2));
  float w3 = exp(-3.4 * dot(d3, d3));

  float wSum = max(w0 + w1 + w2 + w3, 0.0001);
  vec3 col = (uColor0 * w0 + uColor1 * w1 + uColor2 * w2 + uColor3 * w3) / wSum;

  // Flowing satin/silk specular sheen wave across diagonal contours.
  float sheen = smoothstep(0.32, 0.96, 0.5 + 0.5 * sin((p.x * 2.1 - p.y * 1.6) * 2.5 + a));
  vec3 sheenTint = mix((uColor1 + uColor2) * 0.55 + vec3(0.18), vec3(1.0), uIsBright);
  col = mix(col, sheenTint, sheen * mix(0.08, 0.14, uIsBright));

  // Protect WCAG AA text contrast across deep jewel accents on Dark Mode cards and
  // preserve velvety depth on Light Mode cards.
  vec3 linearCol = pow(clamp(col, 0.0, 1.0), vec3(2.2));
  float lum = dot(linearCol, vec3(0.2126, 0.7152, 0.0722));
  float brightLift = smoothstep(0.46, 0.12, lum) * 0.40 * uIsBright;
  col = mix(col, vec3(0.96, 0.98, 1.0), brightLift);

  float darkDepth = 0.22 * (1.0 - uIsBright);
  col = mix(col, vec3(0.02, 0.03, 0.07), darkDepth);

  // Subtle dither to eliminate 8-bit color banding across smooth gradients.
  float dither = (hash21(FlutterFragCoord().xy) - 0.5) * (1.5 / 255.0);
  col = clamp(col + vec3(dither), 0.0, 1.0);

  fragColor = vec4(col, 1.0);
}
