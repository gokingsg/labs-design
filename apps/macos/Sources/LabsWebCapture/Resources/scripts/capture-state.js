/** 页面脚本启动前记录调度任务，初始化完成后再停掉轮播，保留浏览器正常绘制。 */
function installCaptureClock() {
  if (window.__dwCaptureClock) return;
  let frozen = false;
  const stop = [];
  for (const [schedule, cancel] of [['setTimeout', 'clearTimeout'], ['setInterval', 'clearInterval'],
    ['requestAnimationFrame', 'cancelAnimationFrame'], ['requestIdleCallback', 'cancelIdleCallback']]) {
    if (typeof window[schedule] !== 'function') continue;
    const request = window[schedule].bind(window), clear = window[cancel].bind(window), pending = new Set();
    window[schedule] = (callback, ...args) => {
      if (frozen) return 0;
      // 一次性任务执行后不再留在集合里。字符串计时器保留浏览器原本的行为。
      const id = request(typeof callback === 'function' && schedule !== 'setInterval' ? function (...values) {
        pending.delete(id);
        return callback.apply(this, values);
      } : callback, ...args);
      pending.add(id);
      return id;
    };
    window[cancel] = id => { pending.delete(id); return clear(id); };
    stop.push(() => { for (const id of pending) clear(id); pending.clear(); });
  }
  window.__dwCaptureClock = { freeze() { frozen = true; stop.forEach(fn => fn()); } };
}

