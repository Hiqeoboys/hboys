// Lapisan kontur topografi deterministik untuk latar dan transisi sapuan scene01 / scene05.
export function createContourBackdrop(svgEl, { accentColor = '#10B981' } = {}) {
  if (!svgEl) return null;
  const NS = 'http://www.w3.org/2000/svg';
  svgEl.setAttribute('viewBox', '0 0 1920 1080');
  svgEl.innerHTML = '';

  const baseGroup = document.createElementNS(NS, 'g');
  baseGroup.setAttribute('fill', 'none');

  // 11 garis kontur elevasi halus di latar Obsidian
  for (let i = 0; i < 11; i++) {
    const t = i / 10;
    const yBase = 140 + t * 840;
    const amp1 = 55 + (i % 3) * 28;
    const amp2 = 42 + ((i + 1) % 4) * 22;
    const phase = i * 0.55;
    const d = [
      `M -80 ${(yBase + Math.sin(phase) * amp1).toFixed(1)}`,
      `C 360 ${(yBase - amp1 * 1.1).toFixed(1)}, 720 ${(yBase + amp2).toFixed(1)}, 1040 ${(yBase - amp1 * 0.6).toFixed(1)}`,
      `S 1580 ${(yBase - amp2 * 1.25).toFixed(1)}, 2000 ${(yBase + Math.cos(phase) * amp1 * 0.7).toFixed(1)}`,
    ].join(' ');

    const path = document.createElementNS(NS, 'path');
    path.setAttribute('d', d);
    const isAccent = i === 4 || i === 7;
    path.setAttribute('stroke', isAccent ? accentColor : 'rgba(245, 247, 250, 0.08)');
    path.setAttribute('stroke-opacity', isAccent ? '0.20' : '1');
    path.setAttribute('stroke-width', isAccent ? '1.8' : '1.1');
    baseGroup.appendChild(path);
  }

  svgEl.appendChild(baseGroup);

  // 7 garis sapuan transisi diagonal untuk scene01_intro & scene05_bridge_out
  const sweepGroup = document.createElementNS(NS, 'g');
  sweepGroup.setAttribute('fill', 'none');
  const sweepPaths = [];

  for (let j = 0; j < 7; j++) {
    const offset = (j - 3) * 145;
    const d = `M -160 ${1160 + offset} C 420 ${760 + offset * 0.7}, 1180 ${420 + offset * 0.65}, 2120 ${-140 + offset}`;
    const path = document.createElementNS(NS, 'path');
    path.setAttribute('d', d);
    const isEmerald = j === 3;
    const isOrange = j === 4;
    path.setAttribute(
      'stroke',
      isEmerald ? '#10B981' : isOrange ? '#F97316' : 'rgba(245, 247, 250, 0.24)'
    );
    path.setAttribute('stroke-width', isEmerald || isOrange ? '3.2' : '1.8');
    path.setAttribute('stroke-linecap', 'round');
    const len = 2900;
    path.setAttribute('stroke-dasharray', `${len}`);
    path.setAttribute('stroke-dashoffset', `${len}`);
    sweepGroup.appendChild(path);
    sweepPaths.push({ path, len, index: j });
  }

  svgEl.appendChild(sweepGroup);

  return {
    baseGroup,
    setBaseOpacity(op) {
      baseGroup.style.opacity = String(op);
    },
    // progress 0..1; mode: 'in' (menyapu masuk lalu meredup) atau 'out' (menyapu bersih keluar)
    setSweep(progress, mode = 'in') {
      for (const item of sweepPaths) {
        const stagger = item.index * 0.04;
        const local = Math.max(0, Math.min(1, (progress - stagger) / 0.72));
        if (mode === 'in') {
          const draw = Math.min(1, local * 1.45);
          const fade = local > 0.55 ? 1 - (local - 0.55) / 0.45 : 1;
          item.path.setAttribute('stroke-dashoffset', `${(item.len * (1 - draw)).toFixed(1)}`);
          item.path.style.opacity = String(Math.max(0, fade));
        } else {
          const draw = Math.min(1, local * 1.35);
          const fade = local > 0.78 ? 1 - (local - 0.78) / 0.22 : 1;
          item.path.setAttribute('stroke-dashoffset', `${(-item.len * (1 - draw)).toFixed(1)}`);
          item.path.style.opacity = String(Math.max(0, fade));
        }
      }
    },
  };
}
