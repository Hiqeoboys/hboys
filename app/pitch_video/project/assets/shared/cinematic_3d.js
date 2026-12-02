import * as THREE from '../vendor/three/three.module.js';
import { clamp01, lerp } from './config.js';

export function mulberry32(seed) {
  let a = seed >>> 0;
  return function () {
    a |= 0;
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

export function hashFloat(n) {
  const x = Math.sin(n * 127.1 + 311.7) * 43758.5453123;
  return x - Math.floor(x);
}

// Konversi titik GPX ke ruang dunia 3D sejajar persis dengan merbabu_dem_grid & merbabu_sat
export function gpxToWorldXZ(pt, worldSize = 14.0) {
  if (typeof pt.mapU === 'number' && typeof pt.mapV === 'number') {
    return {
      x: (pt.mapU - 0.5) * worldSize,
      z: (pt.mapV - 0.5) * worldSize,
    };
  }
  return {
    x: (pt.x - 0.5) * 7.6,
    z: (pt.y - 0.5) * 7.6,
  };
}

// Builder medan 3D Merbabu nyata (DEM + Citra Satelit Mapbox, fallback vegetasi hijau tropis Indonesia)
export function createMerbabuTerrain(
  merbabuData,
  { demGrid = null, satTexture = null, worldSize = 14.0 } = {}
) {
  const trackWorld = merbabuData.points.map((pt) => ({
    ...gpxToWorldXZ(pt, worldSize),
    ele: pt.ele,
    frac: pt.frac,
  }));
  const peakStop = trackWorld[trackWorld.length - 1];

  const hasDem = Boolean(demGrid && demGrid.hasMapbox && Array.isArray(demGrid.elevations) && demGrid.size > 2);
  const gridN = hasDem ? demGrid.size : 0;
  const eleArr = hasDem ? demGrid.elevations : null;
  const minEle = hasDem ? demGrid.minEle : 815;
  const maxEle = hasDem ? demGrid.maxEle : 3142;

  function heightAt(wx, wz) {
    if (hasDem) {
      const u = clamp01(wx / worldSize + 0.5);
      const v = clamp01(wz / worldSize + 0.5);
      const fx = u * (gridN - 1);
      const fy = v * (gridN - 1);
      const x0 = Math.floor(fx);
      const y0 = Math.floor(fy);
      const x1 = Math.min(gridN - 1, x0 + 1);
      const y1 = Math.min(gridN - 1, y0 + 1);
      const tx = fx - x0;
      const ty = fy - y0;

      const e00 = eleArr[y0 * gridN + x0];
      const e10 = eleArr[y0 * gridN + x1];
      const e01 = eleArr[y1 * gridN + x0];
      const e11 = eleArr[y1 * gridN + x1];

      const eTop = lerp(e00, e10, tx);
      const eBot = lerp(e01, e11, tx);
      const ele = lerp(eTop, eBot, ty);
      const norm = clamp01((ele - minEle) / Math.max(1, maxEle - minEle));
      return 0.06 + Math.pow(norm, 1.06) * 3.35;
    }

    // Fallback prosedural vulkanik tropis berlembah tajam
    let bestD2 = Infinity;
    let nearestEle = 1500;
    for (let i = 0; i < trackWorld.length; i += 2) {
      const p = trackWorld[i];
      const dx = wx - p.x;
      const dz = wz - p.z;
      const d2 = dx * dx + dz * dz;
      if (d2 < bestD2) {
        bestD2 = d2;
        nearestEle = p.ele;
      }
    }
    const normEle = clamp01((nearestEle - 1480) / (3142 - 1480));
    const dxPeak = wx - peakStop.x;
    const dzPeak = wz - peakStop.z;
    const rPeak = Math.sqrt(dxPeak * dxPeak + dzPeak * dzPeak);
    const ang = Math.atan2(dzPeak, dxPeak);
    const gullies = 0.28 * Math.sin(ang * 7.0 + rPeak * 0.45) + 0.16 * Math.cos(ang * 13.0);
    const volcanicCone = 3.1 * Math.exp(-rPeak / 3.8);
    const ridgeWeight = Math.exp(-bestD2 / 4.2);
    return Math.max(0.05, normEle * 1.45 * ridgeWeight + volcanicCone * 0.72 + gullies * clamp01(rPeak * 0.25));
  }

  const segs = 160;
  const geo = new THREE.PlaneGeometry(worldSize, worldSize, segs, segs);
  geo.rotateX(-Math.PI / 2);

  const pos = geo.attributes.position;
  for (let i = 0; i < pos.count; i++) {
    const wx = pos.getX(i);
    const wz = pos.getZ(i);
    pos.setY(i, heightAt(wx, wz));
  }
  geo.computeVertexNormals();

  const fallbackTex = (() => {
    const c = document.createElement('canvas');
    c.width = 4;
    c.height = 4;
    const ctx = c.getContext('2d');
    ctx.fillStyle = '#3b5c3e';
    ctx.fillRect(0, 0, 4, 4);
    const t = new THREE.CanvasTexture(c);
    t.colorSpace = THREE.SRGBColorSpace;
    return t;
  })();

  const uniforms = {
    uWorldLight: { value: 0.0 },
    uHasSat: { value: satTexture ? 1.0 : 0.0 },
    uSatMap: { value: satTexture || fallbackTex },
    uBeaconPos: { value: new THREE.Vector3(0, 1, 0) },
    uBeaconColor: { value: new THREE.Color(0xef4444) },
    uBeaconRadius: { value: 0.75 },
    uBeaconStrength: { value: 0.55 },
    uShockOrigin: { value: new THREE.Vector3(0, 1, 0) },
    uShockRadius: { value: -1.0 },
  };

  const mat = new THREE.ShaderMaterial({
    uniforms,
    vertexShader: /* glsl */ `
      varying vec3 vWorldPos;
      varying vec3 vNormal;
      varying vec2 vUv;
      void main() {
        vUv = uv;
        vec4 wp = modelMatrix * vec4(position, 1.0);
        vWorldPos = wp.xyz;
        vNormal = normalize(mat3(modelMatrix) * normal);
        gl_Position = projectionMatrix * viewMatrix * wp;
      }
    `,
    fragmentShader: /* glsl */ `
      uniform float uWorldLight;
      uniform float uHasSat;
      uniform sampler2D uSatMap;
      uniform vec3 uBeaconPos;
      uniform vec3 uBeaconColor;
      uniform float uBeaconRadius;
      uniform float uBeaconStrength;
      uniform vec3 uShockOrigin;
      uniform float uShockRadius;

      varying vec3 vWorldPos;
      varying vec3 vNormal;
      varying vec2 vUv;

      void main() {
        vec3 N = normalize(vNormal);
        vec3 V = normalize(cameraPosition - vWorldPos);

        // Dual directional lighting (warm tropical sun key + subtle forest rim)
        vec3 Lkey = normalize(mix(vec3(0.45, 0.72, 0.48), vec3(0.55, 0.80, 0.34), uWorldLight));
        vec3 Lrim = normalize(vec3(-0.72, 0.38, -0.58));

        float diffKey = max(dot(N, Lkey), 0.0);
        float diffRim = max(dot(N, Lrim), 0.0);
        float fresnel = pow(1.0 - max(dot(N, V), 0.0), 3.0);

        float hNorm = clamp(vWorldPos.y / 3.40, 0.0, 1.0);
        float slope = 1.0 - clamp(N.y, 0.0, 1.0);

        // Tekstur vegetasi tropis Merbabu (citra satelit nyata + reduksi awan tipis)
        vec3 rawSat = texture2D(uSatMap, vUv).rgb;
        float brightWhite = smoothstep(0.58, 0.88, min(rawSat.r, min(rawSat.g, rawSat.b)));
        vec3 satTropical = mix(rawSat, vec3(0.26, 0.40, 0.24), brightWhite * 0.76);

        vec3 procForest = mix(vec3(0.14, 0.32, 0.20), vec3(0.32, 0.47, 0.28), smoothstep(0.12, 0.82, hNorm));
        procForest = mix(procForest, vec3(0.38, 0.42, 0.34), smoothstep(0.35, 0.78, slope) * 0.48);
        vec3 tropicalAlbedo = mix(procForest, satTropical, uHasSat);

        // Obsidian night tropical palette
        vec3 obsTint = tropicalAlbedo * vec3(0.30, 0.56, 0.44) + vec3(0.025, 0.055, 0.070);
        vec3 obsCol = obsTint * (0.62 + 0.75 * diffKey);
        obsCol += vec3(0.06, 0.24, 0.17) * diffRim * 0.65;
        obsCol += vec3(0.08, 0.16, 0.22) * fresnel * 0.38;

        // Tropical daylight Indonesian mountain palette (tanpa salju putih di puncak)
        vec3 frostCol = tropicalAlbedo * (0.72 + 0.52 * diffKey);
        frostCol += vec3(0.95, 0.90, 0.72) * pow(diffKey, 3.0) * 0.14;
        frostCol += vec3(0.14, 0.36, 0.22) * diffRim * 0.18;
        frostCol = mix(frostCol, vec3(0.42, 0.56, 0.40), smoothstep(0.55, 0.95, hNorm) * 0.18);

        vec3 base = mix(obsCol, frostCol, uWorldLight);

        // Anti-aliased topographic contour lines
        float interval = 0.14;
        float hScaled = vWorldPos.y / interval;
        float f = abs(fract(hScaled - 0.5) - 0.5) / max(fwidth(hScaled), 0.0001);
        float contourLine = 1.0 - smoothstep(0.0, 1.40, f);
        float majorMask = step(0.85, fract(hScaled * 0.2 + 0.02));

        vec3 contourObs = mix(vec3(0.12, 0.48, 0.36), vec3(0.18, 0.88, 0.58), majorMask);
        vec3 contourFrost = mix(vec3(0.14, 0.28, 0.20), vec3(0.05, 0.48, 0.32), majorMask);
        vec3 contourCol = mix(contourObs, contourFrost, uWorldLight);
        float contourAlpha = mix(0.40 + 0.42 * majorMask, 0.14 + 0.18 * majorMask, uWorldLight);
        base = mix(base, contourCol, contourLine * contourAlpha);

        // Compact, sharp local beacon glow (diperkecil agar tidak membuat blob lebar)
        float dBeacon = length(vWorldPos - uBeaconPos);
        float beaconGlow = exp(-(dBeacon * dBeacon) / max(0.04, uBeaconRadius * 0.22)) * uBeaconStrength;
        base += uBeaconColor * beaconGlow * mix(0.62, 0.22, uWorldLight);

        // Expanding emerald confirmation shockwave ring
        if (uShockRadius > 0.0) {
          float dShock = abs(length(vWorldPos.xz - uShockOrigin.xz) - uShockRadius);
          float ring = smoothstep(0.32, 0.0, dShock) * exp(-uShockRadius * 0.14);
          base += vec3(0.24, 0.92, 0.58) * ring * 1.25;
        }

        // Far horizon atmospheric fog into Obsidian night or clean Alpine Frost sky (#EEF2F7)
        float distCam = length(cameraPosition - vWorldPos);
        float fogAmt = 1.0 - exp(-pow(distCam * mix(0.052, 0.040, uWorldLight), 2.0));
        vec3 fogCol = mix(vec3(0.024, 0.036, 0.068), vec3(0.933, 0.949, 0.969), uWorldLight);
        float radialFade = smoothstep(5.4, 7.6, length(vWorldPos.xz));
        base = mix(base, fogCol, clamp(max(fogAmt, radialFade), 0.0, 1.0));

        gl_FragColor = vec4(base, 1.0);
      }
    `,
  });

  const mesh = new THREE.Mesh(geo, mat);
  return { mesh, uniforms, heightAt, trackWorld, worldSize };
}

export function createShaderTrail(points3D, { radius = 0.045, baseColor = 0xf97316, tipColor = 0xfff3c4 } = {}) {
  const curve = new THREE.CatmullRomCurve3(points3D);
  const geo = new THREE.TubeGeometry(curve, 180, radius, 10, false);
  const uniforms = {
    uProgress: { value: 0.0 },
    uOpacity: { value: 1.0 },
    uWorldLight: { value: 0.0 },
    uBaseColor: { value: new THREE.Color(baseColor) },
    uTipColor: { value: new THREE.Color(tipColor) },
    uPulsePhase: { value: 0.0 },
  };

  const mat = new THREE.ShaderMaterial({
    uniforms,
    transparent: true,
    depthWrite: false,
    blending: THREE.NormalBlending,
    vertexShader: /* glsl */ `
      varying vec2 vUv;
      varying vec3 vNormal;
      varying vec3 vViewPos;
      void main() {
        vUv = uv;
        vec4 mv = modelViewMatrix * vec4(position, 1.0);
        vViewPos = -mv.xyz;
        vNormal = normalize(normalMatrix * normal);
        gl_Position = projectionMatrix * mv;
      }
    `,
    fragmentShader: /* glsl */ `
      uniform float uProgress;
      uniform float uOpacity;
      uniform float uWorldLight;
      uniform vec3 uBaseColor;
      uniform vec3 uTipColor;
      uniform float uPulsePhase;
      varying vec2 vUv;
      varying vec3 vNormal;
      varying vec3 vViewPos;

      void main() {
        if (vUv.x > uProgress + 0.004 || uOpacity <= 0.001) discard;
        float edge = 1.0 - smoothstep(uProgress - 0.02, uProgress + 0.002, vUv.x);
        float tipDist = abs(uProgress - vUv.x);
        float tipFlare = exp(-tipDist * 38.0) * step(0.005, uProgress);
        float wave = 0.84 + 0.16 * sin(vUv.x * 28.0 - uPulsePhase * 6.28318);
        vec3 N = normalize(vNormal);
        vec3 V = normalize(vViewPos);
        float rim = pow(max(dot(N, V), 0.0), 1.35);
        float core = 0.76 + 0.36 * rim;

        vec3 deepTone = uBaseColor * mix(1.22, 0.82, uWorldLight);
        vec3 highlightTone = mix(uTipColor, mix(uBaseColor, vec3(1.0), 0.35), uWorldLight);
        vec3 col = mix(deepTone * wave, highlightTone, clamp(tipFlare * 0.88 + rim * 0.18 * (1.0 - uWorldLight), 0.0, 1.0));
        float alpha = clamp(edge * core * uOpacity * (0.95 + tipFlare * 0.42), 0.0, 1.0);
        gl_FragColor = vec4(col, alpha);
      }
    `,
  });

  const mesh = new THREE.Mesh(geo, mat);
  return { mesh, curve, uniforms };
}

function createParticleTexture() {
  const size = 64;
  const c = document.createElement('canvas');
  c.width = size;
  c.height = size;
  const ctx = c.getContext('2d');
  const cx = size / 2;
  const grad = ctx.createRadialGradient(cx, cx, 0, cx, cx, cx);
  grad.addColorStop(0.0, 'rgba(255, 255, 255, 1.0)');
  grad.addColorStop(0.28, 'rgba(255, 244, 214, 0.92)');
  grad.addColorStop(0.62, 'rgba(251, 146, 60, 0.42)');
  grad.addColorStop(1.0, 'rgba(249, 115, 22, 0.0)');
  ctx.fillStyle = grad;
  ctx.fillRect(0, 0, size, size);
  const tex = new THREE.CanvasTexture(c);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.needsUpdate = true;
  return tex;
}

export function createTrailParticles(curve, count = 160, seed = 4219) {
  const rand = mulberry32(seed);
  const positions = new Float32Array(count * 3);
  const meta = [];

  for (let i = 0; i < count; i++) {
    const u = rand();
    const p = curve.getPointAt(u);
    meta.push({
      u,
      baseX: p.x + (rand() - 0.5) * 0.26,
      baseY: p.y + 0.04,
      baseZ: p.z + (rand() - 0.5) * 0.26,
      speed: 0.38 + rand() * 0.68,
      phase: rand() * Math.PI * 2,
      drift: 0.08 + rand() * 0.14,
    });
  }

  const geo = new THREE.BufferGeometry();
  geo.setAttribute('position', new THREE.BufferAttribute(positions, 3));

  const mat = new THREE.PointsMaterial({
    color: 0xfdba74,
    map: createParticleTexture(),
    size: 0.13,
    transparent: true,
    opacity: 0.0,
    blending: THREE.NormalBlending,
    depthWrite: false,
  });

  const points = new THREE.Points(geo, mat);

  function update(timeSec, activeProgress, opacity) {
    mat.opacity = opacity;
    if (opacity <= 0.005) return;
    const attr = geo.attributes.position;
    for (let i = 0; i < count; i++) {
      const m = meta[i];
      if (m.u > activeProgress) {
        attr.setXYZ(i, 999, -999, 999);
        continue;
      }
      const lift = ((timeSec * m.speed + m.phase) % 1.0) * 0.45;
      const swayX = Math.sin(timeSec * 2.1 + m.phase) * m.drift;
      const swayZ = Math.cos(timeSec * 1.7 + m.phase) * m.drift;
      attr.setXYZ(i, m.baseX + swayX, m.baseY + lift, m.baseZ + swayZ);
    }
    attr.needsUpdate = true;
  }

  return { points, mat, update };
}

function makeRoundedShape(w, h, r) {
  const shape = new THREE.Shape();
  const x0 = -w / 2;
  const y0 = -h / 2;
  shape.moveTo(x0 + r, y0);
  shape.lineTo(x0 + w - r, y0);
  shape.quadraticCurveTo(x0 + w, y0, x0 + w, y0 + r);
  shape.lineTo(x0 + w, y0 + h - r);
  shape.quadraticCurveTo(x0 + w, y0 + h, x0 + w - r, y0 + h);
  shape.lineTo(x0 + r, y0 + h);
  shape.quadraticCurveTo(x0, y0 + h, x0, y0 + h - r);
  shape.lineTo(x0, y0 + r);
  shape.quadraticCurveTo(x0, y0, x0 + r, y0);
  return shape;
}

function normalizeShapeUVs(geo, w, h) {
  const pos = geo.attributes.position;
  const uv = geo.attributes.uv;
  for (let i = 0; i < pos.count; i++) {
    const px = pos.getX(i);
    const py = pos.getY(i);
    uv.setXY(i, (px + w * 0.5) / w, (py + h * 0.5) / h);
  }
  uv.needsUpdate = true;
}

// Pencahayaan khusus agar rangka Burgundy memantulkan rim hangat di atas latar Obsidian
export function createPhoneLightingRig(scene) {
  const keyLight = new THREE.DirectionalLight(0xfff2e4, 2.5);
  keyLight.position.set(2.8, 11.5, 5.5);
  scene.add(keyLight);

  const roseRim = new THREE.DirectionalLight(0xfda4af, 3.6);
  roseRim.position.set(3.8, 7.2, -3.6);
  scene.add(roseRim);

  const amberRim = new THREE.DirectionalLight(0xfdba74, 2.5);
  amberRim.position.set(-4.2, 8.5, -2.5);
  scene.add(amberRim);

  const coolAmbient = new THREE.AmbientLight(0x94a3b8, 0.9);
  scene.add(coolAmbient);

  return { keyLight, roseRim, amberRim, coolAmbient };
}

// Model HP 3D menyerupai iPhone 18 Pro warna Burgundy (tanpa logo Apple & tanpa teks iPhone)
export function createBurgundyPhone3D() {
  const group = new THREE.Group();

  const W = 1.12;
  const H = 2.38;
  const R = 0.165;
  const D = 0.086;

  // 1. Rangka aluminium satin Burgundy dengan bevel presisi
  const outerShape = makeRoundedShape(W, H, R);
  const bodyGeo = new THREE.ExtrudeGeometry(outerShape, {
    depth: D,
    bevelEnabled: true,
    bevelThickness: 0.018,
    bevelSize: 0.015,
    bevelSegments: 5,
    curveSegments: 20,
  });
  bodyGeo.translate(0, 0, -D / 2);

  const burgundyAlumMat = new THREE.MeshStandardMaterial({
    color: 0x5c2234,
    metalness: 0.80,
    roughness: 0.29,
  });
  const bodyMesh = new THREE.Mesh(bodyGeo, burgundyAlumMat);
  group.add(bodyMesh);

  // 2. Panel kaca belakang sewarna Burgundy (matte metal-glass blend, bersih tanpa logo)
  const backGlassW = W - 0.036;
  const backGlassH = H - 0.036;
  const backGlassGeo = new THREE.ShapeGeometry(makeRoundedShape(backGlassW, backGlassH, R - 0.016), 18);
  backGlassGeo.rotateY(Math.PI);
  const backGlassMat = new THREE.MeshStandardMaterial({
    color: 0x451726,
    metalness: 0.26,
    roughness: 0.44,
  });
  const backGlassMesh = new THREE.Mesh(backGlassGeo, backGlassMat);
  backGlassMesh.position.z = -D / 2 - 0.019;
  group.add(backGlassMesh);

  // 3. Plateau kamera persegi panjang penuh khas iPhone Pro (bar lebar dengan 3 lensa safir)
  const plateauGroup = new THREE.Group();
  plateauGroup.position.set(0, 0.77, -D / 2 - 0.02);

  const platShape = makeRoundedShape(0.94, 0.44, 0.105);
  const platGeo = new THREE.ExtrudeGeometry(platShape, {
    depth: 0.026,
    bevelEnabled: true,
    bevelThickness: 0.008,
    bevelSize: 0.008,
    bevelSegments: 3,
    curveSegments: 16,
  });
  platGeo.rotateY(Math.PI); // mengarah keluar (-Z)
  const platMat = new THREE.MeshStandardMaterial({
    color: 0x4f1c2d,
    metalness: 0.76,
    roughness: 0.28,
  });
  const platMesh = new THREE.Mesh(platGeo, platMat);
  plateauGroup.add(platMesh);

  // 3 Lensa Kamera Pro (di sisi kiri-tengah plateau saat dilihat dari belakang)
  const bezelRingMat = new THREE.MeshStandardMaterial({
    color: 0x7c324a,
    metalness: 0.90,
    roughness: 0.20,
  });
  const lensBarrelMat = new THREE.MeshStandardMaterial({
    color: 0x05070b,
    metalness: 0.35,
    roughness: 0.38,
  });
  const sapphireLensMat = new THREE.MeshStandardMaterial({
    color: 0x10223d,
    metalness: 0.96,
    roughness: 0.07,
  });

  const lensCoords = [
    [-0.255, 0.102],
    [-0.255, -0.102],
    [-0.062, 0.0],
  ];
  for (const [lx, ly] of lensCoords) {
    const ring = new THREE.Mesh(new THREE.CylinderGeometry(0.082, 0.085, 0.026, 28), bezelRingMat);
    ring.rotation.x = Math.PI / 2;
    ring.position.set(lx, ly, -0.042);
    plateauGroup.add(ring);

    const barrel = new THREE.Mesh(new THREE.CylinderGeometry(0.066, 0.066, 0.028, 24), lensBarrelMat);
    barrel.rotation.x = Math.PI / 2;
    barrel.position.set(lx, ly, -0.045);
    plateauGroup.add(barrel);

    const glass = new THREE.Mesh(new THREE.CircleGeometry(0.052, 24), sapphireLensMat);
    glass.rotation.y = Math.PI;
    glass.position.set(lx, ly, -0.060);
    plateauGroup.add(glass);
  }

  // Flash LED & sensor LiDAR di sisi kanan plateau
  const flashDisc = new THREE.Mesh(
    new THREE.CircleGeometry(0.036, 20),
    new THREE.MeshBasicMaterial({ color: 0xfef3c7 })
  );
  flashDisc.rotation.y = Math.PI;
  flashDisc.position.set(0.305, 0.088, -0.036);
  plateauGroup.add(flashDisc);

  const lidarDisc = new THREE.Mesh(
    new THREE.CircleGeometry(0.032, 20),
    new THREE.MeshStandardMaterial({ color: 0x0b0f18, metalness: 0.7, roughness: 0.25 })
  );
  lidarDisc.rotation.y = Math.PI;
  lidarDisc.position.set(0.305, -0.088, -0.036);
  plateauGroup.add(lidarDisc);

  group.add(plateauGroup);

  // 4. Tombol samping aluminium Burgundy
  const btnSpecs = [
    { x: -W / 2 - 0.015, y: 0.44, h: 0.085 }, // Action button
    { x: -W / 2 - 0.015, y: 0.25, h: 0.16 }, // Vol +
    { x: -W / 2 - 0.015, y: 0.04, h: 0.16 }, // Vol -
    { x: W / 2 + 0.015, y: 0.20, h: 0.24 }, // Power
    { x: W / 2 + 0.012, y: -0.34, h: 0.17 }, // Camera Control flush
  ];
  for (const b of btnSpecs) {
    const bMesh = new THREE.Mesh(new THREE.BoxGeometry(0.018, b.h, 0.028), burgundyAlumMat);
    bMesh.position.set(b.x, b.y, 0);
    group.add(bMesh);
  }

  // 5. Bezel depan tipis seragam + layar membulat CanvasTexture 1080x2340
  const bezelGeo = new THREE.ShapeGeometry(makeRoundedShape(W - 0.016, H - 0.016, R - 0.008), 20);
  const bezelMesh = new THREE.Mesh(
    bezelGeo,
    new THREE.MeshStandardMaterial({ color: 0x05070b, metalness: 0.2, roughness: 0.22 })
  );
  bezelMesh.position.z = D / 2 + 0.0185;
  group.add(bezelMesh);

  const screenCanvas = document.createElement('canvas');
  screenCanvas.width = 1080;
  screenCanvas.height = 2340;
  const screenCtx = screenCanvas.getContext('2d');
  const screenTex = new THREE.CanvasTexture(screenCanvas);
  screenTex.colorSpace = THREE.SRGBColorSpace;
  screenTex.minFilter = THREE.LinearMipmapLinearFilter;
  screenTex.magFilter = THREE.LinearFilter;
  screenTex.anisotropy = 8;

  const screenW = W - 0.046;
  const screenH = H - 0.046;
  const screenGeo = new THREE.ShapeGeometry(makeRoundedShape(screenW, screenH, R - 0.022), 20);
  normalizeShapeUVs(screenGeo, screenW, screenH);
  const screenMesh = new THREE.Mesh(
    screenGeo,
    new THREE.MeshBasicMaterial({ map: screenTex })
  );
  screenMesh.position.z = D / 2 + 0.0205;
  group.add(screenMesh);

  // 6. Rim halo elips sangat halus (hanya untuk aksen tepi di latar Obsidian gelap)
  const glowCanvas = document.createElement('canvas');
  glowCanvas.width = 256;
  glowCanvas.height = 256;
  const gctx = glowCanvas.getContext('2d');
  const gGrad = gctx.createRadialGradient(128, 128, 22, 128, 128, 122);
  gGrad.addColorStop(0.0, 'rgba(225, 29, 72, 0.70)');
  gGrad.addColorStop(0.55, 'rgba(249, 115, 22, 0.28)');
  gGrad.addColorStop(1.0, 'rgba(249, 115, 22, 0.0)');
  gctx.fillStyle = gGrad;
  gctx.fillRect(0, 0, 256, 256);
  const glowTex = new THREE.CanvasTexture(glowCanvas);
  glowTex.colorSpace = THREE.SRGBColorSpace;

  const rimPlane = new THREE.Mesh(
    new THREE.PlaneGeometry(W + 0.62, H + 0.72),
    new THREE.MeshBasicMaterial({
      map: glowTex,
      transparent: true,
      opacity: 0.0,
      blending: THREE.AdditiveBlending,
      depthWrite: false,
    })
  );
  rimPlane.position.z = -D / 2 - 0.08;
  group.add(rimPlane);

  return { group, screenCanvas, screenCtx, screenTex, rimMat: rimPlane.material };
}

export const create3DPhone = createBurgundyPhone3D;

function roundRectPath(ctx, x, y, w, h, r) {
  ctx.beginPath();
  ctx.moveTo(x + r, y);
  ctx.lineTo(x + w - r, y);
  ctx.quadraticCurveTo(x + w, y, x + w, y + r);
  ctx.lineTo(x + w, y + h - r);
  ctx.quadraticCurveTo(x + w, y + h, x + w - r, y + h);
  ctx.lineTo(x + r, y + h);
  ctx.quadraticCurveTo(x, y + h, x, y + h - r);
  ctx.lineTo(x, y + r);
  ctx.quadraticCurveTo(x, y, x + r, y);
  ctx.closePath();
}

function drawAirplaneIcon(ctx, cx, cy, size, color) {
  ctx.save();
  ctx.translate(cx, cy);
  ctx.rotate(Math.PI / 4);
  const s = size / 24;
  ctx.fillStyle = color;
  ctx.beginPath();
  // Fuselage + swept wings + tailplane
  ctx.moveTo(0, -12 * s);
  ctx.lineTo(2.4 * s, -4 * s);
  ctx.lineTo(11 * s, 2.5 * s);
  ctx.lineTo(11 * s, 5.2 * s);
  ctx.lineTo(2.4 * s, 2.2 * s);
  ctx.lineTo(2.0 * s, 8.2 * s);
  ctx.lineTo(5.2 * s, 10.6 * s);
  ctx.lineTo(5.2 * s, 12.2 * s);
  ctx.lineTo(0, 10.6 * s);
  ctx.lineTo(-5.2 * s, 12.2 * s);
  ctx.lineTo(-5.2 * s, 10.6 * s);
  ctx.lineTo(-2.0 * s, 8.2 * s);
  ctx.lineTo(-2.4 * s, 2.2 * s);
  ctx.lineTo(-11 * s, 5.2 * s);
  ctx.lineTo(-11 * s, 2.5 * s);
  ctx.lineTo(-2.4 * s, -4 * s);
  ctx.closePath();
  ctx.fill();
  ctx.restore();
}

function drawGpsPinIcon(ctx, cx, cy, size, color) {
  ctx.save();
  ctx.translate(cx, cy);
  const s = size / 24;
  ctx.fillStyle = color;
  ctx.beginPath();
  ctx.arc(0, -3 * s, 7.2 * s, Math.PI, 0, false);
  ctx.quadraticCurveTo(7.2 * s, 4 * s, 0, 11 * s);
  ctx.quadraticCurveTo(-7.2 * s, 4 * s, -7.2 * s, -3 * s);
  ctx.closePath();
  ctx.fill();
  ctx.fillStyle = '#080B12';
  ctx.beginPath();
  ctx.arc(0, -3 * s, 2.7 * s, 0, Math.PI * 2);
  ctx.fill();
  ctx.restore();
}

// Merender rekaman/screenshot asli Hiqeo (720x1600 atau 540x1200) ke layar HP 1080x2340
// dengan status bar bersih (tanpa ikon perekam layar) + Dynamic Island + slot overlay opsional
export function drawCleanPhoneScreen(
  ctx,
  mediaImg,
  {
    statusScrim = 'gradient', // 'gradient' | 'solid'
    airplaneHighlight = 0, // 0..1 menonjolkan ikon Mode Pesawat saat Scene 3
    dimMap = 0, // 0..1 menggelapkan halus latar peta di balik kartu backtrack
    waypointPings = null, // [{ u, v, label, sublabel, color, progress }]
    backtrackCard = null, // { mode: 'offtrail'|'returned', pressAmount, rippleProgress }
    topPad = 0,
    screenZoom = 1,
    focusU = 0.5,
    focusV = 0.5,
    touchIndicator = null, // { u, v, press, ripple }
    hideHomeBar = false,
  } = {}
) {
  const W = 1080;
  const H = 2340;

  ctx.save();
  roundRectPath(ctx, 0, 0, W, H, 100);
  ctx.clip();

  ctx.fillStyle = '#080B12';
  ctx.fillRect(0, 0, W, H);

  ctx.save();
  if (screenZoom > 1.001) {
    const fx = focusU * W;
    const fy = topPad + focusV * (H - topPad);
    ctx.translate(fx, fy);
    ctx.scale(screenZoom, screenZoom);
    ctx.translate(-fx, -fy);
  }
  if (mediaImg && (mediaImg.naturalWidth > 0 || mediaImg.width > 0)) {
    const iw = mediaImg.naturalWidth || mediaImg.width;
    const ih = mediaImg.naturalHeight || mediaImg.height;
    const cropFrac = topPad > 0 ? 0.0 : 0.005;
    const sy = ih * cropFrac;
    const sh = ih * (1 - cropFrac * 2);
    ctx.drawImage(mediaImg, 0, sy, iw, sh, 0, topPad, W, H - topPad);
  }
  ctx.restore();

  if (dimMap > 0.001) {
    ctx.fillStyle = `rgba(6, 9, 17, ${dimMap * 0.55})`;
    ctx.fillRect(0, 0, W, H);
  }

  if (touchIndicator && (touchIndicator.press > 0.01 || (touchIndicator.ripple > 0.01 && touchIndicator.ripple < 0.99))) {
    const tx = touchIndicator.u * W;
    const ty = topPad + touchIndicator.v * (H - topPad);
    const pr = clamp01(touchIndicator.press || 0);
    const rp = clamp01(touchIndicator.ripple || 0);
    if (rp > 0.01 && rp < 1) {
      ctx.beginPath();
      ctx.arc(tx, ty, 36 + rp * 115, 0, Math.PI * 2);
      ctx.strokeStyle = `rgba(249, 115, 22, ${(1 - rp) * 0.85})`;
      ctx.lineWidth = 6 * (1 - rp * 0.45);
      ctx.stroke();
    }
    if (pr > 0.01) {
      ctx.beginPath();
      ctx.arc(tx, ty, 42 * (1 + pr * 0.14), 0, Math.PI * 2);
      ctx.fillStyle = `rgba(255, 255, 255, ${0.26 * pr})`;
      ctx.fill();
      ctx.lineWidth = 4;
      ctx.strokeStyle = `rgba(255, 255, 255, ${0.88 * pr})`;
      ctx.stroke();
    }
  }

  // Titik pos interaktif di atas peta asli (untuk Scene 3)
  if (Array.isArray(waypointPings) && waypointPings.length > 0) {
    for (const wp of waypointPings) {
      const p = clamp01(wp.progress || 0);
      if (p <= 0.01) continue;
      const px = wp.u * W;
      const py = ((wp.v - 0.005) / 0.99) * H;
      const col = wp.color || '#F97316';

      // Sonar ring
      const rRing = 18 + p * 68;
      ctx.beginPath();
      ctx.arc(px, py, rRing, 0, Math.PI * 2);
      ctx.strokeStyle = col;
      ctx.globalAlpha = (1 - p * 0.65) * 0.9;
      ctx.lineWidth = 6 * (1 - p * 0.5);
      ctx.stroke();

      // Core highlight ring
      ctx.globalAlpha = Math.min(1, p * 2.2);
      ctx.beginPath();
      ctx.arc(px, py, 20, 0, Math.PI * 2);
      ctx.strokeStyle = '#FFFFFF';
      ctx.lineWidth = 5;
      ctx.stroke();

      // Label callout pill di atas titik pos
      if (wp.label) {
        ctx.font = '800 28px PlusJakartaSans, sans-serif';
        const tw = ctx.measureText(wp.label).width;
        const pw = tw + 38;
        const ph = 52;
        const bx = clamp01((px - pw / 2) / (W - pw - 40)) * (W - pw - 40) + 20;
        const rawDy = typeof wp.labelDy === 'number' ? wp.labelDy : -94;
        const slideOffset = (1 - Math.min(1, p * 2)) * (rawDy < 0 ? 16 : -16);
        const by = py + rawDy - slideOffset;

        roundRectPath(ctx, bx, by, pw, ph, 26);
        ctx.fillStyle = 'rgba(11, 16, 26, 0.92)';
        ctx.fill();
        ctx.lineWidth = 2.5;
        ctx.strokeStyle = col;
        ctx.stroke();

        ctx.fillStyle = '#F5F7FA';
        ctx.fillText(wp.label, bx + 19, by + 35);
      }
      ctx.globalAlpha = 1;
    }
  }

  // Kartu Aksi Kembali ke Jalur (untuk Scene 2) — bloom rendah agar teks CTA tajam 100%
  if (backtrackCard) {
    const mode = backtrackCard.mode || 'offtrail';
    const pressAmount = backtrackCard.pressAmount || 0;
    const rippleProgress = backtrackCard.rippleProgress || 0;

    const cardY = 1455;
    const cardH = 775;
    roundRectPath(ctx, 40, cardY, W - 80, cardH, 68);
    const cardGrad = ctx.createLinearGradient(0, cardY, 0, cardY + cardH);
    cardGrad.addColorStop(0, 'rgba(18, 24, 38, 0.97)');
    cardGrad.addColorStop(1, 'rgba(10, 14, 22, 0.99)');
    ctx.fillStyle = cardGrad;
    ctx.fill();
    ctx.lineWidth = 3;
    ctx.strokeStyle = mode === 'returned' ? 'rgba(74, 222, 128, 0.60)' : 'rgba(249, 115, 22, 0.55)';
    ctx.stroke();

    if (mode === 'returned') {
      ctx.beginPath();
      ctx.arc(W / 2, cardY + 195, 92, 0, Math.PI * 2);
      ctx.fillStyle = 'rgba(16, 185, 129, 0.16)';
      ctx.fill();
      ctx.lineWidth = 7;
      ctx.strokeStyle = '#4ADE80';
      ctx.stroke();

      ctx.beginPath();
      ctx.moveTo(W / 2 - 36, cardY + 198);
      ctx.lineTo(W / 2 - 8, cardY + 226);
      ctx.lineTo(W / 2 + 42, cardY + 168);
      ctx.lineWidth = 11;
      ctx.lineCap = 'round';
      ctx.lineJoin = 'round';
      ctx.strokeStyle = '#4ADE80';
      ctx.stroke();

      ctx.textAlign = 'center';
      ctx.fillStyle = '#4ADE80';
      ctx.font = '800 30px PlusJakartaSans, sans-serif';
      ctx.fillText('Jejak GPS Tersambung', W / 2, cardY + 350);

      ctx.fillStyle = '#F5F7FA';
      ctx.font = '800 58px PlusJakartaSans, sans-serif';
      ctx.fillText('Kamu sudah', W / 2, cardY + 448);
      ctx.fillText('kembali di jalur', W / 2, cardY + 518);

      ctx.fillStyle = '#9BA6B8';
      ctx.font = '600 28px PlusJakartaSans, sans-serif';
      ctx.fillText('Merbabu · 2.142 mdpl · Ilustrasi fitur', W / 2, cardY + 615);
      ctx.textAlign = 'left';
    } else {
      // Pill status jujur ("Ilustrasi fitur")
      roundRectPath(ctx, 88, cardY + 58, 290, 56, 28);
      ctx.fillStyle = 'rgba(249, 115, 22, 0.16)';
      ctx.fill();
      ctx.fillStyle = '#FB923C';
      ctx.font = '700 26px PlusJakartaSans, sans-serif';
      ctx.fillText('●  Ilustrasi fitur', 118, cardY + 95);

      ctx.fillStyle = '#F5F7FA';
      ctx.font = '800 64px PlusJakartaSans, sans-serif';
      ctx.fillText('Keluar jalur 68 m', 88, cardY + 216);

      ctx.fillStyle = '#9BA6B8';
      ctx.font = '500 34px PlusJakartaSans, sans-serif';
      ctx.fillText('Ikuti jejak GPS mundur ke Pos 2', 88, cardY + 278);

      // Tombol CTA solid kontras tinggi (tanpa bloom menyilaukan)
      const btnX = 82;
      const btnY = cardY + 382;
      const btnW = W - 164;
      const btnH = 228;
      const btnCx = btnX + btnW / 2;
      const btnCy = btnY + btnH / 2;

      const s = 1 - 0.05 * pressAmount;
      ctx.save();
      ctx.translate(btnCx, btnCy);
      ctx.scale(s, s);
      ctx.translate(-btnCx, -btnCy);

      roundRectPath(ctx, btnX, btnY, btnW, btnH, 52);
      ctx.fillStyle = '#EA580C';
      ctx.fill();
      ctx.lineWidth = 3.5;
      ctx.strokeStyle = pressAmount > 0.1 ? '#FFFFFF' : 'rgba(254, 215, 170, 0.72)';
      ctx.stroke();

      // Ikon panah navigasi putih
      ctx.save();
      ctx.translate(btnX + 114, btnCy);
      ctx.beginPath();
      ctx.moveTo(26, -26);
      ctx.lineTo(-28, -4);
      ctx.lineTo(-5, 5);
      ctx.lineTo(4, 28);
      ctx.closePath();
      ctx.fillStyle = '#FFFFFF';
      ctx.fill();
      ctx.restore();

      ctx.fillStyle = '#FFFFFF';
      ctx.font = '800 58px PlusJakartaSans, sans-serif';
      ctx.fillText('Kembali ke Jalur', btnX + 184, btnCy + 21);
      ctx.restore();

      // Ripple tipis tajam — tidak mengaburkan teks tombol
      if (rippleProgress > 0.01) {
        for (let rIdx = 0; rIdx < 2; rIdx++) {
          const rp = clamp01((rippleProgress - rIdx * 0.18) / 0.82);
          if (rp > 0 && rp < 1) {
            ctx.beginPath();
            ctx.arc(btnCx, btnCy, 125 + rp * 640, 0, Math.PI * 2);
            ctx.strokeStyle = `rgba(251, 146, 60, ${(1 - rp) * 0.72})`;
            ctx.lineWidth = 10 * (1 - rp * 0.55);
            ctx.stroke();
          }
        }
      }

      if (pressAmount > 0.02) {
        ctx.beginPath();
        ctx.arc(btnCx + 96, btnCy + 16, 46 * (1 + pressAmount * 0.2), 0, Math.PI * 2);
        ctx.fillStyle = `rgba(255, 255, 255, ${0.24 * pressAmount})`;
        ctx.fill();
        ctx.lineWidth = 3;
        ctx.strokeStyle = `rgba(255, 255, 255, ${0.75 * pressAmount})`;
        ctx.stroke();
      }
    }
  }

  // Penutup status bar asli (menghilangkan ikon perekam layar, status baterai 26%, & jam lama)
  if (statusScrim === 'solid') {
    ctx.fillStyle = '#080B12';
    ctx.fillRect(0, 0, W, 114);
  } else {
    const sbGrad = ctx.createLinearGradient(0, 0, 0, 128);
    sbGrad.addColorStop(0.0, 'rgba(8, 11, 18, 1.0)');
    sbGrad.addColorStop(0.76, 'rgba(8, 11, 18, 0.96)');
    sbGrad.addColorStop(1.0, 'rgba(8, 11, 18, 0.0)');
    ctx.fillStyle = sbGrad;
    ctx.fillRect(0, 0, W, 128);
  }

  // Jam bersih di kiri
  ctx.fillStyle = '#F5F7FA';
  ctx.font = '700 34px PlusJakartaSans, sans-serif';
  ctx.fillText('08:42', 78, 66);

  // Dynamic Island kecil modern di tengah atas
  const diW = 216;
  const diH = 50;
  const diX = (W - diW) / 2;
  const diY = 26;
  roundRectPath(ctx, diX, diY, diW, diH, diH / 2);
  ctx.fillStyle = '#030407';
  ctx.fill();
  ctx.lineWidth = 1.5;
  ctx.strokeStyle = 'rgba(255, 255, 255, 0.12)';
  ctx.stroke();

  // Lensa kamera depan kecil di sisi kanan Dynamic Island
  ctx.beginPath();
  ctx.arc(diX + diW - 32, diY + diH / 2, 10, 0, Math.PI * 2);
  ctx.fillStyle = '#0f1d32';
  ctx.fill();
  ctx.beginPath();
  ctx.arc(diX + diW - 34, diY + diH / 2 - 3, 3.5, 0, Math.PI * 2);
  ctx.fillStyle = 'rgba(147, 197, 253, 0.55)';
  ctx.fill();

  // Ikon kanan: Pin GPS hijau, Mode Pesawat menonjol, Baterai 88% bersih
  drawGpsPinIcon(ctx, 816, 55, 26, '#4ADE80');

  if (airplaneHighlight > 0.05) {
    ctx.beginPath();
    ctx.arc(876, 54, 25 + Math.sin(airplaneHighlight * Math.PI) * 7, 0, Math.PI * 2);
    ctx.fillStyle = `rgba(245, 158, 11, ${0.28 * airplaneHighlight})`;
    ctx.fill();
    ctx.lineWidth = 2.5;
    ctx.strokeStyle = `rgba(251, 191, 36, ${0.85 * airplaneHighlight})`;
    ctx.stroke();
  }
  drawAirplaneIcon(ctx, 876, 54, 26, airplaneHighlight > 0.05 ? '#FBBF24' : '#F5F7FA');

  // Baterai bersih (tanpa titik hijau perekam)
  const batX = 918;
  const batY = 40;
  const batW = 68;
  const batH = 29;
  roundRectPath(ctx, batX, batY, batW, batH, 8);
  ctx.fillStyle = 'rgba(255, 255, 255, 0.22)';
  ctx.fill();
  ctx.lineWidth = 2;
  ctx.strokeStyle = 'rgba(255, 255, 255, 0.72)';
  ctx.stroke();
  roundRectPath(ctx, batX + 4, batY + 4, (batW - 8) * 0.88, batH - 8, 5);
  ctx.fillStyle = '#22C55E';
  ctx.fill();
  roundRectPath(ctx, batX + batW + 3, batY + 8, 5, 13, 2);
  ctx.fillStyle = 'rgba(255, 255, 255, 0.65)';
  ctx.fill();

  // Home indicator bar bersih di bawah
  if (!hideHomeBar) {
    roundRectPath(ctx, W / 2 - 165, H - 36, 330, 10, 5);
    ctx.fillStyle = 'rgba(245, 247, 250, 0.45)';
    ctx.fill();
  }

  ctx.restore();
}

export function updateFilmGrain(canvasEl, frameIndex) {
  if (!canvasEl) return;
  const ctx = canvasEl.getContext('2d');
  const w = canvasEl.width;
  const h = canvasEl.height;
  const img = ctx.createImageData(w, h);
  const data = img.data;
  let state = (frameIndex * 2654435761 + 1013904223) >>> 0;
  for (let i = 0; i < data.length; i += 4) {
    state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
    const v = state >>> 24;
    data[i] = v;
    data[i + 1] = v;
    data[i + 2] = v;
    data[i + 3] = 255;
  }
  ctx.putImageData(img, 0, 0);
}
