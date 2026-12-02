export const HIQEO_DEFAULTS = {
  brandName: 'Hiqeo',
  tagline: 'Sinyal boleh hilang. Arah jangan.',
  showTextOverlay: true,
  footage2dSrc: '',
  footage2dType: 'none',
  footageSatSrc: '',
  footageSatType: 'none',
};

export function getConfig() {
  const vars =
    (typeof window !== 'undefined' &&
      window.__hyperframes &&
      typeof window.__hyperframes.getVariables === 'function' &&
      window.__hyperframes.getVariables()) ||
    {};

  const showRaw = vars.showTextOverlay;
  const showTextOverlay =
    showRaw === undefined ? HIQEO_DEFAULTS.showTextOverlay : showRaw === true || showRaw === 'true';

  return {
    brandName: typeof vars.brandName === 'string' && vars.brandName.trim() ? vars.brandName : HIQEO_DEFAULTS.brandName,
    tagline: typeof vars.tagline === 'string' && vars.tagline.trim() ? vars.tagline : HIQEO_DEFAULTS.tagline,
    showTextOverlay,
    footage2dSrc: typeof vars.footage2dSrc === 'string' ? vars.footage2dSrc : '',
    footage2dType: typeof vars.footage2dType === 'string' ? vars.footage2dType : 'none',
    footageSatSrc: typeof vars.footageSatSrc === 'string' ? vars.footageSatSrc : '',
    footageSatType: typeof vars.footageSatType === 'string' ? vars.footageSatType : 'none',
  };
}

export function applyOverlayMode(cfg) {
  document.documentElement.style.setProperty('--stage-scale', String(getStageScale()));
  const stage = document.getElementById('stage');
  if (stage) {
    stage.classList.toggle('is-clean', !cfg.showTextOverlay);
  }
  document.querySelectorAll('[data-var-tagline]').forEach((el) => {
    el.textContent = cfg.tagline;
  });
  document.querySelectorAll('[data-var-brand]').forEach((el) => {
    el.textContent = cfg.brandName;
  });
}

export function getStageScale() {
  const root = document.getElementById('root');
  if (!root) return 1;
  const w = Number(root.getAttribute('data-width') || '1920');
  const h = Number(root.getAttribute('data-height') || '1080');
  const stage = document.getElementById('stage');
  const isPortrait = (stage && stage.classList.contains('stage-portrait')) || h > w;
  const baseW = isPortrait ? 1080 : 1920;
  return w > 0 ? w / baseW : 1;
}

export function clamp01(v) {
  return v < 0 ? 0 : v > 1 ? 1 : v;
}

export function lerp(a, b, t) {
  return a + (b - a) * t;
}

export function seg(timeSec, startSec, endSec) {
  if (endSec <= startSec) return timeSec >= endSec ? 1 : 0;
  return clamp01((timeSec - startSec) / (endSec - startSec));
}

export function easeOutCubic(t) {
  const x = clamp01(t);
  return 1 - Math.pow(1 - x, 3);
}

export function easeInOutCubic(t) {
  const x = clamp01(t);
  return x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2;
}

export function easeOutQuart(t) {
  const x = clamp01(t);
  return 1 - Math.pow(1 - x, 4);
}

export function easeInOutQuart(t) {
  const x = clamp01(t);
  return x < 0.5 ? 8 * x * x * x * x : 1 - Math.pow(-2 * x + 2, 4) / 2;
}

export function easeInOutQuad(t) {
  const x = clamp01(t);
  return x < 0.5 ? 2 * x * x : 1 - Math.pow(-2 * x + 2, 2) / 2;
}

export function easeOutBack(t, overshoot = 1.4) {
  const x = clamp01(t);
  const c1 = overshoot;
  const c3 = c1 + 1;
  return 1 + c3 * Math.pow(x - 1, 3) + c1 * Math.pow(x - 1, 2);
}

export function formatClockMin(totalMinutes) {
  const mRounded = Math.round(totalMinutes);
  const rem = ((mRounded % 1440) + 1440) % 1440;
  const hh = Math.floor(rem / 60);
  const mm = rem % 60;
  return `${String(hh).padStart(2, '0')}:${String(mm).padStart(2, '0')}`;
}

export function formatDurMin(totalMinutes) {
  const mRounded = Math.max(0, Math.round(totalMinutes));
  const h = Math.floor(mRounded / 60);
  const m = mRounded % 60;
  return `${h}j ${String(m).padStart(2, '0')}m`;
}

export function formatIntId(value) {
  return Math.round(value)
    .toString()
    .replace(/\B(?=(\d{3})+(?!\d))/g, '.');
}

export function formatDecimalId(value, digits = 1) {
  return Number(value).toFixed(digits).replace('.', ',');
}

export function waitForImage(imgEl) {
  if (!imgEl || !imgEl.getAttribute('src')) return Promise.resolve();
  if (imgEl.complete && imgEl.naturalWidth > 0) return Promise.resolve();
  return new Promise((resolve) => {
    const done = () => resolve();
    imgEl.addEventListener('load', done, { once: true });
    imgEl.addEventListener('error', done, { once: true });
  });
}

export function registerReady(key, extraPromises = []) {
  window.__hf = window.__hf || {};
  window.__hf.buildReady = window.__hf.buildReady || {};
  const fontsP = document.fonts ? document.fonts.ready : Promise.resolve();
  const imgs = Array.from(document.querySelectorAll('img')).map((img) => waitForImage(img));
  const p = Promise.all([fontsP, ...imgs, ...extraPromises]);
  window.__hf.buildReady[key] = p;
  return p;
}
