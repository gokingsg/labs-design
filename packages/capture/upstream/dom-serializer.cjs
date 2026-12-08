/**
 * DOM Serializer - 在 Puppeteer 页面上下文中执行
 * 将渲染后的 DOM 树序列化为 Figma 可重建的 JSON 结构
 *
 * 注意：serializeDOM 必须是完全自包含的函数，
 * 不能引用模块作用域的任何变量（Puppeteer 会序列化函数源码注入页面）。
 */

/* eslint-disable */
async function serializeDOM(options = {}) {
  window.scrollTo(0, 0);

  const SKIP_TAGS = new Set(['SCRIPT', 'STYLE', 'NOSCRIPT', 'LINK', 'META', 'HEAD', 'TITLE', 'TEMPLATE', 'BR', 'HR']);
  const REGION_TAGS = new Set(['CANVAS', 'IFRAME', 'VIDEO']);
  const MAX_NODES = 3000;

  const fonts = new Set();

  // 页面通过 @font-face 自带的字体家族。
  // 自带字体的项目在任何机器上渲染都一致；只靠系统字体回退的项目，
  // 换台机器（甚至换个 Figma 客户端）字体就变了，而几何数据是按
  // 捕获时那套字体量的 —— 版面必然错位。这份清单让下游能把两者分开报。
  const embeddedFamilies = new Set();
  try {
    for (const f of document.fonts) {
      const fam = String(f.family || '').trim().replace(/^["']|["']$/g, '');
      if (fam) embeddedFamilies.add(fam);
    }
  } catch { /* 老浏览器没有 document.fonts，当作全是系统字体 */ }
  const assets = [];
  const regions = [];
  const stats = { elements: 0, texts: 0, images: 0, svgs: 0, regions: 0, skipped: 0 };
  const warnings = [];
  let nodeCount = 0;
  let rotationIndex = 0;
  const activeRotations = [];

  // ─── 工具函数 ───

  function px(v) {
    const n = parseFloat(v);
    return isNaN(n) ? 0 : n;
  }

  function round(n) {
    return Math.round(n * 100) / 100;
  }

  function roundRect(r) {
    return { x: round(r.x), y: round(r.y), w: round(r.width), h: round(r.height) };
  }

  // 解析 rgb()/rgba() → {r,g,b,a} (0-255 + alpha)
  function parseColor(str) {
    if (!str) return null;
    const m = String(str).match(/rgba?\(\s*([\d.]+)[,\s]+([\d.]+)[,\s]+([\d.]+)(?:\s*[,/]\s*([\d.]+%?))?\s*\)/);
    if (!m) return null;
    let a = 1;
    if (m[4] !== undefined) {
      a = m[4].endsWith('%') ? parseFloat(m[4]) / 100 : parseFloat(m[4]);
    }
    if (isNaN(a)) a = 1;
    return { r: Math.round(+m[1]), g: Math.round(+m[2]), b: Math.round(+m[3]), a: round(a) };
  }

  function parseHex(str) {
    const m = String(str).match(/^#([0-9a-fA-F]{3,8})$/);
    if (!m) return null;
    let h = m[1];
    if (h.length === 3 || h.length === 4) h = h.split('').map(c => c + c).join('');
    const r = parseInt(h.slice(0, 2), 16);
    const g = parseInt(h.slice(2, 4), 16);
    const b = parseInt(h.slice(4, 6), 16);
    const a = h.length === 8 ? round(parseInt(h.slice(6, 8), 16) / 255) : 1;
    return { r, g, b, a };
  }

  function parseColorAny(str) {
    if (!str) return null;
    str = str.trim();
    if (str.startsWith('#')) return parseHex(str);
    if (str.startsWith('rgb')) return parseColor(str);
    return null;
  }

  // 按顶层逗号切分（忽略括号内的逗号）
  function splitTop(str) {
    const parts = [];
    let depth = 0, cur = '';
    for (const ch of str) {
      if (ch === '(') depth++;
      if (ch === ')') depth--;
      if (ch === ',' && depth === 0) { parts.push(cur); cur = ''; }
      else cur += ch;
    }
    if (cur.trim()) parts.push(cur);
    return parts.map(s => s.trim());
  }

  // 解析 box-shadow（支持多层）
  function parseShadows(value) {
    if (!value || value === 'none') return [];
    const layers = splitTop(value);
    const out = [];
    for (const layer of layers) {
      const inset = /\binset\b/.test(layer);
      const cm = layer.match(/rgba?\([^)]*\)|#[0-9a-fA-F]{3,8}/);
      const color = cm ? parseColorAny(cm[0]) : { r: 0, g: 0, b: 0, a: 0.2 };
      const rest = layer.replace(/rgba?\([^)]*\)|#[0-9a-fA-F]{3,8}/, '').replace(/\binset\b/, '');
      const nums = rest.trim().split(/\s+/).map(parseFloat).filter(n => !isNaN(n));
      if (nums.length < 2) continue;
      out.push({
        inset,
        x: round(nums[0] || 0),
        y: round(nums[1] || 0),
        blur: round(nums[2] || 0),
        spread: round(nums[3] || 0),
        color,
      });
    }
    return out;
  }

  // 解析 linear-gradient
  function parseGradient(bgImage) {
    if (!bgImage || bgImage === 'none') return null;
    const start = bgImage.indexOf('linear-gradient(');
    if (start === -1) return null;
    // 找到匹配的右括号
    let depth = 0, end = -1;
    for (let i = start + 'linear-gradient('.length; i < bgImage.length; i++) {
      if (bgImage[i] === '(') depth++;
      if (bgImage[i] === ')') {
        if (depth === 0) { end = i; break; }
        depth--;
      }
    }
    if (end === -1) return null;
    const inner = bgImage.slice(start + 'linear-gradient('.length, end);
    const parts = splitTop(inner);
    if (parts.length < 2) return null;

    let angle = 180; // CSS 默认 to bottom
    let stopStart = 0;
    const first = parts[0].trim();
    const degM = first.match(/^(-?[\d.]+)deg$/);
    const dirAngles = {
      'to top': 0, 'to right': 90, 'to bottom': 180, 'to left': 270,
      'to top right': 45, 'to right top': 45,
      'to bottom right': 135, 'to right bottom': 135,
      'to bottom left': 225, 'to left bottom': 225,
      'to top left': 315, 'to left top': 315,
    };
    if (degM) { angle = parseFloat(degM[1]); stopStart = 1; }
    else if (dirAngles[first] !== undefined) { angle = dirAngles[first]; stopStart = 1; }

    const stops = [];
    for (let i = stopStart; i < parts.length; i++) {
      const p = parts[i];
      const cm = p.match(/(rgba?\([^)]*\)|#[0-9a-fA-F]{3,8})\s*(-?[\d.]+%)?/);
      if (!cm) continue;
      stops.push({
        color: parseColorAny(cm[1]),
        pos: cm[2] ? Math.min(1, Math.max(0, parseFloat(cm[2]) / 100)) : null,
      });
    }
    if (stops.length < 2) return null;
    // 补齐未指定的位置（均匀分布）
    for (let i = 0; i < stops.length; i++) {
      if (stops[i].pos === null) stops[i].pos = i / (stops.length - 1);
    }
    return { angle: round(((angle % 360) + 360) % 360), stops };
  }

  // 提取 background-image 中的 url()，并归一化为可用引用：
  // 同源 → 相对路径（临时截图服务器已关闭，插件走 Canvas 静态服务）；跨域 → 完整 URL（插件走代理）
  function extractBgUrl(bgImage) {
    if (!bgImage || bgImage === 'none') return null;
    const m = bgImage.match(/url\(\s*["']?([^"')]+)["']?\s*\)/);
    if (!m) return null;
    if (m[1].startsWith('data:')) return options.externalAssets ? m[1] : null;
    try {
      const u = new URL(m[1], location.href);
      if (!options.externalAssets && u.origin === location.origin) return u.pathname;
      return u.href;
    } catch (e) { return null; }
  }

  // 解析 blur(Npx)（backdrop-filter / filter）
  function parseBlur(v) {
    if (!v || v === 'none') return 0;
    const m = String(v).match(/blur\(\s*([\d.]+)px\s*\)/);
    return m ? round(parseFloat(m[1])) : 0;
  }

  // ─── 样式提取 ───

  function borderSide(w, style, color) {
    const width = px(w);
    if (!width || style === 'none' || style === 'hidden') return null;
    return { w: round(width), style, color: parseColor(color) };
  }

  function backgroundPaint(cs) {
    if (!cs.backgroundImage || cs.backgroundImage === 'none') return null;
    const properties = ['background-image', 'background-color', 'background-size', 'background-position',
      'background-repeat', 'background-origin', 'background-clip', 'background-blend-mode',
      'border-top-width', 'border-right-width', 'border-bottom-width', 'border-left-width',
      'padding-top', 'padding-right', 'padding-bottom', 'padding-left',
      'border-top-left-radius', 'border-top-right-radius', 'border-bottom-right-radius', 'border-bottom-left-radius',
      'mask-image', 'mask-size', 'mask-position', 'mask-repeat', 'mask-origin', 'mask-clip', 'mask-mode', 'mask-composite',
      'font-size', 'color'];
    return Object.fromEntries(properties.map(property => [property, cs.getPropertyValue(property)]));
  }

  function boxStyles(cs) {
    return {
      background: parseColor(cs.backgroundColor),
      gradient: parseGradient(cs.backgroundImage),
      bgImage: extractBgUrl(cs.backgroundImage),
      backgroundPaint: backgroundPaint(cs),
      borders: {
        top: borderSide(cs.borderTopWidth, cs.borderTopStyle, cs.borderTopColor),
        right: borderSide(cs.borderRightWidth, cs.borderRightStyle, cs.borderRightColor),
        bottom: borderSide(cs.borderBottomWidth, cs.borderBottomStyle, cs.borderBottomColor),
        left: borderSide(cs.borderLeftWidth, cs.borderLeftStyle, cs.borderLeftColor),
      },
      radius: [
        px(cs.borderTopLeftRadius),
        px(cs.borderTopRightRadius),
        px(cs.borderBottomRightRadius),
        px(cs.borderBottomLeftRadius),
      ].map(round),
      shadows: parseShadows(cs.boxShadow),
      opacity: round(parseFloat(cs.opacity)),
      backdropBlur: parseBlur(cs.backdropFilter),
      filterBlur: parseBlur(cs.filter),
      overflowHidden: /hidden|clip/.test(cs.overflow + ' ' + cs.overflowX + ' ' + cs.overflowY),
    };
  }

  // ─── 布局意图（CSS flex → Figma Auto Layout） ───

  // CSS 与 Figma 的对齐枚举对应关系
  const PRIMARY_ALIGN = {
    'flex-start': 'MIN', start: 'MIN', normal: 'MIN', left: 'MIN',
    center: 'CENTER',
    'flex-end': 'MAX', end: 'MAX', right: 'MAX',
    'space-between': 'SPACE_BETWEEN',
  };
  const COUNTER_ALIGN = {
    'flex-start': 'MIN', start: 'MIN', normal: 'MIN',
    center: 'CENTER',
    'flex-end': 'MAX', end: 'MAX',
    baseline: 'BASELINE',
    stretch: 'MIN', // Figma 没有 stretch，交给子节点的尺寸设定
  };

  /**
   * flex 容器 → Auto Layout 描述，非 flex 返回 null。
   * grid / table 暂不处理：它们的二维结构没法映射到单轴的 Auto Layout。
   */
  function flexLayout(cs) {
    const d = cs.display;
    if (d !== 'flex' && d !== 'inline-flex') return null;
    const dir = cs.flexDirection || 'row';
    const vertical = dir.startsWith('column');
    // Figma 没有 reverse，记下来让重建端反转子节点顺序
    const reverse = dir.endsWith('-reverse');
    const rowGap = px(cs.rowGap) || 0;
    const colGap = px(cs.columnGap) || 0;
    return {
      mode: vertical ? 'VERTICAL' : 'HORIZONTAL',
      reverse,
      wrap: cs.flexWrap === 'wrap' || cs.flexWrap === 'wrap-reverse',
      gap: round(vertical ? rowGap : colGap),
      crossGap: round(vertical ? colGap : rowGap),
      padding: {
        t: round(px(cs.paddingTop)), r: round(px(cs.paddingRight)),
        b: round(px(cs.paddingBottom)), l: round(px(cs.paddingLeft)),
      },
      primary: PRIMARY_ALIGN[cs.justifyContent] || 'MIN',
      counter: COUNTER_ALIGN[cs.alignItems] || 'MIN',
    };
  }

  // ─── 字体栈解析 ───

  // 通用族交给 Figma 侧的 SYSTEM_FONTS 映射，不参与可用性探测
  const GENERIC_FAMILIES = new Set([
    'serif', 'sans-serif', 'monospace', 'cursive', 'fantasy',
    'system-ui', 'ui-serif', 'ui-sans-serif', 'ui-monospace', 'ui-rounded',
    '-apple-system', 'blinkmacsystemfont',
  ]);

  const _fontAvail = new Map();
  const _probeCtx = document.createElement('canvas').getContext('2d');
  const _probeText = 'mmmmmmmmmmlli中文';
  const _probeBase = {};
  for (const g of ['monospace', 'serif', 'sans-serif']) {
    _probeCtx.font = `72px ${g}`;
    _probeBase[g] = _probeCtx.measureText(_probeText).width;
  }

  // 字体是否真的存在。document.fonts.check() 不能用：只要栈里有回退它就返回
  // true，问不出「这个字体本身在不在」。改用经典的三基准宽度比对法。
  function fontAvailable(family) {
    if (_fontAvail.has(family)) return _fontAvail.get(family);
    let ok = false;
    for (const g of ['monospace', 'serif', 'sans-serif']) {
      _probeCtx.font = `72px "${family}", ${g}`;
      if (_probeCtx.measureText(_probeText).width !== _probeBase[g]) { ok = true; break; }
    }
    _fontAvail.set(family, ok);
    return ok;
  }

  /**
   * 从 font-family 栈里挑出浏览器**实际使用**的那个。
   *
   * 以前直接取栈首，但栈首经常压根没装：例如
   *   font-family: "Noto Serif SC", "Songti SC", STSong, serif
   * 本机没有 Noto Serif SC，浏览器实际用 Songti SC 排版（宽 911.9px），
   * 而 Figma 里 Noto Serif SC 是有的、会照它排（宽 937px）。
   * 结果是捕获的 rect 按 Songti 量、Figma 按 Noto 排 —— 文字整体偏大、
   * 提前折行、细节全错位。
   */
  function resolveUsedFamily(stack) {
    const raw = String(stack || '');
    for (const part of raw.split(',')) {
      const f = part.trim().replace(/^["']|["']$/g, '');
      if (!f) continue;
      if (GENERIC_FAMILIES.has(f.toLowerCase())) return f;
      if (fontAvailable(f)) return f;
    }
    return (raw.split(',')[0] || '').trim().replace(/^["']|["']$/g, '');
  }

  function textStyles(cs) {
    const family = resolveUsedFamily(cs.fontFamily);
    if (family) fonts.add(family);
    return {
      fontFamily: family || 'Inter',
      fontFallbacks: String(cs.fontFamily || '').split(',').map(f => f.trim().replace(/^["']|["']$/g, '')).filter(Boolean),
      fontSize: px(cs.fontSize) || 16,
      fontWeight: cs.fontWeight,
      fontStyle: cs.fontStyle,
      lineHeight: cs.lineHeight === 'normal' ? null : round(px(cs.lineHeight)),
      letterSpacing: cs.letterSpacing === 'normal' ? null : round(px(cs.letterSpacing)),
      textAlign: cs.textAlign,
      textDecoration: cs.textDecorationLine,
      textTransform: cs.textTransform,
      color: parseColor(cs.color),
      opacity: round(parseFloat(cs.opacity)),
      // 截断信息：Figma 侧据此设 textTruncation / maxLines，
      // 否则被 line-clamp 收起来的长文案会在画板上整段摊开
      lineClamp: cs.webkitLineClamp && cs.webkitLineClamp !== 'none'
        ? (parseInt(cs.webkitLineClamp, 10) || null) : null,
      ellipsis: cs.textOverflow === 'ellipsis' || undefined,
    };
  }

  function layerName(el) {
    const tag = el.tagName.toLowerCase();
    if (el.id) return `${tag}#${el.id}`;
    const cls = (typeof el.className === 'string' ? el.className : '').trim().split(/\s+/)[0];
    return cls ? `${tag}.${cls}` : tag;
  }

  function isVisible(cs, rect) {
    if (cs.display === 'none') return false;
    if (cs.visibility === 'hidden' || cs.visibility === 'collapse') return false;
    if (parseFloat(cs.opacity) === 0) return false;
    // 屏幕阅读器文案通常只占 1px，并通过 clip 或 inset 完全裁掉。
    // Range 仍会返回整段文字的尺寸，不能据此把隐藏的轮播备选词导入画布。
    const clip = cs.clip && cs.clip.match(/^rect\(([^)]+)\)$/);
    if (clip) {
      const values = clip[1].split(/[,\s]+/).map(parseFloat);
      if (values.length === 4 && values.every(Number.isFinite)
          && (values[1] <= values[3] || values[2] <= values[0])) return false;
    }
    const inset = cs.clipPath && cs.clipPath.match(/^inset\(([^)]+)\)$/);
    if (inset) {
      const parts = inset[1].split(/\s+round\s+/)[0].trim().split(/\s+/);
      if (parts.every(p => /^-?[\d.]+(?:px|%)?$/.test(p))) {
        const [t, r = t, b = t, l = r] = parts;
        const value = (v, length) => parseFloat(v) * (v.endsWith('%') ? length / 100 : 1);
        if (value(t, rect.height) + value(b, rect.height) >= rect.height
            || value(l, rect.width) + value(r, rect.width) >= rect.width) return false;
      }
    }
    return true;
  }

  function imageContentRect(el, cs, rect) {
    const width = el.naturalWidth, height = el.naturalHeight;
    const fit = cs.objectFit;
    if (!(width > 0 && height > 0) || fit === 'fill') return rect;
    let scale = fit === 'cover' ? Math.max(rect.w / width, rect.h / height)
      : fit === 'none' ? 1 : Math.min(rect.w / width, rect.h / height);
    if (fit === 'scale-down') scale = Math.min(1, scale);
    const w = width * scale, h = height * scale;
    const parts = cs.objectPosition.split(/\s+/);
    const offset = (part, remaining) => part.endsWith('%') ? remaining * px(part) / 100
      : part === 'left' || part === 'top' ? 0 : part === 'right' || part === 'bottom' ? remaining
      : part === 'center' ? remaining / 2 : px(part);
    return { x: round(rect.x + offset(parts[0] || '50%', rect.w - w)),
      y: round(rect.y + offset(parts[1] || '50%', rect.h - h)), w: round(w), h: round(h) };
  }

  // data: URL → 内联资产
  function addInlineAsset(dataUrl, mime) {
    const id = 'a' + assets.length;
    assets.push({ id, data: dataUrl, mime: mime || 'image/png' });
    return id;
  }

  // ─── 只提取直接文本，行内元素递归保留各自的样式和图片 ───

  function extractTextItems(el, cs) {
    const items = [];
    for (const n of el.childNodes) {
      if (n.nodeType === 3) {
        const raw = n.textContent;
        if (!raw.trim()) continue;
        const range = document.createRange();
        range.selectNodeContents(n);
        function add(start, end) {
          while (start < end && /\s/.test(raw[start])) start++;
          while (end > start && /\s/.test(raw[end - 1])) end--;
          if (start === end) return;
          range.setStart(n, start); range.setEnd(n, end);
          const rr = range.getBoundingClientRect();
          if (rr.width < 0.5 || rr.height < 0.5) return;
          items.push({ text: raw.slice(start, end).replace(/\s+/g, ' '), rect: roundRect(rr), styles: textStyles(cs) });
        }
        const lines = [...range.getClientRects()].filter(r => r.width >= 0.5 && r.height >= 0.5);
        if (lines.length < 2) { add(0, raw.length); continue; }
        // 行内强调会把一个文本节点切在两行的不同横坐标上。
        // 不能用跨行包围框重新排整段，否则后一行又会覆盖首行。
        let start = 0, offset = 0, top = null;
        for (const character of raw) {
          const end = offset + character.length;
          range.setStart(n, offset); range.setEnd(n, end);
          const rr = range.getBoundingClientRect();
          if (rr.width > 0 && rr.height > 0) {
            if (top !== null && Math.abs(rr.y - top) > 1) { add(start, offset); start = offset; }
            top = rr.y;
          }
          offset = end;
        }
        add(start, raw.length);
      }
    }
    return items;
  }

  // 是否有可视盒子样式（决定能否退化为纯 TEXT 节点）
  function hasBoxVisuals(s) {
    if (s.background && s.background.a > 0) return true;
    if (s.gradient) return true;
    if (s.bgImage || s.backgroundPaint) return true;
    if (s.borders.top || s.borders.right || s.borders.bottom || s.borders.left) return true;
    if (s.shadows.length > 0) return true;
    if (s.radius.some(r => r > 0)) return true;
    return false;
  }

  function stackingInfo(el, cs) {
    let parent = el.parentElement;
    while (parent && getComputedStyle(parent).display === 'contents') parent = parent.parentElement;
    const flexOrGrid = parent && /flex|grid/.test(getComputedStyle(parent).display);
    const positioned = cs.position !== 'static';
    const parsed = (positioned || flexOrGrid) && cs.zIndex !== 'auto' ? parseInt(cs.zIndex, 10) : NaN;
    return {
      position: cs.position,
      zIndex: Number.isFinite(parsed) ? parsed : null,
      order: flexOrGrid ? (parseInt(cs.order, 10) || 0) : 0,
      context: cs.transform !== 'none' || parseFloat(cs.opacity) < 1
        || cs.isolation === 'isolate' || cs.filter !== 'none' || cs.mixBlendMode !== 'normal'
        || cs.clipPath !== 'none' || (cs.backdropFilter && cs.backdropFilter !== 'none')
        || (cs.perspective && cs.perspective !== 'none') || /paint|strict|content/.test(cs.contain)
        || /transform|opacity|filter/.test(cs.willChange),
      sequence: nodeCount,
    };
  }

  function serializeSvg(el, rect) {
    const copy = el.cloneNode(true);
    const properties = ['color', 'fill', 'fill-opacity', 'fill-rule', 'stroke', 'stroke-width',
      'stroke-opacity', 'stroke-linecap', 'stroke-linejoin', 'stroke-dasharray',
      'stroke-dashoffset', 'stroke-miterlimit', 'clip-rule', 'clip-path', 'opacity',
      'visibility', 'font-family', 'font-size', 'font-weight'];
    function inlineStyles(source, target, definition = false) {
      const originals = [source, ...source.querySelectorAll('*')];
      const copies = [target, ...target.querySelectorAll('*')];
      originals.forEach((original, index) => {
        const cs = getComputedStyle(original), cloned = copies[index];
        for (const property of properties) {
          if (definition && /currentcolor/i.test(original.getAttribute(property) || '')) continue;
          let value = cs.getPropertyValue(property);
          // 脱离网页后 URL 只保留 SVG 内部引用。
          value = value.replace(/url\(["']?[^)"']*#([^)"']+)["']?\)/g, 'url(#$1)');
          if (value) cloned.style.setProperty(property, value);
        }
        if (cs.display === 'none') cloned.style.setProperty('display', 'none');
      });
    }
    inlineStyles(el, copy);
    copy.setAttribute('xmlns', 'http://www.w3.org/2000/svg');
    copy.setAttribute('width', String(Math.max(rect.w, 0.01)));
    copy.setAttribute('height', String(Math.max(rect.h, 0.01)));
    copy.style.setProperty('width', `${Math.max(rect.w, 0.01)}px`);
    copy.style.setProperty('height', `${Math.max(rect.h, 0.01)}px`);
    copy.style.removeProperty('transform');
    // 根透明度由 Figma 节点承担，避免在 SVG 内外叠乘。
    copy.style.setProperty('opacity', '1');
    const included = new Set([copy, ...copy.querySelectorAll('[id]')].map(n => n.id).filter(Boolean));
    const definitions = document.createElementNS('http://www.w3.org/2000/svg', 'defs');
    const references = new Set();
    function collectReferences(root) {
      for (const n of [root, ...root.querySelectorAll('*')]) {
        for (const attribute of n.attributes) {
          const value = attribute.value;
          if (/href$/.test(attribute.name) && value.startsWith('#')) references.add(value.slice(1));
          for (const match of value.matchAll(/url\(["']?#([^)"']+)["']?\)/g)) references.add(match[1]);
        }
      }
    }
    collectReferences(copy);
    for (const id of references) {
      if (included.has(id) || included.size > 512) continue;
      const original = document.getElementById(id);
      if (!original || original.namespaceURI !== 'http://www.w3.org/2000/svg') continue;
      const definition = original.cloneNode(true);
      inlineStyles(original, definition, true);
      for (const n of [definition, ...definition.querySelectorAll('[id]')]) if (n.id) included.add(n.id);
      definitions.appendChild(definition);
      collectReferences(definition);
    }
    if (definitions.children.length) copy.insertBefore(definitions, copy.firstChild);
    for (const unsafe of copy.querySelectorAll('script,foreignObject,animate,animateMotion,animateTransform,set,style,audio,video,iframe')) unsafe.remove();
    for (const node of [copy, ...copy.querySelectorAll('*')]) {
      for (const {name, value} of [...node.attributes]) {
        if (/^on/i.test(name) || (/href$/i.test(name) && !/^#[A-Za-z0-9_.:-]+$/.test(value))
          || /url\(\s*['"]?(?!#)[^'")\s]/i.test(value)) node.removeAttribute(name);
      }
    }
    return new XMLSerializer().serializeToString(copy);
  }

  // ─── 主遍历 ───

  function rotationMatrix(cs) {
    try {
      let matrix = new DOMMatrixReadOnly(cs.transform === 'none' ? undefined : cs.transform);
      const rotate = String(cs.rotate || 'none').match(/^(?:z\s+)?(-?[\d.]+)(deg|rad|turn|grad)$/);
      if (rotate) {
        const angle = +rotate[1] * ({ deg: 1, rad: 180 / Math.PI, turn: 360, grad: .9 }[rotate[2]]);
        matrix = new DOMMatrixReadOnly().rotate(angle).multiply(matrix);
      }
      // 位移已包含在视觉坐标中；这里只展开二维旋转，不改变缩放、倾斜或透视。
      const { a, b, c, d } = matrix;
      if (!matrix.is2D || Math.abs(a * a + b * b - 1) > .0001
          || Math.abs(c * c + d * d - 1) > .0001 || Math.abs(a * d - b * c - 1) > .0001
          || (Math.abs(b) < .0001 && Math.abs(c) < .0001 && a > 0 && d > 0)
          || (cs.scale && cs.scale !== 'none' && !/^1(?:\s+1)?$/.test(cs.scale))) return null;
      return { a, b, c, d };
    } catch { return null; }
  }

  async function walk(el, forceFrame = false) {
    if (nodeCount >= MAX_NODES) {
      stats.skipped++;
      if (!warnings.length) warnings.push(`页面内容超过 ${MAX_NODES} 个元素，部分图层未采集`);
      return null;
    }
    // CMS 页面可能嵌套数十甚至上千层；按元素总量限流，不按嵌套层数截断。
    // 每层先让出调用栈，避免深层同步递归溢出。
    await Promise.resolve();

    const tag = el.tagName;
    if (SKIP_TAGS.has(tag)) { stats.skipped++; return null; }

    const cs = getComputedStyle(el);

    const rotation = rotationMatrix(cs);
    if (rotation && cs.display !== 'contents' && isVisible(cs, el.getBoundingClientRect())) {
      const rect = roundRect(el.getBoundingClientRect()), stacking = stackingInfo(el, cs);
      const originalStyle = el.getAttribute('style');
      const index = rotationIndex++;
      el.setAttribute('data-dw-rotation', String(index));
      activeRotations.push(index);
      // 在未旋转的坐标系中提取整棵子树，避免把纵向包围框当作文本换行宽度。
      // 保留恒等 transform，以维持后代绝对定位和固定定位的包含块。
      el.style.setProperty('transition', 'none', 'important');
      el.style.setProperty('transform', 'matrix(1,0,0,1,0,0)', 'important');
      el.style.setProperty('rotate', 'none', 'important');
      try {
        const content = await walk(el, true);
        return content ? { type: 'transform', name: layerName(el), rect, stacking, rotation, children: [content] } : null;
      } finally {
        activeRotations.pop();
        if (originalStyle === null) {
          // 同步 CSSOM 的延迟序列化，再移除原本不存在的属性。
          el.getAttribute('style');
          el.removeAttribute('style');
        }
        else el.setAttribute('style', originalStyle);
      }
    }

    // display:contents 的元素自己不生成盒子，getBoundingClientRect() 恒为 0×0，
    // 但它的子节点照常渲染。按「没有尺寸就是不可见」剪掉的话，整棵子树跟着消失。
    // Astro 的 <astro-island>／<astro-slot> 全是 display:contents，
    // 于是每一个客户端组件（含 R3F 的 <canvas>）都被整段吞掉 ——
    // 画面明明拍到了，DOM 快照里却一个岛也没有，regions 恒为 0。
    // 正确做法是把它当透明层：自己不产出节点，孩子直接提给父节点。
    if (cs.display === 'contents') {
      nodeCount++;
      const lifted = extractTextItems(el, cs).map(item => {
        stats.texts++;
        return { type: 'text', name: item.text.slice(0, 20), text: item.text, rect: item.rect,
          styles: { ...item.styles, opacity: 1 } };
      });
      for (const n of el.children) {
        if (SKIP_TAGS.has(n.tagName)) { stats.skipped++; continue; }
        const cn = await walk(n);
        if (!cn) continue;
        if (cn.type === 'fragment') lifted.push(...cn.children);
        else lifted.push(cn);
      }
      return lifted.length ? { type: 'fragment', children: lifted } : null;
    }

    const rect = el.getBoundingClientRect();
    if (!isVisible(cs, rect)) { stats.skipped++; return null; }
    const hasSize = rect.width >= 0.5 && rect.height >= 0.5;
    if (!hasSize && (REGION_TAGS.has(tag) || tag === 'IMG' || el.namespaceURI === 'http://www.w3.org/2000/svg')) {
      stats.skipped++;
      return null;
    }
    nodeCount++;

    const r = roundRect(rect);
    const opacity = round(parseFloat(cs.opacity));
    const stacking = stackingInfo(el, cs);

    // canvas / iframe / video → 区域截图降级（由 Node 端补充 asset）
    if (REGION_TAGS.has(tag)) {
      const idx = regions.length;
      el.setAttribute('data-dw-region', String(idx));
      const region = { index: idx, rect: r, reason: tag.toLowerCase(), file: null };
      if (activeRotations.length) region.rotationAncestors = [...activeRotations];
      regions.push(region);
      stats.regions++;
      return { type: 'region', name: layerName(el), regionIndex: idx, rect: r, reason: tag.toLowerCase(), stacking };
    }

    // 图片
    if (tag === 'IMG') {
      const src = el.currentSrc || el.src || '';
      let url = null, asset = null, remote = null;
      if (src.startsWith('data:')) {
        const mime = (src.match(/^data:([^;,]+)/) || [])[1];
        asset = addInlineAsset(src, mime);
      } else if (src) {
        try {
          const u = new URL(src, location.href);
          if (!options.externalAssets && u.origin === location.origin) url = u.pathname;
          else remote = u.href;
        } catch (e) { /* 忽略无效 URL */ }
      }
      stats.images++;
      return {
        type: 'image', name: 'img' + (el.alt ? ' ' + el.alt.slice(0, 20) : ''),
        src: url, remote, asset, rect: r, contentRect: imageContentRect(el, cs, r), stacking,
        styles: { opacity, radius: boxStyles(cs).radius, shadows: parseShadows(cs.boxShadow) },
      };
    }

    // SVG 矢量（SVG 元素的 tagName 保留小写，用 namespaceURI 双保险）
    if (tag === 'SVG' || tag === 'svg' || el.namespaceURI === 'http://www.w3.org/2000/svg') {
      stats.svgs++;
      const svgStr = serializeSvg(el, r);
      return {
        type: 'svg', name: layerName(el),
        svg: svgStr,
        rect: r, styles: { opacity }, stacking,
      };
    }

    // 表单输入 → 容器 + 文本近似
    if (tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT') {
      const s = boxStyles(cs);
      const text = tag === 'SELECT'
        ? (el.options && el.options[el.selectedIndex] ? el.options[el.selectedIndex].text : '')
        : (el.value || el.placeholder || '');
      const node = {
        type: 'element', tag: tag.toLowerCase(), name: layerName(el), rect: r, stacking,
        styles: s, children: [],
      };
      if (text.trim()) {
        const ts = textStyles(cs);
        node.children.push({
          type: 'text', name: text.trim().slice(0, 20), text: text.trim(),
          rect: { x: r.x + px(cs.paddingLeft), y: r.y + px(cs.paddingTop), w: r.w, h: r.h },
          styles: { ...ts, opacity: 1 },
        });
      }
      stats.elements++;
      return node;
    }

    // 常规元素：分析子节点构成
    const s = boxStyles(cs);
    const textItems = extractTextItems(el, cs);

    // 所有子元素都递归，不能把链接里的 SVG、图片和嵌套文字压成一段文本。
    const childEls = [];
    for (const n of el.children) {
      if (SKIP_TAGS.has(n.tagName)) continue;
      childEls.push(n);
    }

    // 退化优化：无子元素、无盒子样式、单段文本 → 纯 TEXT 节点
    if (!forceFrame && childEls.length === 0 && textItems.length === 1 && !hasBoxVisuals(s)) {
      stats.texts++;
      const item = textItems[0];
      return { type: 'text', name: item.text.slice(0, 20), text: item.text, rect: item.rect, styles: item.styles, stacking };
    }

    // 容器 Frame
    stats.elements++;
    const node = {
      type: 'element', tag: tag.toLowerCase(), name: layerName(el), rect: r, stacking,
      styles: s, children: [],
    };
    // 布局意图（可重建为 Figma Auto Layout）。直接读 CSS 而不是从坐标反推：
    // flex 的方向、间距、对齐本来就写在样式里，猜不如问
    const layout = flexLayout(cs);
    if (layout) node.layout = layout;
    for (const item of textItems) {
      stats.texts++;
      node.children.push({ type: 'text', name: item.text.slice(0, 20), text: item.text, rect: item.rect,
        styles: { ...item.styles, opacity: 1 } });
    }
    for (const child of childEls) {
      const cn = await walk(child);
      if (!cn) continue;
      // display:contents 的孩子被提上来了，展平进当前容器
      if (cn.type === 'fragment') node.children.push(...cn.children);
      else node.children.push(cn);
    }
    // 零尺寸容器的绝对定位后代仍然可能可见；仅丢弃真正没有内容的空盒子。
    return hasSize || node.children.length ? node : null;
  }

  let root = await walk(document.body);
  // body 自己是 display:contents 时拿到的是一束游离节点，包一层再交出去
  if (root && root.type === 'fragment') {
    root = {
      type: 'element', tag: 'body', name: 'body',
      rect: roundRect(document.body.getBoundingClientRect()),
      styles: boxStyles(getComputedStyle(document.body)),
      children: root.children,
    };
  }

  return {
    version: 1,
    page: {
      title: document.title,
      url: options.externalAssets ? location.href : location.pathname,
      // 用内容实际宽度而不是视口宽度：页面横向溢出时（移动端很常见），
      // 整页截图拍的是 scrollWidth，而画布若按 innerWidth 建就会窄一截，
      // 两者并排对不上，右侧溢出的元素还会被画框裁掉
      width: Math.max(
        document.documentElement.scrollWidth,
        document.body ? document.body.scrollWidth : 0,
        window.innerWidth
      ),
      height: Math.max(
        document.body ? document.body.scrollHeight : 0,
        document.documentElement.scrollHeight,
        window.innerHeight
      ),
    },
    fonts: [...fonts],
    // 只列真正被用到、且不是页面自带的那些
    systemFonts: [...fonts].filter(f => !embeddedFamilies.has(f)
      && !GENERIC_FAMILIES.has(String(f).toLowerCase())),
    assets,
    regions,
    stats,
    warnings,
    root,
  };
}

module.exports = { serializeDOM };
