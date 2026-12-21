// Mengubah SVG Lucide (paket npm lucide-static, lisensi ISC) menjadi VectorDrawable res/drawable/ic_lucide_*.xml.
// Daftar ikon = semua `LucideIcons.<nama>` di ../app/lib ditambah EXTRA (ikon khusus native).
// Unduh paket sekali ke folder sementara, lalu jalankan:
//   node tools/sync-lucide-icons.mjs <folder>/package/icons
// Gagal bila ada ikon yang tidak ditemukan atau SVG memakai elemen/atribut yang tidak didukung.
import assert from 'node:assert/strict';
import { existsSync, readFileSync, readdirSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const flutterLib = join(root, '..', 'app', 'lib');
const drawable = join(root, 'app', 'src', 'main', 'res', 'drawable');
const iconsDir = process.argv[2];
if (!iconsDir || !existsSync(iconsDir)) {
  console.error('Pemakaian: node tools/sync-lucide-icons.mjs <lucide-static>/package/icons');
  process.exit(1);
}

/** Ikon yang dipakai native tetapi tidak dipakai Flutter (BackTopBar memakai panah kiri). */
const EXTRA = ['arrow-left'];
const STROKE = '1.8'; // HiqeoMetrics.ICON_STROKE

const dartFiles = (dir) =>
  readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return dartFiles(path);
    return name.endsWith('.dart') ? [path] : [];
  });

// lucide_icons_flutter memakai camelCase; nama berkas Lucide memakai kebab-case (trash2 -> trash-2).
const kebab = (camel) =>
  camel.replace(/([a-z0-9])([A-Z])/g, '$1-$2').replace(/([a-zA-Z])([0-9])/g, '$1-$2').toLowerCase();

const names = new Set(EXTRA);
for (const file of dartFiles(flutterLib)) {
  for (const m of readFileSync(file, 'utf8').matchAll(/LucideIcons\.([a-zA-Z0-9]+)/g)) names.add(kebab(m[1]));
}

const num = (v) => {
  const n = Number(v);
  assert.ok(Number.isFinite(n), `angka tidak valid: ${v}`);
  return n;
};
const f = (n) => String(+n.toFixed(4));

const circlePath = (cx, cy, rx, ry) =>
  `M${f(cx - rx)},${f(cy)}a${f(rx)},${f(ry)} 0 1,0 ${f(2 * rx)},0a${f(rx)},${f(ry)} 0 1,0 -${f(2 * rx)},0`;

const rectPath = (x, y, w, h, rx, ry) => {
  rx = Math.min(rx, w / 2);
  ry = Math.min(ry, h / 2);
  if (rx === 0 || ry === 0) return `M${f(x)},${f(y)}h${f(w)}v${f(h)}h${f(-w)}Z`;
  const arc = (dx, dy) => `a${f(rx)},${f(ry)} 0 0,1 ${f(dx)},${f(dy)}`;
  return (
    `M${f(x + rx)},${f(y)}h${f(w - 2 * rx)}${arc(rx, ry)}v${f(h - 2 * ry)}${arc(-rx, ry)}` +
    `h${f(-(w - 2 * rx))}${arc(-rx, -ry)}v${f(-(h - 2 * ry))}${arc(rx, -ry)}Z`
  );
};

const pointsPath = (points, close) => {
  const p = points.trim().split(/[\s,]+/).map(num);
  assert.ok(p.length >= 4 && p.length % 2 === 0, `points tidak valid: ${points}`);
  const pairs = [];
  for (let i = 0; i < p.length; i += 2) pairs.push(`${f(p[i])},${f(p[i + 1])}`);
  return `M${pairs.join('L')}${close ? 'Z' : ''}`;
};

const ALLOWED = new Set(['d', 'cx', 'cy', 'r', 'rx', 'ry', 'x', 'y', 'width', 'height', 'x1', 'y1', 'x2', 'y2', 'points', 'fill']);

