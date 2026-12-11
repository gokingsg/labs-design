const {chromium} = require(process.cwd() + '/node_modules/playwright');
const assert = require('node:assert/strict');
const {pathToFileURL} = require('node:url');
(async () => {
  const dir = process.argv[2], base = pathToFileURL(dir + '/sample/').href;
  const browser = await chromium.launch({executablePath: '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    args: ['--disable-background-networking', '--no-first-run', '--disable-component-update', '--no-proxy-server', '--host-resolver-rules=MAP * ~NOTFOUND']});
  try {
    for (const width of [1440, 375]) {
      const context = await browser.newContext({viewport: {width, height: 900}, deviceScaleFactor: 1, offline: true});
      await context.route('**/*', route => route.request().url().startsWith(base) ? route.continue() : route.abort());
      const page = await context.newPage();
      const unexpectedRequests = [], brokenRequests = [], errors = [];
      page.on('request', r => { if (!r.url().startsWith(base)) unexpectedRequests.push(r.url()); });
      page.on('requestfailed', r => brokenRequests.push(r.url()));
      page.on('pageerror', e => errors.push(e.message));
      page.on('console', m => { if (m.type() === 'error') errors.push(m.text()); });
      await page.goto(base + 'index.html');
      const result = await page.evaluate(async () => {
        const imgs = Array.from(document.images);
        imgs.forEach(img => img.loading = 'eager');
        await Promise.all(imgs.map(img => img.decode()));
        const el = s => document.querySelector(s), rect = s => el(s).getBoundingClientRect();
        const grid = (s) => getComputedStyle(el(s)).gridTemplateColumns.split(' ').length;
        const nav = el('[data-preset=nav] .links');
        const linkOK = [...document.querySelectorAll('a[href^="#"]')].every(a => document.getElementById(a.hash.slice(1)));
        return {width: document.documentElement.scrollWidth, height: document.documentElement.scrollHeight,
          sections: document.querySelectorAll('section').length,
          visible: [...document.querySelectorAll('section')].every(s => s.getBoundingClientRect().height > 0),
          imgs: imgs.length, linkOK,
          split: grid('[data-preset=hero-split] .block__inner'),
          imageAbove: rect('[data-preset=hero-split] .block__media').bottom < rect('[data-preset=hero-split] .block__copy').top,
          imageRight: rect('[data-preset=hero-split] .block__media').left > rect('[data-preset=hero-split] .block__copy').right,
          cards: grid('.items--cards'), gallery: grid('.items--gallery'),
          widths: ['text','cards','hero-split','gallery'].map(p => rect(`[data-preset=${p}] .block__inner`).width),
          navScroll: nav.scrollWidth > nav.clientWidth && getComputedStyle(nav).overflowX === 'auto',
          script: !!el('script'), placeholder: !!el('[data-placeholder]')};
      });
      assert.equal(result.width, width); assert.equal(result.sections, 15); assert.equal(result.imgs, 12);
      assert.equal(result.visible && result.linkOK, true); assert.equal(result.script || result.placeholder, false);
      assert.deepEqual(result.widths, width === 1440 ? [720,1120,1280,1440] : [343,343,343,375]);
      assert.deepEqual([result.split,result.cards,result.gallery], width === 1440 ? [2,3,3] : [1,1,2]);
      assert.equal(width === 1440 ? result.imageRight : result.imageAbove && result.navScroll, true);
      const details = page.locator('details').first();
      await details.locator('summary').click(); assert.equal(await details.evaluate(d => d.open), true);
      await details.locator('summary').click(); assert.equal(await details.evaluate(d => d.open), false);
      await page.evaluate(() => window.scrollTo(0, 0));
      await page.screenshot({path: `${dir}/浏览器-${width}.png`, fullPage: true});
      assert.deepEqual(unexpectedRequests, []); assert.deepEqual(brokenRequests, []); assert.deepEqual(errors, []);
      console.log(JSON.stringify(result));
      await context.close();
    }
  } finally { await browser.close(); }
})().catch(e => { console.error(e); process.exitCode = 1; });
