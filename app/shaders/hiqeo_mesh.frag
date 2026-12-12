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

float srgbLuma(vec3 c) {
  return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

float linearLuma(vec3 c) {
  vec3 lin = pow(clamp(c, 0.0, 1.0), vec3(2.2));
  return dot(lin, vec3(0.2126, 0.7152, 0.0722));
}

void main() {
  const float TWO_PI = 6.28318530718;
  float a = uPhase * TWO_PI;

  vec2 uv = FlutterFragCoord().xy / max(uSize, vec2(1.0));
  vec2 st = uv - 0.5;

  // Mild aspect normalization so wide cards keep crisp diagonal silk ribbons.
  float aspect = clamp(uSize.x / max(uSize.y, 1.0), 0.75, 2.1);
  float invSqrtAspect = inversesqrt(aspect);
  vec2 asp = vec2(st.x * (aspect * invSqrtAspect), st.y * invSqrtAspect);

  // Diagonal silk flow basis rotated ~38 deg.
  const float CS = 0.78801075;
  const float SN = 0.61566148;
  vec2 diag = vec2(asp.x * CS + asp.y * SN, -asp.x * SN + asp.y * CS);

  // Two-stage seamless periodic domain warp (integer harmonics of TWO_PI: phase 0.0 == 1.0).
  vec2 q = vec2(
    0.125 * sin(diag.y * 3.8 + a) + 0.065 * cos(diag.x * 2.7 - a),
    0.105 * cos(diag.x * 3.4 + a) + 0.055 * sin(diag.y * 3.1 + a)
  );
  vec2 warped = diag + q;
  vec2 r = vec2(
    0.075 * sin(warped.y * 5.2 - a + 1.1) + 0.038 * cos(warped.x * 4.4 + a),
    0.068 * cos(warped.x * 4.9 + a + 0.7) + 0.035 * sin(warped.y * 4.1 - a)
  );
  vec2 p = warped + r;

  // Identify brightest hue dynamically to bridge transitions without muddy gray centers.
  vec3 brightestHue = uColor0;
  float maxHueLum = srgbLuma(uColor0);
  float l1 = srgbLuma(uColor1);
  float l2 = srgbLuma(uColor2);
  float l3 = srgbLuma(uColor3);
  if (l1 > maxHueLum) {
    brightestHue = uColor1;
    maxHueLum = l1;
  }
  if (l2 > maxHueLum) {
    brightestHue = uColor2;
    maxHueLum = l2;
  }
  if (l3 > maxHueLum) {
    brightestHue = uColor3;
  }

  // Four anisotropic directional silk ribbon fields with organic drift.
  vec2 c0 = vec2(-0.24 + 0.08 * sin(a + 0.40), -0.27 + 0.07 * cos(a + 0.25));
  vec2 c1 = vec2( 0.05 + 0.09 * cos(a + 1.35), -0.05 + 0.08 * sin(a + 0.95));
  vec2 c2 = vec2( 0.28 + 0.08 * sin(a + 2.55),  0.14 + 0.07 * cos(a + 2.10));
  vec2 c3 = vec2(-0.12 + 0.09 * cos(a + 3.90),  0.31 + 0.08 * sin(a + 3.50));

  const vec2 aniso = vec2(0.78, 1.48);
  vec2 d0 = (p - c0) * aniso;
  vec2 d1 = (p - c1) * aniso;
  vec2 d2 = (p - c2) * aniso;
  vec2 d3 = (p - c3) * aniso;

  float mod0 = 0.88 + 0.12 * sin(p.y * 5.2 + a + 0.3);
  float mod1 = 0.88 + 0.12 * cos(p.y * 4.8 - a + 1.5);
  float mod2 = 0.88 + 0.12 * sin(p.x * 4.4 + a + 2.4);
  float mod3 = 0.88 + 0.12 * cos(p.x * 4.6 - a + 3.7);

  float w0 = exp(-3.5 * dot(d0, d0)) * mod0 * mix(1.0, 1.32, uIsBright);
  float w1 = exp(-3.2 * dot(d1, d1)) * mod1 * mix(1.0, 1.24, uIsBright);
  float w2 = exp(-3.7 * dot(d2, d2)) * mod2;
  float w3 = exp(-3.8 * dot(d3, d3)) * mod3;

  float wSum = max(w0 + w1 + w2 + w3, 0.0001);
  vec3 col = (uColor0 * w0 + uColor1 * w1 + uColor2 * w2 + uColor3 * w3) / wSum;

  // Keep chroma lively so blended colors never turn flat/muddy.
  float avgLuma = srgbLuma(col);
  col = clamp(mix(vec3(avgLuma), col, mix(1.08, 1.07, uIsBright)), 0.0, 1.0);

  // Luminous bridge veil in multi-hue overlap zones prevents complementary gray-out.
  float maxW = max(max(w0, w1), max(w2, w3));
  float dominance = maxW / wSum;
  float bridgeMask = smoothstep(0.64, 0.30, dominance);
  vec3 bridgeTint = mix(
    mix(brightestHue, vec3(1.0), 0.18),
    mix(brightestHue, vec3(0.98, 0.99, 1.0), 0.62),
    uIsBright
  );
  col = mix(col, bridgeTint, bridgeMask * mix(0.16, 0.34, uIsBright));

  // Layered optical diagonal silk folds / light pleats.
  float foldWave1 = 0.5 + 0.5 * sin(p.y * 9.2 + p.x * 2.1 + a);
  float foldWave2 = 0.5 + 0.5 * cos(p.y * 5.6 - p.x * 2.9 - a);
  float silkCrest = pow(foldWave1, 2.4) * 0.66 + pow(foldWave2, 2.0) * 0.34;
  float silkTrough = smoothstep(0.42, 0.04, foldWave1);

  vec3 crestTint = mix(
    mix(brightestHue, vec3(0.94, 0.97, 1.0), 0.25),
    mix(brightestHue, vec3(1.0), 0.72),
    uIsBright
  );
  col = mix(col, crestTint, silkCrest * mix(0.11, 0.19, uIsBright));
  col = mix(col, col * 0.84, silkTrough * mix(0.32, 0.14, uIsBright));

  // Sweeping luminous corner & top-edge glow matching reference silk cards.
  vec2 tlDelta = uv - vec2(0.13, 0.09);
  vec2 trDelta = uv - vec2(0.86, 0.11);
  float tlSweep = exp(-3.8 * dot(tlDelta, tlDelta));
  float trSweep = exp(-4.2 * dot(trDelta, trDelta));
  float topEdgeSweep = smoothstep(0.46, 0.0, uv.y) * 0.20;
  float cornerGlow = clamp(tlSweep * 0.72 + trSweep * 0.56 + topEdgeSweep, 0.0, 1.0);
  vec3 cornerTint = mix(
    mix(brightestHue, vec3(0.96, 0.98, 1.0), 0.35),
    vec3(0.99, 0.99, 1.0),
    uIsBright
  );
  col = mix(col, cornerTint, cornerGlow * mix(0.09, 0.34, uIsBright));

  // Soft edge inner bloom vignette: brighter edge rim in Dark Mode, velvety jewel depth in Light Mode.
  float edgeDist = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
  float innerRim = smoothstep(0.12, 0.0, edgeDist);
  col = mix(
    col,
    mix(col * 0.78, mix(brightestHue, vec3(1.0), 0.65), uIsBright),
    innerRim * mix(0.18, 0.14, uIsBright)
  );

  // Strict WCAG AA text-contrast protection for Dark Mode (dark ink) and Light Mode (white ink).
  float lum = linearLuma(col);
  float brightLift = smoothstep(0.46, 0.12, lum) * 0.42 * uIsBright;
  vec3 safeBrightTint = mix(brightestHue, vec3(0.96, 0.98, 1.0), 0.78);
  col = mix(col, safeBrightTint, brightLift);

  // Preserve rich deep jewel saturation on Light Mode cards without muddy gray darkening.
  float darkDepth = 0.20 * (1.0 - uIsBright);
  col = mix(col, col * 0.45 + vec3(0.01, 0.02, 0.05), darkDepth);
  if (uIsBright < 0.5) {
    float jewelLum = linearLuma(col);
    const float maxJewelLum = 0.105;
    if (jewelLum > maxJewelLum) {
      col *= pow(maxJewelLum / jewelLum, 1.0 / 2.2);
    }
  }

  // Subtle dither to eliminate 8-bit color banding across smooth silk gradients.
  float dither = (hash21(FlutterFragCoord().xy) - 0.5) * (1.5 / 255.0);
  col = clamp(col + vec3(dither), 0.0, 1.0);

  fragColor = vec4(col, 1.0);
}