function installCaptureState() {
  const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
  const frames = () => Promise.race([
    new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))), sleep(150),
  ]);
  const height = () => document.documentElement.scrollHeight;
  const scroll = top => window.scrollTo({ top, left: 0, behavior: 'instant' });
  const set = (style, key, value) => style.setProperty(key, value, 'important');
  let patch = [];

  /** 只展开承载整页的大型外层滚动区，代码示例、表格和轮播不动。 */
  function expandPageScrollers() {
    const candidates = [...document.querySelectorAll('body *')].filter(element => {
      const cs = getComputedStyle(element), rect = element.getBoundingClientRect();
      return /auto|scroll/.test(cs.overflowY) && cs.position !== 'fixed'
        && element.scrollHeight > element.clientHeight + 80
        && rect.width >= innerWidth * .6 && rect.height >= innerHeight * .5
        && rect.top <= innerHeight * .25 && rect.bottom > innerHeight * .5;
    });
    const roots = candidates.filter(element => !candidates.some(parent => parent !== element && parent.contains(element)));
    const changed = new Set();
    for (const root of roots) {
      root.scrollTop = 0;
      for (let element = root; element; element = element.parentElement) {
        if (changed.has(element)) continue;
        changed.add(element);
        const cs = getComputedStyle(element), height = element.clientHeight;
        const properties = { height: 'auto', 'max-height': 'none', 'min-height': `${height}px`,
          'overflow-y': 'visible', 'scroll-behavior': 'auto' };
        if (cs.overflowX !== 'visible') properties['overflow-x'] = 'clip';
        for (const [key, value] of Object.entries(properties)) set(element.style, key, value);
      }
    }
    return roots.length;
  }

  // 一些页面用 data-empty 的 1px GIF 抢先占住 <picture>。离屏 WebKit 中站点
  // 的懒加载回调有时未替换它；仅此时启用已有的 img 回退，不猜测 URL 或改写 srcset。
  async function restoreLazyPictures() {
    const promoted = [];
    for (const img of document.images) {
      if (promoted.length >= 32) break;
      const picture = img.parentElement;
      if (picture?.tagName !== 'PICTURE' || img.naturalWidth !== 1 || img.naturalHeight !== 1
        || !img.currentSrc.startsWith('data:image/gif;')) continue;
      const sources = picture.querySelectorAll(':scope > source');
      const source = sources[0];
      if (sources.length !== 1 || !source.hasAttribute('data-empty')
        || source.getAttribute('srcset')?.trim() !== img.currentSrc || !img.getAttribute('src')) continue;
      let href;
      try { href = new URL(img.src); } catch { continue; }
      const sameOrigin = /^https?:$/.test(href.protocol) && href.origin === location.origin;
      if (href.href === img.currentSrc || (!sameOrigin && !href.href.startsWith('data:image/'))) continue;
      const rect = img.getBoundingClientRect();
      if (rect.width <= 0 || rect.height <= 0 || getComputedStyle(img).visibility !== 'visible') continue;
      promoted.push({ img, source, media: source.getAttribute('media'), placeholder: img.currentSrc });
      source.media = 'not all';
    }
    if (!promoted.length) return;
    await frames();
    await Promise.race([Promise.allSettled(promoted.map(({ img }) => img.decode())), sleep(2500)]);
    for (const { img, source, media, placeholder } of promoted) {
      if (img.currentSrc !== placeholder && img.naturalWidth > 1 && img.naturalHeight > 1) continue;
      if (media === null) source.removeAttribute('media');
      else source.media = media;
    }
    await frames();
  }

  async function stabilize() {
    const end = performance.now() + 4500;
    while (document.readyState !== 'complete' && performance.now() < end) await sleep(100);
    await sleep(500);
    await Promise.race([document.fonts.ready, sleep(5000)]);
    expandPageScrollers();
    for (const node of [document.documentElement, document.body]) {
      if (node) set(node.style, 'scroll-snap-type', 'none');
    }
    // 保留页面自身的滚动揭示动画。先遍历长页，最后一步保证到达当前页面底部。
    let top = 0;
    for (let left = 40; left > 0; left--) {
      const bottom = Math.max(0, height() - innerHeight);
      if (top >= bottom) break;
      top = Math.min(bottom, top + Math.max(Math.floor(innerHeight * .8), Math.ceil((bottom - top) / left)));
      scroll(top);
      await sleep(180);
    }
    scroll(height());
    await sleep(600);
    scroll(0);
    await sleep(1200);
    await restoreLazyPictures();
    for (const element of document.querySelectorAll('*')) {
      const background = getComputedStyle(element).backgroundAttachment;
      if (/\bfixed\b/.test(background)) set(element.style, 'background-attachment', background.replace(/\bfixed\b/g, 'scroll'));
    }
    await freezePage();
  }

  async function freezePage() {
    scroll(0);
    await frames();
    for (const animation of document.getAnimations()) {
      try {
        const timing = animation.effect && animation.effect.getTiming();
        if (timing && timing.iterations === Infinity) animation.currentTime = 0;
        else animation.finish();
        animation.pause();
      } catch { /* 尚未加载或没有结束点的动画保持当前帧 */ }
    }
    for (const video of document.querySelectorAll('video')) video.pause();
    await frames();
    // 不能用 animation:none：会丢掉揭示动画的 fill。只在揭示完成后禁止过渡并暂停动画。
    const style = document.createElement('style');
    style.textContent = '*, *::before, *::after { transition: none !important; animation-play-state: paused !important; }';
    (document.head || document.documentElement).appendChild(style);
    for (const animation of document.getAnimations()) {
      try { animation.pause(); } catch { /* 元素可能已被移除 */ }
    }
  }

  // 首段保留真实页头。其余分段不重复绘制 fixed；sticky 保留原有文档流位置。
  function prepareTiles() {
    const nodes = [...document.querySelectorAll('*')].flatMap(element => {
      if (!element.style) return [];
      const position = getComputedStyle(element).position;
      return position === 'fixed' || position === 'sticky' ? [[element, position]] : [];
    });
    for (const [element, position] of nodes) {
      patch.push([element, element.getAttribute('style')]);
      if (position === 'fixed') set(element.style, 'opacity', '0');
      else set(element.style, 'inset', 'auto');
    }
  }

  async function restore() {
    for (const [element, style] of patch) {
      if (style === null) element.removeAttribute('style');
      else element.setAttribute('style', style);
    }
    patch = [];
    scroll(0);
    await frames();
  }

  globalThis.__labsCapture = {
    stabilize, height, prepareTiles, restore,
    async scrollTo(top) { scroll(top); await frames(); return window.scrollY; },
  };
}
