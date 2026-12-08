export const PALETTE_ID = 'design.palette';
export const PALETTE_SIZE = 5;
export const PALETTE_ROLES = ['primary', 'secondary'];
export function normalizeHex(value) {
  if (typeof value !== 'string' || !/^#[\da-f]{6}$/i.test(value)) throw Error('颜色必须是 #RRGGBB 格式。');
  return value.toUpperCase();
}
export function normalizePalette(colors) {
  if (!Array.isArray(colors) || colors.length !== PALETTE_SIZE) throw Error('色板必须恰好包含五种颜色。');
  return colors.map((color, index) => {
    if (!color || !PALETTE_ROLES.includes(color.role)) throw Error('颜色角色必须是主色或辅助色。');
    const weight = color.weight ?? 0;
    if (!Number.isFinite(weight) || weight < 0 || weight > 1) throw Error('颜色占比无效。');
    return {hex: normalizeHex(color.hex), role: color.role, weight, ...(color.synthetic ? {synthetic: true} : {})};
  });
}
const distance = (a, b) => a.reduce((sum, value, i) => sum + (value - b[i]) ** 2, 0);
const hex = rgb => '#' + rgb.map(v => Math.max(0, Math.min(255, Math.round(v))).toString(16).padStart(2, '0')).join('').toUpperCase();
// Deterministic weighted RGB k-means over a bounded, 5-bit histogram. Transparent
// pixels are ignored, never treated as black. No network/model dependency.
export function extractPalette(rgba, {maxSamples = 50000} = {}) {
  if (!rgba || !Number.isSafeInteger(rgba.length) || !rgba.length || rgba.length % 4) throw Error('图片像素数据无效。');
  if (!Number.isSafeInteger(maxSamples) || maxSamples < 5) throw Error('采样上限无效。');
  const bins = new Map(), stride = Math.max(1, Math.ceil(rgba.length / 4 / maxSamples));
  for (let i = 0; i < rgba.length; i += 4 * stride) {
    if (rgba[i + 3] < 128) continue;
    const rgb = [rgba[i], rgba[i + 1], rgba[i + 2]];
    if (rgb.some(v => !Number.isFinite(v) || v < 0 || v > 255)) throw Error('图片像素数据无效。');
    const key = (rgb[0] >> 3) * 1024 + (rgb[1] >> 3) * 32 + (rgb[2] >> 3);
    const bin = bins.get(key) || {sum: [0, 0, 0], count: 0, key};
    bin.count++; rgb.forEach((v, j) => { bin.sum[j] += v; }); bins.set(key, bin);
  }
  const points = [...bins.values()].sort((a, b) => b.count - a.count || a.key - b.key).map(b => ({rgb: b.sum.map(v => v / b.count), count: b.count}));
  if (!points.length) throw Error('图片没有可提取的可见颜色（可能完全透明）。');
  const centers = [points[0].rgb.slice()];
  while (centers.length < Math.min(PALETTE_SIZE, points.length)) {
    let best, score = -1;
    for (const p of points) {
      const d = Math.min(...centers.map(c => distance(p.rgb, c)));
      const s = d * Math.sqrt(p.count);
      if (s > score) {score = s; best = p.rgb;}
    }
    if (score <= 0) break;
    centers.push(best.slice());
  }
  let counts = [];
  for (let iteration = 0; iteration < 16; iteration++) {
    const sums = centers.map(() => [0, 0, 0]); counts = centers.map(() => 0);
    for (const p of points) {
      let index = 0, best = Infinity;
      centers.forEach((c, j) => {const d = distance(p.rgb, c); if (d < best) {best = d; index = j;}});
      counts[index] += p.count; p.rgb.forEach((v, j) => {sums[index][j] += v * p.count;});
    }
    let movement = 0;
    centers.forEach((c, i) => {if (counts[i]) {const next = sums[i].map(v => v / counts[i]); movement += distance(c, next); centers[i] = next;}});
    if (movement < 0.01) break;
  }
  const total = points.reduce((n, p) => n + p.count, 0), seen = new Set();
  const colors = centers.map((c, i) => ({hex: hex(c), weight: counts[i] / total})).sort((a, b) => b.weight - a.weight || a.hex.localeCompare(b.hex)).filter(c => {if (seen.has(c.hex)) return false; seen.add(c.hex); return true;});
  // A flat/limited-color image cannot provide five real clusters. Fill explicit
  // zero-weight tonal suggestions rather than claiming invented colors were seen.
  for (let step = 1; colors.length < PALETTE_SIZE; step++) {
    const base = centers[0], offset = Math.ceil(step / 2) * 24 * (step % 2 ? 1 : -1);
    let value = hex(base.map(v => v + offset));
    if (seen.has(value)) value = '#' + ((parseInt(colors[0].hex.slice(1), 16) + step * 7919) % 0x1000000).toString(16).padStart(6, '0').toUpperCase();
    if (!seen.has(value)) {seen.add(value); colors.push({hex: value, weight: 0, synthetic: true});}
  }
  return normalizePalette(colors.map((c, i) => ({...c, role: i < 2 ? 'primary' : 'secondary'})));
}