/** Satu elemen SVG -> { d, filled }. */
const toPath = (tag, attrs) => {
  for (const key of Object.keys(attrs)) assert.ok(ALLOWED.has(key), `atribut ${key} pada <${tag}> tidak didukung`);
  const a = (k, fallback) => (attrs[k] === undefined ? fallback : num(attrs[k]));
  const fill = attrs.fill;
  assert.ok(fill === undefined || fill === 'currentColor' || fill === 'none', `fill ${fill} tidak didukung`);
  let d;
  switch (tag) {
    case 'path':
      d = attrs.d;
      break;
    case 'circle':
      d = circlePath(a('cx', 0), a('cy', 0), a('r'), a('r'));
      break;
    case 'ellipse':
      d = circlePath(a('cx', 0), a('cy', 0), a('rx'), a('ry'));
      break;
    case 'line':
      d = `M${f(a('x1', 0))},${f(a('y1', 0))}L${f(a('x2', 0))},${f(a('y2', 0))}`;
      break;
    case 'polyline':
    case 'polygon':
      d = pointsPath(attrs.points, tag === 'polygon');
      break;
    case 'rect': {
      const rx = attrs.rx ?? attrs.ry;
      const ry = attrs.ry ?? attrs.rx;
      d = rectPath(a('x', 0), a('y', 0), a('width'), a('height'), rx === undefined ? 0 : num(rx), ry === undefined ? 0 : num(ry));
      break;
    }
    default:
      assert.fail(`elemen <${tag}> tidak didukung`);
  }
  assert.ok(d && !/[<>&"]/.test(d), `pathData kosong/tidak aman pada <${tag}>`);
  return { d, filled: fill === 'currentColor' };
};

const convert = (name, svg) => {
  const root = svg.match(/<svg\b([^>]*)>/);
  assert.ok(root, `${name}: bukan SVG`);
  assert.ok(/viewBox="0 0 24 24"/.test(root[1]) && /stroke-width="2"/.test(root[1]), `${name}: atribut root berbeda`);
  const body = svg.slice(root.index + root[0].length, svg.lastIndexOf('</svg>'));
  const elements = [...body.matchAll(/<([a-z]+)\b([^>]*?)\/>/g)];
  // Semua teks di body harus habis dimakan elemen self-closing (tanpa <g>, <defs>, atau transform).
  assert.equal(body.replace(/<([a-z]+)\b([^>]*?)\/>/g, '').trim(), '', `${name}: ada konten SVG yang tidak didukung`);
  const paths = elements.map(([, tag, raw]) =>
    toPath(tag, Object.fromEntries([...raw.matchAll(/([a-z0-9-]+)="([^"]*)"/g)].map((m) => [m[1], m[2]]))),
  );
  assert.ok(paths.length > 0, `${name}: tanpa elemen`);
  const xmlPaths = paths
    .map(({ d, filled }) =>
      [
        '    <path',
        `        android:pathData="${d}"`,
        ...(filled ? ['        android:fillColor="@android:color/black"'] : []),
        `        android:strokeWidth="${STROKE}"`,
        '        android:strokeColor="@android:color/black"',
        '        android:strokeLineCap="round"',
        '        android:strokeLineJoin="round" />',
      ].join('\n'),
    )
    .join('\n');
  return `<?xml version="1.0" encoding="utf-8"?>
<!-- Lucide (${name}), lisensi ISC. Stroke 1.8 = HiqeoMetrics.ICON_STROKE. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp"
    android:height="24dp"
    android:viewportWidth="24"
    android:viewportHeight="24">
${xmlPaths}
</vector>
`;
};

// Pemeriksaan diri: lingkaran dan kotak bulat sama dengan konversi manual sebelumnya.
assert.equal(circlePath(9, 7, 4, 4), 'M5,7a4,4 0 1,0 8,0a4,4 0 1,0 -8,0');
assert.equal(rectPath(2, 4, 20, 16, 0, 0), 'M2,4h20v16h-20Z');
assert.equal(rectPath(2, 4, 20, 16, 2, 2), 'M4,4h16a2,2 0 0,1 2,2v12a2,2 0 0,1 -2,2h-16a2,2 0 0,1 -2,-2v-12a2,2 0 0,1 2,-2Z');
assert.equal(pointsPath('22 7 13.5 15.5 8.5 10.5 2 17', false), 'M22,7L13.5,15.5L8.5,10.5L2,17');

const missing = [...names].filter((n) => !existsSync(join(iconsDir, `${n}.svg`)));
if (missing.length) {
  console.error(`Ikon tidak ada di lucide-static: ${missing.join(', ')}`);
  process.exit(1);
}
for (const name of [...names].sort()) {
  const xml = convert(name, readFileSync(join(iconsDir, `${name}.svg`), 'utf8'));
  writeFileSync(join(drawable, `ic_lucide_${name.replaceAll('-', '_')}.xml`), xml);
}
console.log(`${names.size} ikon ditulis ke ${drawable}`);
