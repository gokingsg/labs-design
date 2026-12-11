// Offline adapter for web-to-figma/src/figma/renderer.js.
const RENDERER_VERSION='labs-design-1';
let currentLayoutMode='absolute';
let currentFitText=false;
let offlineAssets={};
let stagedFrames=[];
let busy=false;
function offlineImage(key) {
  if (!/^[a-f0-9]{64}\.(?:png|gif|jpg)$/.test(key) || !Object.prototype.hasOwnProperty.call(offlineAssets,key)) throw new Error('缺少图层素材');
  const {data}=offlineAssets[key];
  if(typeof data!=='string'||data.length>8500000)throw new Error('素材体积无效');
  return figma.base64Decode(data);
}
let rebuildState = null;

function rgb01(c) {
  return { r: c.r / 255, g: c.g / 255, b: c.b / 255 };
}

function rgba01(c) {
  return { r: c.r / 255, g: c.g / 255, b: c.b / 255, a: c.a === undefined ? 1 : c.a };
}

function rebuildLog(text) {
  figma.ui.postMessage({ type: 'log', data: { text } });
}

// ─── 字体解析 ───

function buildFontMap(fonts) {
  const map = new Map();
  for (const f of fonts) {
    const family = f.fontName.family;
    if (!map.has(family)) map.set(family, []);
    map.get(family).push(f.fontName.style);
  }
  return map;
}

function styleWeight(style) {
  const s = style.toLowerCase();
  if (/thin|hairline/.test(s)) return 100;
  if (/extra\s*light|ultra\s*light/.test(s)) return 200;
  if (/light/.test(s)) return 300;
  if (/semi\s*bold|demi\s*bold/.test(s)) return 600;
  if (/extra\s*bold|ultra\s*bold/.test(s)) return 800;
  if (/black|heavy/.test(s)) return 900;
  if (/bold/.test(s)) return 700;
  if (/medium/.test(s)) return 500;
  return 400;
}

function parseWeight(w) {
  if (!w) return 400;
  const s = String(w).toLowerCase();
  if (s === 'bold' || s === 'bolder') return 700;
  if (s === 'lighter') return 300;
  const n = parseInt(s, 10);
  return isNaN(n) ? 400 : n;
}

// 系统字体按网页字号优先选对应光学尺寸，最后才用通用替代字体。
function mappedFamilies(name, size) {
  if (/^(system-ui|-apple-system|blinkmacsystemfont)$/.test(name)) {
    const optical = Number(size) >= 20 ? ['SF Pro Display', 'SF Pro Text'] : ['SF Pro Text', 'SF Pro Display'];
    return ['SF Pro', ...optical, 'Helvetica Neue', 'Inter'];
  }
  if (/^(ui-monospace|monospace)$/.test(name)) return ['SF Mono', 'Menlo', 'Roboto Mono'];
  if (name === 'sans-serif') return ['Inter'];
  if (name === 'serif') return ['Georgia'];
  return [];
}

/**
 * 拆开 "家族:字重" 形式的家族名。
 *
 * 从 Figma 导出的页面，@font-face 的家族名会直接写成 Figma 的字体全名，
 * 例如 font-family: "Open Sans:SemiBold Italic"。浏览器把整串当家族名，
 * 我们照搬去查 Figma 字体表必然查不到，于是明明装着 Open Sans 也回退成 Inter。
 * 冒号后面那截正是 Figma 自己的 style 名，拆开反而能精确命中。
 */
function splitFamilyStyle(name) {
  const i = String(name).indexOf(':');
  if (i <= 0) return { family: String(name), style: null };
  return {
    family: String(name).slice(0, i).trim(),
    style: String(name).slice(i + 1).trim() || null,
  };
}

function findAvailableFamily(fontMap, wanted) {
  const exact = [...fontMap.keys()].find(key=>key.toLowerCase() === wanted.toLowerCase());
  if (exact) return exact;
  // 网页中的可变字体后缀不是 Figma 字体家族的一部分。
  const base = wanted.replace(/(?:\s+(?:var|variable)|Variable)$/i,'').trim();
  return base !== wanted ? [...fontMap.keys()].find(key=>key.toLowerCase() === base.toLowerCase()) : null;
}

function fontCandidates(fontMap, wanted, fallbacks, size) {
  const names = [wanted, ...(Array.isArray(fallbacks) ? fallbacks : [])]
    .filter(name => typeof name === 'string')
    .flatMap(name => {
      const { family } = splitFamilyStyle(name);
      return [family, ...mappedFamilies(family.toLowerCase(), size)];
    });
  return [...new Set([...names, 'Inter'].map(name => findAvailableFamily(fontMap, name)).filter(Boolean))];
}

// 只有显式的 CSS 宽度才可选宽度变体；没找到对应宽度则回到标准宽度。
const STRETCH_WIDTHS = new Map([
  ['ultra-condensed', 50], ['extra-condensed', 62.5], ['condensed', 75], ['semi-condensed', 87.5],
  ['semi-expanded', 112.5], ['expanded', 125], ['extra-expanded', 150], ['ultra-expanded', 200],
]);

function styleWidth(style) {
  const width = /(?:(ultra|extra|semi)[\s-]*)?(compressed|condensed|narrow|expanded|wide|extended)/i.exec(style);
  if (!width) return 100;
  const [, modifier, word] = width.map(part => part?.toLowerCase());
  if (word === 'compressed') return 50;
  const base = word === 'narrow' || word === 'condensed' ? 'condensed' : 'expanded';
  return STRETCH_WIDTHS.get(modifier ? `${modifier}-${base}` : base);
}

function requestedWidth(stretch) {
  const css = String(stretch || '').toLowerCase().trim();
  return STRETCH_WIDTHS.get(css) ?? (/^\d+(?:\.\d+)?%$/.test(css) ? parseFloat(css) : 100);
}

function pickStyle(fontMap, family, weight, italic, stretch, hint) {
  const styles = fontMap.get(family) || [];
  const width = requestedWidth(stretch);
  let pool = styles.filter(s => styleWidth(s) === width);
  if (!pool.length && width !== 100) pool = styles.filter(s => styleWidth(s) === 100);
  const hinted = hint && pool.find(s => s.toLowerCase() === hint.toLowerCase());
  if (hinted) return hinted;
  const posture = pool.filter(s => /italic|oblique/i.test(s) === italic);
  if (posture.length) pool = posture;
  let best = null, bestDiff = Infinity;
  for (const st of pool) {
    const d = Math.abs(styleWeight(st) - weight);
    if (d < bestDiff) { bestDiff = d; best = st; }
  }
  return best;
}

