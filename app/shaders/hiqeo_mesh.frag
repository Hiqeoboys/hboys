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
  vec2 drift = vec2(0.032 * sin(a), 0.026 * cos(a));

  // Normalize aspect gently so elliptical blobs stay organic on wide & tall cards.
  float aspect = clamp(uSize.x / max(uSize.y, 1.0), 0.75, 2.2);
  vec2 aspectScale = vec2(sqrt(aspect), 1.0 / sqrt(aspect));

  // Base airy canvas (#F7F9FF) softly tinted by lightest palette highlight (uColor0).
  vec3 airyBase = vec3(0.9686, 0.9765, 1.0);
  vec3 col = mix(airyBase, uColor0, 0.36);

  // 1. Center to bottom-right: airy sky / glacier cyan field (uColor3).
  vec2 dRight = (uv - (vec2(0.68, 0.78) + drift * 0.7)) * aspectScale;
  vec2 eRight = vec2(
    dRight.x * 0.906 - dRight.y * 0.423,
    dRight.x * 0.423 + dRight.y * 0.906
  ) / vec2(0.56, 0.44);
  float wRight = exp(-1.55 * dot(eRight, eRight));
  col = mix(col, uColor3, clamp(wRight * 0.80, 0.0, 0.82));

  // 2. Mid-left: soft luminous lavender / mid-tone field (uColor1).
  vec2 dMid = (uv - (vec2(0.18, 0.46) - drift * 0.6)) * aspectScale;
  vec2 eMid = vec2(
    dMid.x * 0.940 + dMid.y * 0.342,
    -dMid.x * 0.342 + dMid.y * 0.940
  ) / vec2(0.48, 0.40);
  float wMid = exp(-1.60 * dot(eMid, eMid));
  col = mix(col, uColor1, clamp(wMid * 0.76, 0.0, 0.78));

  // 3. Bottom-left: vibrant cobalt / deep anchor field (uColor2).
  vec2 dDeep = (uv - (vec2(0.10, 0.92) + drift * 0.5)) * aspectScale;
  vec2 eDeep = vec2(
    dDeep.x * 0.848 - dDeep.y * 0.530,
    dDeep.x * 0.530 + dDeep.y * 0.848
  ) / vec2(0.54, 0.42);
  float wDeep = exp(-1.62 * dot(eDeep, eDeep));
  col = mix(col, uColor2, clamp(wDeep * 0.88, 0.0, 0.90));

  // 4. Top-left gentle accent bridge (uColor0).
  vec2 dTopLeft = (uv - vec2(0.24, 0.14)) * aspectScale / vec2(0.46, 0.32);
  float wTopLeft = exp(-1.80 * dot(dTopLeft, dTopLeft));
  col = mix(col, mix(uColor0, vec3(1.0), 0.35), clamp(wTopLeft * 0.42, 0.0, 0.42));

  // 5. Top & top-right pure soft white bloom (#FFFFFF) keeping text zone airy & clean.
  vec2 dBloom = (uv - vec2(0.84, 0.12)) * aspectScale / vec2(0.62, 0.46);
  float wBloomTR = exp(-1.45 * dot(dBloom, dBloom));
  float wBloomTop = smoothstep(0.48, 0.0, uv.y) * 0.62;
  float whiteBloom = clamp(wBloomTR * 0.88 + wBloomTop * 0.72, 0.0, 0.94);
  col = mix(col, vec3(1.0), whiteBloom);

  // 6. Diagonal prism light rays (~39 deg) cutting from top-center toward bottom-right.
  const float CS = 0.77714596;
  const float SN = 0.62932039;
  vec2 rayOrigin = (uv - vec2(0.48, 0.16)) * aspectScale;
  vec2 ray = vec2(rayOrigin.x * CS + rayOrigin.y * SN, -rayOrigin.x * SN + rayOrigin.y * CS);

  float rayEnvelope = smoothstep(-0.30, 0.18, ray.y) * smoothstep(1.15, 0.12, ray.y);
  float beamPrimary = exp(-pow((ray.x - 0.02) / 0.135, 2.0)) * rayEnvelope;
  float beamSecondary = exp(-pow((ray.x - 0.25) / 0.165, 2.0)) * rayEnvelope * 0.72;
  float beamTertiary = exp(-pow((ray.x + 0.19) / 0.125, 2.0)) * rayEnvelope * 0.48;
  float rayMask = clamp(beamPrimary * 0.30 + beamSecondary * 0.24 + beamTertiary * 0.20, 0.0, 0.45);

  vec3 prismRayColor = mix(vec3(1.0), mix(uColor3, vec3(1.0), 0.75), 0.28);
  col = mix(col, prismRayColor, rayMask);

  // Gentle saturation preservation in bright airy blends.
  float avgLuma = srgbLuma(col);
  col = clamp(mix(vec3(avgLuma), col, 1.06), 0.0, 1.0);

  // WCAG AA dark-ink contrast protection across text areas (#0B1020 / #1E293B).
  float lum = linearLuma(col);
  float safeLift = smoothstep(0.38, 0.10, lum) * 0.36 * uIsBright;
  vec3 safeTint = mix(uColor2, airyBase, 0.72);
  col = mix(col, safeTint, safeLift);

  if (uIsBright < 0.5) {
    float darkDepth = 0.20;
    col = mix(col, col * 0.45 + vec3(0.01, 0.02, 0.05), darkDepth);
    float jewelLum = linearLuma(col);
    const float maxJewelLum = 0.105;
    if (jewelLum > maxJewelLum) {
      col *= pow(maxJewelLum / jewelLum, 1.0 / 2.2);
    }
  }

  // Subtle 8-bit dithering to eliminate banding on AMOLED displays.
  float dither = (hash21(FlutterFragCoord().xy) - 0.5) * (1.5 / 255.0);
  col = clamp(col + vec3(dither), 0.0, 1.0);

  fragColor = vec4(col, 1.0);
}
