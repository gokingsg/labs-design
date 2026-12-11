import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { runPath, sites } from './source.mjs';

const name = process.argv[2];
const base = runPath(name);
const evidence = fileURLToPath(new URL('../../../../docs/evidence/CP8/', import.meta.url));
const read = async file => {
  try { return await readFile(file); }
  catch (error) { if (error.code !== 'ENOENT') throw error; return null; }
};
const json = async file => {
  const bytes = await read(file);
  return bytes ? JSON.parse(bytes) : null;
};
const equal = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const fields = ['fontFamily', 'fontFallbacks', 'fontSize', 'fontWeight', 'lineHeight', 'letterSpacing'];
const pct = (a, b) => Math.abs(a - b) / (Math.abs(a) || 1) * 100;
const round = value => Math.round(value * 10000) / 10000;
const size = page => `${page.width}×${page.height}`;

// 尺寸来自文件头；没有可解析的固有尺寸时仍保留图层 rect，不用 rect 猜素材尺寸。
function inspect(bytes) {
  const ascii = (a, b) => bytes.toString('ascii', a, b);
  if (bytes.length >= 24 && bytes.subarray(0, 8).equals(Buffer.from([137,80,78,71,13,10,26,10]))) {
    return ['PNG', bytes.readUInt32BE(16), bytes.readUInt32BE(20)];
  }
  if (bytes.length >= 10 && /^GIF8[79]a$/.test(ascii(0, 6))) return ['GIF', bytes.readUInt16LE(6), bytes.readUInt16LE(8)];
  if (bytes[0] === 255 && bytes[1] === 216) {
    for (let i = 2; i + 8 < bytes.length && bytes[i] === 255;) {
      const marker = bytes[i + 1];
      if ([192,193,194,195,197,198,199,201,202,203,205,206,207].includes(marker)) {
        return ['JPEG', bytes.readUInt16BE(i + 7), bytes.readUInt16BE(i + 5)];
      }
      if (marker === 218 || marker === 217) break;
      i += marker === 255 ? 1 : bytes.readUInt16BE(i + 2) + 2;
    }
    return ['JPEG'];
  }
  if (ascii(0, 4) === 'RIFF' && ascii(8, 12) === 'WEBP') {
    const kind = ascii(12, 16);
    if (kind === 'VP8X' && bytes.length >= 30) return ['WebP', 1 + bytes.readUIntLE(24, 3), 1 + bytes.readUIntLE(27, 3)];
    if (kind === 'VP8 ' && bytes.length >= 30) return ['WebP', bytes.readUInt16LE(26) & 16383, bytes.readUInt16LE(28) & 16383];
    if (kind === 'VP8L' && bytes.length >= 25) {
      const packed = bytes.readUInt32LE(21);
      return ['WebP', 1 + (packed & 16383), 1 + ((packed >>> 14) & 16383)];
    }
    return ['WebP'];
  }
  if (ascii(4, 8) === 'ftyp' && /avif|avis/.test(ascii(8, 32))) {
    const i = bytes.indexOf('ispe');
    return i >= 0 && i + 16 <= bytes.length ? ['AVIF', bytes.readUInt32BE(i + 8), bytes.readUInt32BE(i + 12)] : ['AVIF'];
  }
  const svg = /<svg\b([^>]*)>/i.exec(bytes.toString('utf8', 0, 4096))?.[1];
  if (svg !== undefined) {
    const dimension = name => Number(new RegExp(`\\s${name}=["']([\\d.]+)(?:px)?["']`, 'i').exec(svg)?.[1]) || null;
    return ['SVG', dimension('width'), dimension('height')];
  }
  return ['其他'];
}