/**
 * 重建前先报字体缺口。
 * 以前只在重建完的降级清单里看得到，那时版面已经按错的字体排完了 ——
 * 想补装字体只能整个重推。开工前说清楚，才有机会先去装。
 */
function reportMissingFonts(dom) {
  const wanted = Array.isArray(dom.fonts) ? dom.fonts : [];
  if (!wanted.length) return;
  const missing = [];
  for (const raw of wanted) {
    const { family } = splitFamilyStyle(raw);
    if (!family || mappedFamilies(family.toLowerCase()).length) continue;
    if (!findAvailableFamily(rebuildState.fontMap,family)) {
      missing.push(family);
    }
  }
  // 系统字体在别的机器上不一定存在，几何却是按捕获机器那套量的 ——
  // 这是「本机没问题、换台电脑就错乱」的根源，值得单独提醒
  const sys = Array.isArray(dom.systemFonts) ? dom.systemFonts : [];
  if (sys.length) {
    rebuildLog(`注意: ${sys.length} 个字体来自系统而非项目自带，换机器可能漂移: ${sys.join('、')}`);
  }

  if (!missing.length) {
    rebuildLog(`字体齐备（${wanted.length} 项）`);
    return;
  }
  rebuildLog(`警告: Figma 缺 ${missing.length} 个字体，这些文字会回退并可能错位:`);
  missing.forEach(f => rebuildLog(`   · ${f}`));
  figma.notify(`缺 ${missing.length} 个字体：${missing.slice(0, 2).join('、')}${missing.length > 2 ? '…' : ''}`,
    { error: true, timeout: 5000 });
}

async function resolveFont(s) {
  const st = rebuildState;
  const wanted = s.fontFamily || 'Inter';
  const req = splitFamilyStyle(wanted);
  const weight = parseWeight(s.fontWeight);
  const italic = s.fontStyle === 'italic' || s.fontStyle === 'oblique';
  const requestedFamily = findAvailableFamily(st.fontMap, req.family);
  const candidates = fontCandidates(st.fontMap, req.family, s.fontFallbacks, s.fontSize)
    .map(family => ({ family, style: pickStyle(st.fontMap, family, weight, italic,
      s.fontStretch, family === requestedFamily ? req.style : null) }))
    .filter(font => font.style);
  // 即使字体表没列出 Inter，也试一次 Figma 默认字体；只有加载成功才报告实际用了它。
  candidates.push({ family: 'Inter', style: 'Regular' });
  let rejected = false;
  const seen = new Set();
  for (const font of candidates) {
    const key = JSON.stringify([font.family, font.style]);
    if (seen.has(key)) continue;
    seen.add(key);
    if (!st.loadedFonts.has(key)) {
      try {
        await figma.loadFontAsync(font);
        st.loadedFonts.add(key);
      } catch {
        rejected = true;
        continue;
      }
    }
    if (rejected || font.family.toLowerCase() !== req.family.toLowerCase()
      || (req.style && font.style.toLowerCase() !== req.style.toLowerCase())) {
      const report = `${wanted} → ${font.family} ${font.style}`;
      if (!st.reportedFonts.has(report)) {
        st.reportedFonts.add(report);
        rebuildLog(`字体回退：${report}`);
      }
    }
    return font;
  }
  throw new Error(`无法加载文字字体：${wanted}`);
}

// ─── 图片获取 ───

