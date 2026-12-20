// Menyalin data Panduan P3K & Survival Flutter ke aset native.
// Jalankan ulang setiap kali first_aid_data.dart atau field_sketch_spec.dart berubah:
//   node tools/sync-first-aid.mjs
// Gambar langkah hanya dicantumkan bila berkas .webp-nya ada di assets/guides native; sisanya null (tampil tanpa gambar).
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const features = join(root, '..', 'app', 'lib', 'features');
const dart = readFileSync(join(features, 'safety', 'domain', 'first_aid_data.dart'), 'utf8');
const sketchSpec = readFileSync(join(features, 'guides', 'domain', 'field_sketch_spec.dart'), 'utf8');
const assets = join(root, 'app', 'src', 'main', 'assets', 'guides');
const target = join(assets, 'first_aid.json');

const slugBySketch = Object.fromEntries(
  [...sketchSpec.matchAll(/^\s+([a-zA-Z0-9]+)\('([a-z0-9_]+)'\)[,;]/gm)].map((m) => [m[1], m[2]]),
);

// Literal string Dart berurutan tanpa koma di antaranya digabung, sama seperti kompiler Dart.
const literals = (source) => {
  const out = [];
  let lastEnd = -1;
  for (const m of source.matchAll(/'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)"/g)) {
    const value = (m[1] ?? m[2]).replace(/\\(.)/g, (_, c) => (c === 'n' ? '\n' : c));
    if (lastEnd >= 0 && /^\s*$/.test(source.slice(lastEnd, m.index))) out[out.length - 1] += value;
    else out.push(value);
    lastEnd = m.index + m[0].length;
  }
  return out;
};

const field = (block, name) => {
  const m = block.match(new RegExp(`\\b${name}:\\s*((?:'(?:[^'\\\\]|\\\\.)*'|"(?:[^"\\\\]|\\\\.)*"|\\s)+),`));
  if (!m) throw new Error(`Field ${name} tidak ditemukan`);
  return literals(m[1]).join('');
};

const list = (block, name) => {
  const start = block.indexOf(`${name}: <`);
  if (start < 0) return [];
  const open = block.indexOf('[', start);
  const close = block.indexOf('],', open);
  return block.slice(open + 1, close);
};

const categories = literals(dart.slice(dart.indexOf('kFirstAidCategories'), dart.indexOf('];', dart.indexOf('kFirstAidCategories'))));
const topics = dart
  .slice(dart.indexOf('kFirstAidTopics ='))
  .split(/\n  FirstAidTopic\(/)
  .slice(1)
  .map((block) => {
    const steps = literals(list(block, 'firstAidSteps'));
    const sketches = [...list(block, 'stepSketches').matchAll(/FieldSketchId\.([a-zA-Z0-9]+)/g)].map((m) => {
      const slug = slugBySketch[m[1]];
      if (!slug) throw new Error(`FieldSketchId.${m[1]} tidak dikenal`);
      return existsSync(join(assets, `${slug}.webp`)) ? slug : null;
    });
    return {
      id: field(block, 'id'),
      title: field(block, 'title'),
      category: field(block, 'category'),
      summary: field(block, 'summary'),
      isSurvivalChapter: /isSurvivalChapter:\s*true/.test(block),
      dangerSigns: literals(list(block, 'dangerSigns')),
      firstAidSteps: steps,
      prohibitionsAndMyths: literals(list(block, 'prohibitionsAndMyths')),
      stepImages: steps.map((_, i) => sketches[i] ?? null),
    };
  });

const ids = new Set(topics.map((t) => t.id));
if (ids.size !== topics.length) throw new Error('Ada id topik ganda');
for (const t of topics) {
  if (!categories.includes(t.category)) throw new Error(`Kategori ${t.category} (${t.id}) tidak ada di kFirstAidCategories`);
  if (!t.firstAidSteps.length) throw new Error(`Topik ${t.id} tanpa langkah`);
}
writeFileSync(target, `${JSON.stringify({ categories, topics }, null, 1)}\n`);
const images = topics.flatMap((t) => t.stepImages).filter(Boolean).length;
console.log(`${topics.length} topik, ${images} gambar langkah ditulis ke ${target}`);
