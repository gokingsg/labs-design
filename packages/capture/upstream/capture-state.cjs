/** 页面脚本启动前记录调度任务，初始化完成后再停掉轮播，保留浏览器正常绘制。 */
function installCaptureClock() {
  if (window.__dwCaptureClock) return;
  let frozen = false;
  const stop = [];
  for (const [schedule, cancel] of [['setTimeout', 'clearTimeout'], ['setInterval', 'clearInterval'],
    ['requestAnimationFrame', 'cancelAnimationFrame'], ['requestIdleCallback', 'cancelIdleCallback']]) {
    if (typeof window[schedule] !== 'function') continue;
    const request = window[schedule].bind(window), clear = window[cancel].bind(window), pending = new Set();
    window[schedule] = (...args) => {
      if (frozen) return 0;
      const id = request(...args);
      pending.add(id);
      return id;
    };
    window[cancel] = id => { pending.delete(id); return clear(id); };
    stop.push(() => { for (const id of pending) clear(id); pending.clear(); });
  }
  window.__dwCaptureClock = { freeze() { frozen = true; stop.forEach(fn => fn()); } };
}

/** 在资源和滚动揭示就绪后冻结同一帧，覆盖 CSS、视频和脚本轮播。 */
async function freezePage(page, { pauseTimers = false } = {}) {
  await page.evaluate(async () => {
    window.scrollTo({ top: 0, left: 0, behavior: 'instant' });
    await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
    for (const animation of document.getAnimations()) {
      try {
        const timing = animation.effect && animation.effect.getTiming();
        if (timing && timing.iterations === Infinity) animation.currentTime = 0;
        else animation.finish();
        animation.pause();
      } catch { /* 尚未加载或没有结束点的动画保持当前帧 */ }
    }
    for (const video of document.querySelectorAll('video')) video.pause();
    await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
    for (const animation of document.getAnimations()) {
      try { animation.pause(); } catch { /* 元素可能已被动画回调移除 */ }
    }
  });
  const session = await page.context().newCDPSession(page);
  await session.send('Animation.enable');
  await session.send('Animation.setPlaybackRate', { playbackRate: 0 });
  // 只停止页面任务，不能暂停 Chromium 的绘制时钟，否则区域截图也无法完成。
  if (pauseTimers) {
    await Promise.all(page.frames().map(frame => frame.evaluate(() => window.__dwCaptureClock?.freeze()).catch(() => {})));
  }
  return session;
}

/** 将承载整页内容的大型滚动容器展开，让预加载、整页截图与 DOM 使用同一页面范围。 */
async function expandPageScrollers(page) {
  return page.evaluate(() => {
    const candidates = [...document.querySelectorAll('body *')].filter(element => {
      const cs = getComputedStyle(element), rect = element.getBoundingClientRect();
      return /auto|scroll/.test(cs.overflowY) && cs.position !== 'fixed'
        && element.scrollHeight > element.clientHeight + 80
        && rect.width >= innerWidth * .6 && rect.height >= innerHeight * .5
        && rect.top <= innerHeight * .25 && rect.bottom > innerHeight * .5;
    });
    // 只展开页面的外层滚动区，代码示例、表格和轮播保留自己的滚动方式。
    const roots = candidates.filter(element => !candidates.some(parent => parent !== element && parent.contains(element)));
    const changed = new Set();
    for (const root of roots) {
      root.scrollTop = 0;
      for (let element = root; element; element = element.parentElement) {
        if (changed.has(element)) continue;
        changed.add(element);
        const cs = getComputedStyle(element), height = element.clientHeight;
        const properties = { height:'auto', 'max-height':'none', 'min-height':`${height}px`, 'overflow-y':'visible', 'scroll-behavior':'auto' };
        // hidden + visible 会被浏览器重新计算为 auto；clip 能避免横向溢出又不产生滚动框。
        if (cs.overflowX !== 'visible') properties['overflow-x'] = 'clip';
        for (const [property, value] of Object.entries(properties)) element.style.setProperty(property,value,'important');
      }
    }
    return roots.length;
  });
}

/** 只截取区域元素本身，前景兄弟元素与固定浮层不能进入背景素材。 */
async function captureIsolatedRegion(page, region) {
  const marker = `dw-region-isolation-${region.index}`;
  const rect = region.rect;
  await page.evaluate(({ index, marker, rotationAncestors }) => {
    const target = document.querySelector(`[data-dw-region="${index}"]`);
    if (!target) throw new Error('区域元素已不存在');
    const saved = [];
    for (const element of document.querySelectorAll('*')) {
      if (!element.style) continue;
      saved.push([element, element.getAttribute('style')]);
      // 网页自身可能对文字、图标和 Cookie 面板强制 visibility:visible。
      // 逐个设置内联优先级，确保它们不能覆盖背景隔离规则。
      element.style.setProperty('transition', 'none', 'important');
      element.style.setProperty('visibility', element === target || target.contains(element) ? 'visible' : 'hidden', 'important');
    }
    for (const id of rotationAncestors || []) {
      const element = document.querySelector(`[data-dw-rotation="${id}"]`);
      if (!element) continue;
      element.style.setProperty('transform', 'matrix(1,0,0,1,0,0)', 'important');
      element.style.setProperty('rotate', 'none', 'important');
    }
    document.documentElement.style.setProperty('background', 'transparent', 'important');
    document.body.style.setProperty('background', 'transparent', 'important');
    window.__dwRegionIsolation = saved;
    const style = document.createElement('style');
    style.id = marker;
    style.textContent = `html, body { background: transparent !important; }
      * { visibility: hidden !important; }
      [data-dw-region="${index}"], [data-dw-region="${index}"] * { visibility: visible !important; }`;
    document.head.appendChild(style);
  }, { index: region.index, marker, rotationAncestors: region.rotationAncestors });
  try {
    return await page.screenshot({
      type: 'png', omitBackground: true, timeout: 5000,
      clip: { x: Math.max(0, rect.x), y: Math.max(0, rect.y), width: Math.max(1, rect.w), height: Math.max(1, rect.h) },
    });
  } finally {
    await page.evaluate(marker => {
      document.getElementById(marker)?.remove();
      for (const [element, original] of window.__dwRegionIsolation || []) {
        if (original === null) {
          element.getAttribute('style');
          element.removeAttribute('style');
        }
        else element.setAttribute('style', original);
      }
      delete window.__dwRegionIsolation;
    }, marker);
  }
}

module.exports = { installCaptureClock, freezePage, captureIsolatedRegion, expandPageScrollers };