function resolveImageUrl(kind, ref) {
  return kind === 'remote' ? '' : ref.replace(/^\/web-assets\//,'');
}

// 按需取服务端光栅化后的 PNG（矢量重建失败时的兜底，结果进缓存避免重复请求）
async function fetchConvertedPng(src) {
  const key = 'png:' + src;
  if (rebuildState.imageCache.has(key)) return rebuildState.imageCache.get(key);
  let bytes = null;
  try {
    bytes = offlineImage(resolveImageUrl('convert', src));
  } catch (e) { /* 交给调用方走灰块 */ }
  rebuildState.imageCache.set(key, bytes);
  return bytes;
}

function assetFileById(id) {
  const a = (rebuildState.dom.assets || []).find(x => x.id === id);
  return a && a.file ? a.file : null;
}

// figma.createImage 只吃 PNG / JPEG / GIF。
// .svg 走矢量重建，.webp/.avif 等交给服务端转成 PNG，
// 否则 createImage 会抛错、整个图片节点被丢掉（表现为大面积素材缺失）
const VECTOR_EXT = /\.svg(\?|#|$)/i;
const FIGMA_SAFE_EXT = /\.(png|jpe?g|gif)(\?|#|$)/i;

function imageKind(ref) {
  if (VECTOR_EXT.test(ref)) return 'vector';
  return FIGMA_SAFE_EXT.test(ref) ? 'raster' : 'convert';
}

function collectImageTasks(node, tasks) {
  if (!node) return;
  if (node.type === 'image') {
    if (node.src) {
      const kind = imageKind(node.src);
      if (kind === 'vector') tasks.set('svg:' + node.src, resolveImageUrl('project', node.src));
      else if (kind === 'convert') tasks.set('project:' + node.src, resolveImageUrl('convert', node.src));
      else tasks.set('project:' + node.src, resolveImageUrl('project', node.src));
    }
    else if (node.remote) tasks.set('remote:' + node.remote, resolveImageUrl('remote', node.remote));
    else if (node.asset) {
      const f = assetFileById(node.asset);
      if (f) tasks.set('asset:' + f, resolveImageUrl('asset', f));
    }
  } else if (node.type === 'region') {
    const reg = (rebuildState.dom.regions || [])[node.regionIndex];
    if (reg && reg.file) tasks.set('asset:' + reg.file, resolveImageUrl('asset', reg.file));
  } else if (node.type === 'element' && node.styles && node.styles.bgSnapshot) {
    for (const piece of node.styles.bgSnapshot) tasks.set('asset:' + piece.file, resolveImageUrl('asset', piece.file));
  } else if (node.type === 'element' && node.styles && node.styles.bgImage) {
    const bg = node.styles.bgImage;
    if (bg.startsWith('http')) tasks.set('remote:' + bg, resolveImageUrl('remote', bg));
    else {
      const p = bg.startsWith('/') ? bg : '/' + bg;
      // 背景图没法做成矢量节点，svg 和 webp 一样交服务端转 PNG
      const direct = imageKind(p) === 'raster';
      tasks.set('project:' + p, resolveImageUrl(direct ? 'project' : 'convert', p));
    }
  }
  for (const c of node.children || []) collectImageTasks(c, tasks);
}

async function fetchPool(entries, concurrency, worker) {
  let i = 0;
  async function next() {
    while (i < entries.length) {
      const idx = i++;
      await worker(entries[idx]);
    }
  }
  const runners = [];
  for (let k = 0; k < Math.min(concurrency, entries.length); k++) runners.push(next());
  await Promise.all(runners);
}

// ─── 样式应用 ───

function gradientPaint(g) {
  const rad = (g.angle * Math.PI) / 180;
  const dx = Math.sin(rad);
  const dy = -Math.cos(rad);
  return {
    type: 'GRADIENT_LINEAR',
    gradientTransform: [
      [dx, -dy, 0.5 - dx / 2],
      [dy, dx, 0.5 - dy / 2],
    ],
    gradientStops: g.stops.map(st => ({
      position: st.pos,
      color: rgba01(st.color),
    })),
  };
}

function applyRadius(node, radius) {
  if (radius && radius.some(r => r > 0)) {
    node.topLeftRadius = radius[0];
    node.topRightRadius = radius[1];
    node.bottomRightRadius = radius[2];
    node.bottomLeftRadius = radius[3];
  }
}

function applyShadows(node, shadows) {
  if (shadows && shadows.length) {
    node.effects = shadows.map(sh => ({
      type: sh.inset ? 'INNER_SHADOW' : 'DROP_SHADOW',
      color: rgba01(sh.color || { r: 0, g: 0, b: 0, a: 0.2 }),
      offset: { x: sh.x, y: sh.y },
      radius: sh.blur,
      spread: sh.spread || 0,
      visible: true,
      blendMode: 'NORMAL',
    }));
  }
}

async function applyBoxStyles(f, s) {
  if (!s) return;

  // 填充：背景图 > 渐变 > 纯色
  if (s.bgSnapshot) {
    applyBackgroundSnapshot(f, s.bgSnapshot);
  } else if (s.bgImage) {
    const key = s.bgImage.startsWith('http')
      ? 'remote:' + s.bgImage
      : 'project:' + (s.bgImage.startsWith('/') ? s.bgImage : '/' + s.bgImage);
    const bytes = rebuildState.imageCache.get(key);
    if (bytes) {
      const img = figma.createImage(bytes);
      f.fills = [{ type: 'IMAGE', imageHash: img.hash, scaleMode: 'FILL' }];
    } else {
      f.fills = [];
      rebuildState.degradations.push(`背景图缺失: ${s.bgImage.slice(0, 50)}`);
    }
  } else if (s.gradient && s.gradient.stops.length >= 2) {
    f.fills = [gradientPaint(s.gradient)];
  } else if (s.background && s.background.a > 0) {
    f.fills = [{ type: 'SOLID', color: rgb01(s.background), opacity: s.background.a }];
  } else {
    f.fills = [];
  }

  // 边框
  const sides = ['top', 'right', 'bottom', 'left'].map(k => (s.borders ? s.borders[k] : null));
  const present = sides.filter(Boolean);
  if (present.length) {
    const first = present[0];
    if (first.color) {
      f.strokes = [{ type: 'SOLID', color: rgb01(first.color), opacity: first.color.a }];
    }
    f.strokeAlign = 'INSIDE';
    const widths = sides.map(b => (b ? b.w : 0));
    const nonzero = widths.filter(w => w > 0);
    const uniform = nonzero.length && nonzero.every(w => w === nonzero[0]) && nonzero.length === 4;
    if (uniform) {
      f.strokeWeight = nonzero[0];
    } else {
      f.strokeWeight = Math.max(...widths, 0.01);
      try {
        f.strokeTopWeight = widths[0];
        f.strokeRightWeight = widths[1];
        f.strokeBottomWeight = widths[2];
        f.strokeLeftWeight = widths[3];
      } catch (e) { /* 旧版 API 不支持单边宽度 */ }
    }
    if (first.style === 'dashed' || first.style === 'dotted') {
      try { f.dashPattern = [first.w * 2, first.w * 2]; } catch (e) {}
    }
  }

  applyRadius(f, s.radius);
  applyShadows(f, s.shadows);

  // 模糊效果：backdrop-filter → BACKGROUND_BLUR（毛玻璃），filter → LAYER_BLUR
  const blurs = [];
  if (s.filterBlur) blurs.push({ type: 'LAYER_BLUR', radius: s.filterBlur, visible: true });
  if (s.backdropBlur) blurs.push({ type: 'BACKGROUND_BLUR', radius: s.backdropBlur, visible: true });
  if (blurs.length) {
    const existing = Array.isArray(f.effects) ? [...f.effects] : [];
    f.effects = [...existing, ...blurs];
  }

  if (typeof s.opacity === 'number' && s.opacity < 1) f.opacity = Math.max(0, s.opacity);
  f.clipsContent = !!s.overflowHidden;
}

function applyBackgroundSnapshot(frame, pieces) {
  frame.fills = [];
  for (const piece of pieces) {
    const bytes = rebuildState.imageCache.get('asset:' + piece.file);
    if (!bytes) { rebuildState.degradations.push(`背景纹理缺失：${piece.file}`); continue; }
    const background = figma.createRectangle();
    background.name = '背景纹理';
    background.resize(Math.max(piece.w, 0.01), Math.max(piece.h, 0.01));
    background.fills = [{ type: 'IMAGE', imageHash: figma.createImage(bytes).hash, scaleMode: 'FILL' }];
    frame.appendChild(background);
    background.x = piece.x;
    background.y = piece.y;
  }
}

// ─── 节点构建 ───

// 普通 DOM 包装层不会隔离 z-index，Figma Frame 却会隔离。
// 定位模式按真实 CSS 上下文组织覆盖层；Auto Layout 保留原来的流式层级。
function preparePaintTree(root) {
  if (!root || !root.children) return root;
  const promoted = [];
  const isContext = node => {
    const s = node.stacking || {};
    return s.context || typeof s.zIndex === 'number' || ['fixed', 'sticky'].includes(s.position);
  };
  function clipped(node, ancestors) {
    if (node.stacking && node.stacking.position === 'fixed') return node;
    for (const clip of [...ancestors].reverse()) {
      node = {
        type: 'element', tag: 'div', name: `${clip.name} [裁剪范围]`, rect: clip.rect,
        stacking: node.stacking, children: [node],
        styles: { background: null, gradient: null, bgImage: null,
          borders: { top: null, right: null, bottom: null, left: null },
          radius: clip.styles.radius, shadows: [], opacity: 1, overflowHidden: true },
      };
    }
    return node;
  }
  function visit(parent, clips) {
    const kept = [];
    for (const child of parent.children || []) {
      if (isContext(child)) {
        preparePaintTree(child);
        if (parent !== root) promoted.push(clipped(child, clips));
        else kept.push(child);
      } else {
        const nextClips = child.styles && child.styles.overflowHidden ? [...clips, child] : clips;
        visit(child, nextClips);
        kept.push(child);
      }
    }
    parent.children = kept;
  }
  visit(root, []);
  root.children.push(...promoted);
  return root;
}

function sortForPainting(nodes) {
  const key = node => {
    const s = node.stacking || {};
    const z = typeof s.zIndex === 'number' ? s.zIndex : null;
    const positioned = s.position && s.position !== 'static';
    const group = z !== null && z < 0 ? 0 : z !== null && z > 0 ? 3
      : positioned || s.context || z === 0 ? 2 : 1;
    return [group, z || 0, s.order || 0, typeof s.sequence === 'number' ? s.sequence : null];
  };
  return (nodes || []).map((node, index) => ({ node, index, key: key(node) }))
    .sort((a, b) => a.key[0] - b.key[0] || a.key[1] - b.key[1]
      || a.key[2] - b.key[2]
      || (a.key[3] === null ? a.index : a.key[3]) - (b.key[3] === null ? b.index : b.key[3]) || a.index - b.index)
    .map(item => item.node);
}

async function buildNode(node) {
  const st = rebuildState;
  if (st.created >= st.maxNodes) { st.truncated = true; return null; }
  st.created++;
  try {
    switch (node.type) {
      case 'text': return await buildTextNode(node);
      case 'image': return await buildImageNode(node);
      case 'svg': return await buildSvgNodeWithFallback(node);
      case 'region': return buildRegionNode(node);
      case 'transform': return await buildTransformNode(node);
      default: return await buildFrameNode(node);
    }
  } catch (e) {
    st.degradations.push(`跳过 ${node.name || node.type}: ${e.message}`);
    return null;
  }
}

async function buildTransformNode(node) {
  const frame = figma.createFrame();
  frame.name = node.name || '旋转容器';
  frame.resize(Math.max(node.rect.w, .01), Math.max(node.rect.h, .01));
  frame.fills = [];
  frame.clipsContent = false;
  const source = node.children[0], content = await buildNode(source);
  if (!content) return frame;
  frame.appendChild(content);
  const { a, b, c, d } = node.rotation;
  const w = source.rect.w, h = source.rect.h;
  const x = -Math.min(0, a * w, c * h, a * w + c * h);
  const y = -Math.min(0, b * w, d * h, b * w + d * h);
  content.relativeTransform = [[a, c, x], [b, d, y]];
  return frame;
}

function retainVisibleText(frame, source) {
  if (!frame.clipsContent) return;
  const s = source.styles || {};
  if ((s.background && s.background.a > 0) || s.gradient || s.bgImage
    || (s.radius || []).some(v => v > 0) || (s.shadows || []).length
    || Object.values(s.borders || {}).some(Boolean)) return;
  const sourceTexts = [];
  function inspect(node) {
    if (node.type === 'text') { sourceTexts.push(node); return true; }
    if (node.type !== 'element') return false;
    return (node.children || []).every(inspect);
  }
  if (!(source.children || []).every(inspect) || !sourceTexts.length) return;
  if (sourceTexts.some(t => (t.styles && (t.styles.lineClamp || t.styles.ellipsis))
    || t.rect.x < source.rect.x - 1 || t.rect.y < source.rect.y - 1
    || t.rect.x + t.rect.w > source.rect.x + source.rect.w + 1
    || t.rect.y + t.rect.h > source.rect.y + source.rect.h + 1)) return;
  let overflow = false;
  function check(parent, x, y) {
    for (const child of parent.children || []) {
      const cx = x + child.x, cy = y + child.y;
      if (child.type === 'TEXT') {
        if (cx < -1 || cy < -1 || cx + child.width > frame.width + 1 || cy + child.height > frame.height + 1) overflow = true;
      } else if ('children' in child) check(child, cx, cy);
    }
  }
  check(frame, 0, 0);
  if (overflow) {
    frame.clipsContent = false;
    rebuildState.degradations.push(`文字已完整保留：${source.name || '文本容器'}（字体尺寸与网页不同）`);
  }
}

async function buildFrameNode(node) {
  const f = figma.createFrame();
  f.name = node.name || node.tag || 'element';
  f.resize(Math.max(node.rect.w, 0.01), Math.max(node.rect.h, 0.01));
  await applyBoxStyles(f, node.styles);
  const backgrounds = f.children.map(n => ({ node: n, x: n.x, y: n.y }));

  const auto = rebuildState.autoLayout && node.layout ? node.layout : null;
  const children = auto ? [...(node.children || [])] : sortForPainting(node.children);
  // Figma 没有 row-reverse / column-reverse，用倒序子节点等价表达
  if (auto && auto.reverse) children.reverse();

  const built = [];
  const builtSources = [];
  for (const child of children) {
    const c = await buildNode(child);
    if (!c) continue;
    f.appendChild(c);
    if (!auto) {
      // 绝对定位：坐标就是网页里的真实位置
      c.x = child.rect.x - node.rect.x;
      c.y = child.rect.y - node.rect.y;
    }
    built.push(c);
    builtSources.push(child);
  }

  if (auto && built.length) {
    applyAutoLayout(f, node, auto, built);
    for (const background of backgrounds) {
      background.node.layoutPositioning = 'ABSOLUTE';
      background.node.x = background.x;
      background.node.y = background.y;
    }
    // 绝对定位和固定定位的覆盖层不参与 flex 排列。
    for (let i = 0; i < built.length; i++) {
      const child = builtSources[i];
      if (!child || !child.stacking || !['absolute', 'fixed'].includes(child.stacking.position)) continue;
      try { built[i].layoutPositioning = 'ABSOLUTE'; } catch (e) {}
      built[i].x = child.rect.x - node.rect.x;
      built[i].y = child.rect.y - node.rect.y;
    }
  }
  retainVisibleText(f, node);
  return f;
}

/**
 * 套用 Auto Layout。
 *
 * 子节点一律固定尺寸：既保住捕获时的几何，又让容器具备可编辑的排列语义
 * （拖动、增删会自动重排）。推断 HUG/FILL 更"地道"，但推错一处整块就垮，
 * 而固定尺寸最差也只是退化成一个规整的绝对布局。
 */
function applyAutoLayout(frame, node, layout, built) {
  try {
    frame.layoutMode = layout.mode;
    frame.itemSpacing = Math.max(layout.gap || 0, 0);
    frame.paddingTop = layout.padding.t;
    frame.paddingRight = layout.padding.r;
    frame.paddingBottom = layout.padding.b;
    frame.paddingLeft = layout.padding.l;
    frame.primaryAxisAlignItems = layout.primary;
    frame.counterAxisAlignItems = layout.counter;
    if (layout.wrap) {
      try {
        frame.layoutWrap = 'WRAP';
        frame.counterAxisSpacing = Math.max(layout.crossGap || 0, 0);
      } catch (e) { /* 旧版 API 不支持换行 */ }
    }
    // 容器保持捕获尺寸，不要 HUG 到内容大小
    frame.primaryAxisSizingMode = 'FIXED';
    frame.counterAxisSizingMode = 'FIXED';
    frame.resize(Math.max(node.rect.w, 0.01), Math.max(node.rect.h, 0.01));

    for (const c of built) {
      try {
        c.layoutSizingHorizontal = 'FIXED';
        c.layoutSizingVertical = 'FIXED';
      } catch (e) { /* 文本等节点可能不支持，保持默认 */ }
    }
    rebuildState.autoLayoutCount++;
  } catch (e) {
    // 套不上就退回绝对定位，别让整棵子树垮掉
    try { frame.layoutMode = 'NONE'; } catch (e2) { /* 已经是 NONE */ }
    for (const c of built) {
      const src = (node.children || []).find(x => (x.name || '') === c.name);
      if (src && src.rect) {
        c.x = src.rect.x - node.rect.x;
        c.y = src.rect.y - node.rect.y;
      }
    }
    rebuildState.degradations.push(`Auto Layout 套用失败，退回绝对定位: ${node.name || node.tag}`);
  }
}

/**
 * 原文是否本来就是多行。
 *
 * 捕获到的 rect.w 是文字的墨水宽度，不是容器宽度。单行文案要是被锁成这个宽度，
 * 只要 Figma 里的字体比网页里宽一点点就会被挤成两行 —— 导航项因此错位、折行混乱。
 * 所以单行走自动宽度（永不换行），只有本来就折了行的才锁宽度按原样折。
 *
 * 单行的 rect.h 是墨水高度（约 1.2~1.4 倍字号），通常小于行高；
 * 两行则至少是「行高 + 墨水高」，用 1.6 倍行高做阈值足够分开。
 */
/**
 * 用字距把文本压/拉回捕获时的尺寸。
 *
 * 字体凑不齐时，几何数据（按捕获机器的字体量的）和 Figma 实际排版必然对不上，
 * 表现为撑开、提前折行、压住下面的元素。这里牺牲一点字形间距换版面对齐 ——
 * 对设计交付来说，版面不错位通常比字距精确更重要。
 *
 * 是主动改变设计数据，所以默认关闭，由用户显式开启。
 */
const FIT_MAX_SHIFT_RATIO = 0.08;  // 字距调整幅度上限，超过就太难看了
const FIT_TOLERANCE_PX = 1;

function fitTextToCapturedBox(t, node, multiline) {
  if (!node.rect) return;
  const chars = (node.text || '').length;
  if (chars < 2) return;               // 单字调字距没有意义
  const fontSize = t.fontSize || 16;
  const limit = fontSize * FIT_MAX_SHIFT_RATIO;
  const base = (t.letterSpacing && t.letterSpacing.unit === 'PIXELS') ? t.letterSpacing.value : 0;

  // 单行比宽度；多行宽度被锁死，只能靠压字距把行数压回去
  const target = multiline ? node.rect.h : node.rect.w;
  if (!(target > 0)) return;

  let best = base;
  let bestErr = Math.abs((multiline ? t.height : t.width) - target);

  // 迭代逼近：Figma 改完属性后尺寸是同步更新的，两三轮就够
  for (let i = 0; i < 4; i++) {
    const cur = multiline ? t.height : t.width;
    const err = cur - target;
    if (Math.abs(err) <= FIT_TOLERANCE_PX) break;
    // 多行时高度差要换算成宽度差再摊到字符上，直接按高度调会调过头
    const widthErr = multiline ? err * (node.rect.w / Math.max(fontSize, 1)) : err;
    const next = Math.max(-limit, Math.min(limit, best - widthErr / chars));
    if (Math.abs(next - best) < 0.01) break;
    best = next;
    try { t.letterSpacing = { unit: 'PIXELS', value: best }; } catch (e) { return; }
    const nowErr = Math.abs((multiline ? t.height : t.width) - target);
    if (nowErr < bestErr) bestErr = nowErr; else break;
  }

  if (bestErr > FIT_TOLERANCE_PX && Math.abs(best) >= limit - 0.01) {
    rebuildState.degradations.push(
      `字距已调到上限仍对不齐: "${(node.text || '').slice(0, 16)}"`);
  }
}

// 偏差超过这个比例且超过 2px 才算数，避免把亚像素舍入当问题报。
// 阈值不能定高：真实踩到的那次（页面用 Songti SC 排、Figma 按 Noto Serif SC 排）
// 标题串只差 2.75%，肉眼已经明显错位。同字体时两边差异一般在 1% 以内
const TEXT_DRIFT_RATIO = 0.015;
const TEXT_DRIFT_MIN_PX = 2;

/**
 * 量一下 Figma 排出来的文本和捕获到的几何差多少。
 *
 * 这是唯一能客观测量保真度的地方：字体名对不对是中间判断，
 * 名字合理但排版仍然错位的情况真实存在（Noto Serif SC 确实存在，
 * 但页面实际用的是 Songti SC，宽 2.7%）。直接比最终尺寸能把这类问题兜住。
 *
 * 单行文本自动宽度，比宽度；多行文本宽度被锁死，只能比高度。
 */
function measureTextDrift(t, node, multiline) {
  const st = rebuildState;
  if (!node.rect) return;
  const actual = multiline ? t.height : t.width;
  const expected = multiline ? node.rect.h : node.rect.w;
  if (!(expected > 0)) return;

  const diff = Math.abs(actual - expected);
  if (diff < TEXT_DRIFT_MIN_PX || diff / expected < TEXT_DRIFT_RATIO) return;

  st.drift.push({
    text: (node.text || '').slice(0, 24),
    axis: multiline ? 'H' : 'W',
    expected: Math.round(expected),
    actual: Math.round(actual),
    ratio: diff / expected,
  });
}

function isMultilineText(rect, s) {
  if (!rect || !(rect.h > 0)) return false;
  const lh = (s && s.lineHeight) || ((s && s.fontSize) || 16) * 1.2;
  return rect.h > lh * 1.6;
}

async function buildTextNode(node) {
  const s = node.styles || {};
  const font = await resolveFont(s);
  const t = figma.createText();
  t.name = node.name || 'text';
  t.fontName = font;
  t.characters = node.text;
  t.fontSize = s.fontSize || 16;
  if (s.lineHeight) t.lineHeight = { unit: 'PIXELS', value: s.lineHeight };
  else t.lineHeight = { unit: 'AUTO' };
  if (s.letterSpacing) t.letterSpacing = { unit: 'PIXELS', value: s.letterSpacing };
  t.textAlignHorizontal = { center: 'CENTER', right: 'RIGHT', justify: 'JUSTIFIED' }[s.textAlign] || 'LEFT';
  if (s.color) t.fills = [{ type: 'SOLID', color: rgb01(s.color), opacity: s.color.a }];
  if (typeof s.opacity === 'number') t.opacity = Math.max(0, Math.min(s.opacity, 1));
  if (s.textDecoration && s.textDecoration.includes('underline')) t.textDecoration = 'UNDERLINE';
  else if (s.textDecoration && s.textDecoration.includes('line-through')) t.textDecoration = 'STRIKETHROUGH';
  if (s.textTransform === 'uppercase') t.textCase = 'UPPER';
  else if (s.textTransform === 'lowercase') t.textCase = 'LOWER';
  else if (s.textTransform === 'capitalize') t.textCase = 'TITLE';

  const w = node.rect && node.rect.w;
  const multiline = isMultilineText(node.rect, s) && w > 0;
  if (multiline) {
    t.textAutoResize = 'HEIGHT';
    t.resize(Math.ceil(w), t.height);
  } else {
    t.textAutoResize = 'WIDTH_AND_HEIGHT';
  }

  if (rebuildState.fitText) fitTextToCapturedBox(t, node, multiline);
  measureTextDrift(t, node, multiline);

  // 网页上被 line-clamp / ellipsis 截断的文本，在 Figma 里也截断
  if (s.lineClamp > 0) {
    try {
      t.textTruncation = 'ENDING';
      t.maxLines = s.lineClamp;
    } catch (e) { /* 旧版 API 无 maxLines */ }
  } else if (s.ellipsis) {
    try { t.textTruncation = 'ENDING'; } catch (e) { /* 同上 */ }
  }
  return t;
}

function placeImageContent(content, node) {
  const box = node.rect, paint = node.contentRect || box;
  let result = content;
  if (Math.abs(paint.x - box.x) > 0.1 || Math.abs(paint.y - box.y) > 0.1
      || Math.abs(paint.w - box.w) > 0.1 || Math.abs(paint.h - box.h) > 0.1) {
    result = figma.createFrame();
    result.fills = [];
    result.resize(Math.max(box.w, 0.01), Math.max(box.h, 0.01));
    result.clipsContent = true;
    result.appendChild(content);
    content.x = paint.x - box.x;
    content.y = paint.y - box.y;
  }
  result.name = node.name || 'image';
  const s = node.styles || {};
  applyRadius(result, s.radius);
  applyShadows(result, s.shadows);
  if (typeof s.opacity === 'number') result.opacity = Math.max(0, Math.min(1, s.opacity));
  return result;
}

async function buildImageNode(node) {
  const contentRect = node.contentRect || node.rect;
  // <img src="*.svg"> 重建为矢量而不是图片填充：
  // createImage 根本解不了 SVG，硬塞会抛错导致整个图标节点消失
  if (node.src && VECTOR_EXT.test(node.src)) {
    const svg = rebuildState.svgCache.get('svg:' + node.src);
    if (svg) {
      try {
        const content = buildSvgNode({ name: node.name, svg, rect: contentRect, styles: { opacity: 1 } });
        return placeImageContent(content, node);
      } catch (e) {
        // 带上真实原因，否则只能看到「图标没了」，查不出是解析失败还是没取到
        rebuildState.degradations.push(`SVG 矢量重建失败(${e.message})，改用位图: ${node.src}`);
      }
    } else {
      rebuildState.degradations.push(`SVG 未取到，改用位图: ${node.src}`);
    }
    // 兜底：让服务端把 SVG 光栅化成 PNG。
    // 宁可是一张清晰位图，也不要留个灰方块
    const png = await fetchConvertedPng(node.src);
    if (png) {
      const r = figma.createRectangle();
      r.name = (node.name || 'svg') + ' [raster]';
      r.resize(Math.max(contentRect.w, 0.01), Math.max(contentRect.h, 0.01));
      const img = figma.createImage(png);
      r.fills = [{ type: 'IMAGE', imageHash: img.hash, scaleMode: 'FIT' }];
      return placeImageContent(r, node);
    }
  }

  const rect = figma.createRectangle();
  rect.name = node.name || 'image';
  rect.resize(Math.max(contentRect.w, 0.01), Math.max(contentRect.h, 0.01));

  let key = null;
  if (node.src) key = 'project:' + node.src;
  else if (node.remote) key = 'remote:' + node.remote;
  else if (node.asset) {
    const f = assetFileById(node.asset);
    if (f) key = 'asset:' + f;
  }
  const bytes = key && rebuildState.imageCache.get(key);
  if (bytes) {
    let img;
    try { img = figma.createImage(bytes); }
    catch (error) {
      const png = node.src ? await fetchConvertedPng(node.src) : null;
      if (!png) throw error;
      img = figma.createImage(png);
    }
    rect.fills = [{ type: 'IMAGE', imageHash: img.hash, scaleMode: 'FILL' }];
  } else {
    rect.fills = [{ type: 'SOLID', color: { r: 0.9, g: 0.9, b: 0.92 } }];
    rebuildState.degradations.push(`图片缺失: ${node.name || 'image'}`);
  }

  return placeImageContent(rect, node);
}

function buildSvgNode(node) {
  const n = figma.createNodeFromSvg(node.svg);
  n.name = node.name || 'svg';
  // createNodeFromSvg 建出来的 Frame 尺寸是 SVG 内在尺寸，resize 只改画框不缩内容。
  // CSS 把图标放大缩小过时（例如 72 的图标显示成 56），直接 resize 会让矢量
  // 停在角落、画框里一片空白，看着就像图标没出来。先按比例 rescale 再对齐画框。
  const tw = Math.max(node.rect.w, 0.01);
  const th = Math.max(node.rect.h, 0.01);
  if (n.width > 0.01) {
    const scale = tw / n.width;
    if (Math.abs(scale - 1) > 0.01) {
      try { n.rescale(scale); } catch (e) { /* 旧版无 rescale，退回 resize */ }
    }
  }
  n.resize(tw, th);
  if (node.styles && typeof node.styles.opacity === 'number' && node.styles.opacity < 1) {
    n.opacity = node.styles.opacity;
  }
  return n;
}

async function buildSvgNodeWithFallback(node) {
  try { return buildSvgNode(node); }
  catch (error) {
    const bytes = node.fallbackSrc ? await fetchConvertedPng(node.fallbackSrc) : null;
    if (!bytes) throw error;
    const rect = figma.createRectangle();
    rect.name = `${node.name || 'svg'} [图片保留]`;
    rect.resize(Math.max(node.rect.w, 0.01), Math.max(node.rect.h, 0.01));
    rect.fills = [{ type: 'IMAGE', imageHash: figma.createImage(bytes).hash, scaleMode: 'FIT' }];
    if (node.styles && typeof node.styles.opacity === 'number') rect.opacity = node.styles.opacity;
    rebuildState.degradations.push(`SVG 已用图片保留：${node.name || 'svg'}（${error.message}）`);
    return rect;
  }
}

function buildRegionNode(node) {
  const region = (rebuildState.dom.regions || [])[node.regionIndex];
  const rect = figma.createRectangle();
  rect.name = `${node.name || 'region'} [${node.reason}]`;
  rect.resize(Math.max(node.rect.w, 0.01), Math.max(node.rect.h, 0.01));

  const bytes = region && region.file ? rebuildState.imageCache.get('asset:' + region.file) : null;
  if (bytes) {
    const img = figma.createImage(bytes);
    rect.fills = [{ type: 'IMAGE', imageHash: img.hash, scaleMode: 'FILL' }];
  } else {
    rect.fills = [{ type: 'SOLID', color: { r: 0.88, g: 0.88, b: 0.9 } }];
    rebuildState.degradations.push(`区域截图缺失: ${node.reason}`);
  }
  return rect;
}

// ─── 主流程 ───

async function rebuildFromDOM(dom, snapshotId, size = 'pc', route = '/') {
  const sizeLabel = size === 'pc' ? 'PC' : '移动端';
  rebuildLog(`开始重建可编辑画布: ${snapshotId} ${route} [${sizeLabel}]`);


  rebuildState = {
    dom,
    fontMap: null,
    loadedFonts: new Set(),
    reportedFonts: new Set(),
    degradations: [],
    imageCache: new Map(),
    svgCache: new Map(),
    drift: [], // 文本实际尺寸与捕获几何的偏差
    fitText: currentFitText,
    autoLayout: currentLayoutMode === 'auto',
    autoLayoutCount: 0,
    created: 0,
    // 与 dom-serializer 的 MAX_NODES 对齐。原先 500 远低于序列化上限，
    // 稍大的页面（report-site 有 1203 个节点）会被静默砍掉后半截，
    // 表现为「某个标题以下的内容全没了」
    maxNodes: 3000,
    truncated: false,
  };
  if (!rebuildState.autoLayout) dom.root = preparePaintTree(dom.root);

  // 字体准备
  await figma.loadFontAsync({ family: 'Inter', style: 'Regular' });
  rebuildState.loadedFonts.add(JSON.stringify(['Inter', 'Regular']));
  rebuildState.fontMap = buildFontMap(await figma.listAvailableFontsAsync());
  reportMissingFonts(dom);

  // 预取图片（并发 5）
  const tasks = new Map();
  collectImageTasks(dom.root, tasks);
  if (tasks.size) {
    rebuildLog(`预取 ${tasks.size} 张图片…`);
    await fetchPool([...tasks.entries()], 5, async ([key, url]) => {
      try {
        const bytes = offlineImage(url);
        if (key.indexOf('svg:') === 0) throw new Error('外部矢量已由捕获端栅格化');
        rebuildState.imageCache.set(key,bytes);
      } catch (e) {
        rebuildState.degradations.push(`图片加载失败: ${key.slice(0, 60)}`);
      }
    });
  }

  // 页面 Frame（body 直接子元素重建进去）
  const pageFrame = figma.createFrame();
  stagedFrames.push(pageFrame);
  const sourceTitle = /^https?:\/\//.test(dom.page.url || '') ? dom.page.title : null;
  pageFrame.name = `${sourceTitle || snapshotId} · ${sizeLabel} 可编辑${route === '/' ? '' : ' ' + route}`;
  const pageW = Math.max(dom.page.width, 1);
  const pageH = Math.max(dom.page.height, 1);
  pageFrame.resize(pageW, pageH);
  pageFrame.clipsContent = true;

  // body 背景应用到页面 Frame
  const rootStyles = dom.root.styles || {};
  if (rootStyles.bgSnapshot) {
    applyBackgroundSnapshot(pageFrame, rootStyles.bgSnapshot);
  } else if (rootStyles.gradient && rootStyles.gradient.stops.length >= 2) {
    pageFrame.fills = [gradientPaint(rootStyles.gradient)];
  } else if (rootStyles.background && rootStyles.background.a > 0) {
    pageFrame.fills = [{ type: 'SOLID', color: rgb01(rootStyles.background), opacity: rootStyles.background.a }];
  } else {
    pageFrame.fills = [{ type: 'SOLID', color: { r: 1, g: 1, b: 1 } }];
  }

  for (const child of sortForPainting(dom.root.children)) {
    if (rebuildState.created >= rebuildState.maxNodes) { rebuildState.truncated = true; break; }
    const n = await buildNode(child);
    if (n) {
      pageFrame.appendChild(n);
      n.x = child.rect.x;
      n.y = child.rect.y;
    }
  }

  const frame = pageFrame;
  frame.name = sourceTitle || snapshotId;
  const right = Math.max(0,...figma.currentPage.children.filter(n=>n.id!==frame.id).map(n=>n.x+n.width));
  frame.x = right + 120; frame.y = 0;
  figma.currentPage.selection = [frame];
  figma.viewport.scrollAndZoomIntoView([frame]);

  // 汇总报告
  const d = rebuildState.degradations;
  rebuildLog(`${sizeLabel}重建完成: ${rebuildState.created} 节点`
    + (rebuildState.autoLayout ? `，其中 ${rebuildState.autoLayoutCount} 个容器套了 Auto Layout` : ''));
  if (rebuildState.autoLayout && !rebuildState.autoLayoutCount) {
    rebuildLog('提示: 本次快照没有布局信息，需要用新版重新拍一次才有 Auto Layout');
  }
  if (rebuildState.truncated) {
    // 截断意味着画布是残缺的，只写进日志容易被当成正常完成
    rebuildLog(`警告: 超出 ${rebuildState.maxNodes} 节点上限，页面后半部分未重建`);
    figma.notify(`内容超出 ${rebuildState.maxNodes} 节点上限，画布不完整`, { error: true, timeout: 5000 });
  }
  if (d.length) {
    rebuildLog(`降级 ${d.length} 项:`);
    d.slice(0, 8).forEach(x => rebuildLog(`   · ${x}`));
    if (d.length > 8) rebuildLog(`   · ...还有 ${d.length - 8} 项`);
  }

  // 排版偏差：字体名看着对但排出来仍然错位时，只有这里能看出来
  const drift = rebuildState.drift;
  if (drift.length) {
    const worst = drift.slice().sort((a, b) => b.ratio - a.ratio);
    const pct = (x) => `${(x.ratio * 100).toFixed(0)}%`;
    rebuildLog(`排版偏差 ${drift.length} 处（文字实际尺寸与网页不一致）:`);
    worst.slice(0, 5).forEach(x =>
      rebuildLog(`   · ${x.axis} ${x.expected}→${x.actual} (+${pct(x)}) "${x.text}"`));
    if (drift.length > 5) rebuildLog(`   · ...还有 ${drift.length - 5} 处`);
    rebuildLog('   多为字体不一致所致，按上面的缺字体提示补装可消除');
  }
  if (rebuildState.truncated) throw new Error(`超出 ${rebuildState.maxNodes} 节点上限，画布不完整`);
  const result = {
    frameId: frame.id, pageFrameId: pageFrame.id, size, route,
    nodeCount: rebuildState.created, layoutMode: currentLayoutMode, fitText: rebuildState.fitText,
    warnings: [...d], rendererVersion: RENDERER_VERSION,
  };
  frame.setPluginData('web-to-figma-renderer', JSON.stringify(result));
  figma.notify(`${snapshotId} 可编辑画布已生成`);
  return result;
}


function validateTree(root) {
  const queue=[root];let total=0;
  while(queue.length) {
    const node=queue.pop();
    if(!node||typeof node!=='object'||!['element','text','svg','image','region','transform'].includes(node.type)||++total>12000)throw new Error('图层结构无效');
    if(node.type==='svg' && (typeof node.svg!=='string'||node.svg.length>500000
      ||/<(?:script|foreignObject|iframe|object|embed)\b|\bon[a-z]+\s*=|(?:href|src)\s*=\s*['"](?!#)/i.test(node.svg))) {
      node.type='element';delete node.svg;
    }
    if(Array.isArray(node.children))for(const child of node.children)queue.push(child);
  }
}
figma.showUI(__html__,{width:360,height:360,title:'Labs Design · 导入网页图层',themeColors:true});
figma.ui.onmessage=async event=>{
  if(event.type==='cancel')return figma.closePlugin();
  if(event.type==='resize'){const height=Number(event.height);if(Number.isFinite(height))figma.ui.resize(360,Math.round(Math.min(640,Math.max(200,height))));return;}
  if(event.type!=='import'||busy)return;
  busy=true;
  try {
    const document=event.document;
    if(document?.format!=='labs-figma-capture/1'||!document.views||typeof document.title!=='string')throw new Error('选择有效的 Labs 图层包 JSON');
    currentLayoutMode=event.layout==='auto'?'auto':'absolute';
    const results=[];
    for(const key of ['pc','mobile']){
      const view=document.views[key];if(!view)continue;
      if(!view.dom?.page||!Number.isFinite(view.dom.page.width)||!Number.isFinite(view.dom.page.height)
        ||view.dom.page.width<1||view.dom.page.width>16000||view.dom.page.height<1||view.dom.page.height>90000)throw new Error('图层包画板尺寸无效');
      validateTree(view.dom.root);
      offlineAssets=view.assets||{};
      results.push(await rebuildFromDOM(view.dom,document.title,key));
    }
    if(!results.length)throw new Error('图层包没有可导入的画板');
    figma.ui.postMessage({type:'done',results});
  } catch(error){
    for(const frame of stagedFrames.reverse())if(!frame.removed)frame.remove();
    figma.ui.postMessage({type:'error',message:String(error.message||error)});
  }
  finally{busy=false;offlineAssets={};stagedFrames=[];}
};