async function summarize(view, sourceProject) {
  const {dom, assets} = view;
  const counts = {}, texts = [], media = [], fills = [];
  const fileCache = new Map();
  async function asset(ref) {
    if (!ref) return null;
    if (!fileCache.has(ref)) {
      let bytes = null;
      const clean = ref.replace(/^\/web-assets\//, '');
      if (!sourceProject && Object.hasOwn(assets ?? {}, clean)) bytes = Buffer.from(assets[clean].data, 'base64');
      if (sourceProject && /^(?:\/web-assets\/|(?:mobile\/)?assets\/)[a-z0-9/._-]+$/i.test(ref) && !ref.split('/').includes('..')) {
        bytes = await read(ref.startsWith('/') ? join(sourceProject, ref.slice(1)) : join(sourceProject, '.web-to-figma/dom', ref));
      }
      const [format, width, height] = bytes ? inspect(bytes) : [];
      fileCache.set(ref, bytes ? { format, width: width ?? null, height: height ?? null, bytes: bytes.length } : null);
    }
    return fileCache.get(ref);
  }
  async function addMedia(kind, node, path, ref, rect = node.rect) {
    media.push({kind, name: node.name, path, rect, ref: ref?.startsWith('data:') ? '(内联未归档)' : ref ?? null, asset: await asset(ref)});
  }
  async function visit(node, path) {
    counts[node.type] = (counts[node.type] || 0) + 1;
    const styles = node.styles ?? {};
    if (node.type === 'text') texts.push({ path, text: node.text,
      ...Object.fromEntries(fields.map(key => [key, styles[key] ?? null])), rect: node.rect });
    if (node.type === 'image') await addMedia('图片', node, path, node.src ?? node.remote ?? dom.assets?.find(a => a.id === node.asset)?.file);
    if (styles.backgroundPaint || styles.bgImage || styles.bgSnapshot) {
      fills.push({ name: node.name, path, rect: node.rect, image: !!styles.bgImage, tiles: styles.bgSnapshot?.length ?? 0 });
      if (styles.bgImage) await addMedia('背景图', node, path, styles.bgImage);
      for (const piece of styles.bgSnapshot ?? []) await addMedia('背景纹理', node, path, piece.file, {x:piece.x,y:piece.y,w:piece.w,h:piece.h});
    }
    if (node.type === 'region') await addMedia('区域', node, path, dom.regions?.find(r => r.index === node.regionIndex)?.file);
    for (const [i, child] of (node.children ?? []).entries()) await visit(child, `${path}.${i}`);
  }
  await visit(dom.root, '0');
  return { page: dom.page, warnings: dom.warnings ?? [], counts, total: Object.values(counts).reduce((a,b)=>a+b,0), texts, media, fills };
}

function pairTexts(source, labs) {
  const exact = new Map();
  for (const t of labs) {
    if (!exact.has(t.text)) exact.set(t.text, []);
    exact.get(t.text).push(t);
  }
  const pairs = source.map(a => ({source:a,labs:exact.get(a.text)?.shift() ?? null}));
  for (const b of labs) {
    if (exact.get(b.text)?.[0] === b) {
      pairs.push({source:null,labs:b});
      exact.get(b.text).shift();
    }
  }
  return pairs.map(pair => {
    const {source:a,labs:b} = pair;
    if (!a || !b) return pair;
    return { ...pair, fields: fields.filter(field => !equal(a[field], b[field])),
      delta: Object.fromEntries(['x','y','w','h'].map(k => [k, round(b.rect[k] - a.rect[k])])),
      widthErrorPercent: round(pct(a.rect.w, b.rect.w)) };
  });
}

const formatSummary = view => {
  const formats = {};
  for (const m of view.media) { const k = m.asset?.format ?? '缺'; formats[k] = (formats[k] || 0) + 1; }
  return Object.entries(formats).map(([k,v])=>`${k} ${v}`).join('、') || '无';
};
const countKind = (view,kind) => view.media.filter(m=>m.kind === kind).length;
const full = [], top = [];
const lines = [`# CP8 对拍：${name}`, '',
  '节点数为实际 DOM 树遍历，不用序列化过程累计的 stats。文字按完全相同的文本配对，重复文本按树遍历次序配对；换行造成的未配对独立列出。媒体统计是图层引用次数，不是去重素材数。详细报告收录每个文字及素材引用（含图层矩形和可识别的素材固有尺寸）。', '',
  '| 页面／画板 | 源页面尺寸 | Labs 页面尺寸 | 节点：源 → Labs（偏差） | 文字匹配／源／Labs | 图片、背景图、背景纹理：源 → Labs | 媒体格式：源 → Labs |',
  '|---|---|---|---|---|---|---|'];
for (const site of Object.keys(sites)) {
  const sourceProject = join(base,'source',site);
  const labProject = join(base,'labs',site);
  const source = await json(join(sourceProject,'views.json'));
  const labs = await json(join(labProject,'figma-import.json'));
  const labManifest = await json(join(labProject,'capture.json'));
  for (const viewport of ['pc','mobile']) {
    const label = `${site}/${viewport}`;
    if (!source?.views[viewport] || !labs?.views[viewport]) {
      const error = { view: label, source: source?.failures[viewport] ?? null,
        labs: labManifest?.failures ?? (await read(join(labProject,'error.txt')))?.toString('utf8') ?? null };
      full.push(error);
      process.exitCode = 1;
      lines.push(`| ${label} | — | — | 未取得完整对拍 | — | — | — |`);
      continue;
    }
    const a = await summarize(source.views[viewport], sourceProject);
    const b = await summarize(labs.views[viewport]);
    const textPairs = pairTexts(a.texts, b.texts);
    const matched = textPairs.filter(p => p.delta);
    const nodeError = pct(a.total, b.total);
    const media = v => ['图片','背景图','背景纹理'].map(kind=>countKind(v,kind)).join('/');
    lines.push(`| ${label} | ${size(a.page)} | ${size(b.page)} | ${a.total} → ${b.total}（${nodeError.toFixed(2)}%） | ${matched.length}/${a.texts.length}/${b.texts.length} | ${media(a)} → ${media(b)} | ${formatSummary(a)} → ${formatSummary(b)} |`);
    if (nodeError > 0) top.push({label, category:'节点数', score: nodeError, from:a.total, to:b.total});
    const pageError = Math.max(pct(a.page.width,b.page.width), pct(a.page.height,b.page.height));
    if (pageError > 0) top.push({label, category:'页面尺寸', score:pageError, from:size(a.page), to:size(b.page)});
    const widthMax = Math.max(0, ...matched.map(t=>t.widthErrorPercent));
    const missingCounts = [a,b].map(v=>v.media.filter(m=>!m.asset).length);
    const textureDifference = Math.abs(countKind(a,'背景纹理') - countKind(b,'背景纹理'));
    if (textureDifference) top.push({label, category:'背景纹理数', score: 100 * textureDifference / Math.max(1,countKind(a,'背景纹理'),countKind(b,'背景纹理')),
      from:countKind(a,'背景纹理'), to:countKind(b,'背景纹理')});
    for (const p of matched) {
      const score = Math.max(p.widthErrorPercent, ...['fontSize','lineHeight'].map(k=>p.source[k] && p.labs[k] ? pct(p.source[k],p.labs[k]) : 0));
      if (score > 0) top.push({label, category:'文字几何', text:p.source.text, score, from:p.source.rect.w, to:p.labs.rect.w});
    }
    delete a.texts;
    delete b.texts;
    full.push({view:label, source:a, labs:b, textPairs, nodeError:round(nodeError), widthMax, missingCounts});
  }
}
lines.push('', '## 节点类型与缺失素材', '', '| 画板 | 各类型：源 → Labs | 缺失媒体引用：源 → Labs |', '|---|---|---|');
for (const row of full.filter(r => r.textPairs)) {
  const a = row.source.counts, b = row.labs.counts;
  const types = [...new Set([...Object.keys(a), ...Object.keys(b)])].sort()
    .map(k => `${k} ${a[k] || 0} → ${b[k] || 0}`).join('；');
  lines.push(`| ${row.view} | ${types} | ${row.missingCounts.join(' → ')} |`);
}
const largest = top.sort((a,b)=>b.score-a.score).slice(0,20);
lines.push('', '## 最大 20 项', '', '排序口径：节点数、页面尺寸、背景纹理数和精确配对文字的相对差。文字取宽度／字号／显式行高三项最大偏差；以下文字行展示宽度（像素），其他字段见明细。没有给不同文本的行强行打分。', '');
for (const {label,category,text,score,from,to} of largest) {
  lines.push(`- ${label} ${category}${text ? `「${text.replace(/\s+/g,' ').slice(0,80)}」` : ''}：${from} → ${to}（${score.toFixed(2)}%）`);
}
const desktop = full.find(v=>v.view === 'example/pc' && v.textPairs);
if (desktop) {
  const core = ['fontFamily','fontSize','lineHeight'];
  const all = desktop.textPairs.every(p=>p.fields && !p.fields.some(f=>core.includes(f)) && p.widthErrorPercent <= 2);
  lines.push('', `Example 桌面逐行门槛：${all ? '通过' : '未通过'}；配对宽度最大偏差 ${desktop.widthMax}%。`);
}
const out = process.argv.includes('--evidence') ? evidence : base;
await mkdir(out, {recursive:true});
await writeFile(join(out, `${name}.md`), lines.join('\n')+'\n');
await writeFile(join(out, `${name}-details.json`), JSON.stringify({sites,views:full,largest},null,0)+'\n');
console.log(resolve(out, `${name}.md`));
