import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { runInNewContext } from 'node:vm';

const plugin = readFileSync(new URL('../code.js', import.meta.url), 'utf8');
const start = plugin.indexOf('function rebuildLog(');
const end = plugin.indexOf('// ─── 图片获取');
assert.ok(start >= 0 && end > start);

function fonts(table, reject = () => false) {
  const log = [], attempts = [];
  const fontRows = Object.entries(table).flatMap(([family, styles]) => styles.map(style => ({ fontName: { family, style } })));
  const context = {
    fontRows, rebuildState: { loadedFonts: new Set(), reportedFonts: new Set() },
    figma: {
      ui: { postMessage(message) { log.push(message.data.text); } },
      async loadFontAsync(font) {
        const copy = { ...font };
        attempts.push(copy);
        if (reject(copy)) throw new Error('字体加载失败');
      },
    },
  };
  runInNewContext(plugin.slice(start, end) + '\nrebuildState.fontMap = buildFontMap(fontRows);', context);
  return {
    log, attempts,
    choose: async (fontFamily, fontSize, extra) => ({ ...await context.resolveFont({ fontFamily, fontSize, ...extra }) }),
  };
}

test('系统字体在 20px 切换 SF Pro 光学尺寸，并按实际样式写日志', async () => {
  const f = fonts({ 'SF Pro Display': ['Regular', 'Bold'], 'SF Pro Text': ['Regular', 'Bold'] });
  assert.deepEqual(await f.choose('system-ui', 19.99, { fontWeight: '700' }), { family: 'SF Pro Text', style: 'Bold' });
  assert.deepEqual(await f.choose('-apple-system', 20), { family: 'SF Pro Display', style: 'Regular' });
  await f.choose('system-ui', 16, { fontWeight: '700' });
  assert.deepEqual(f.log, ['字体回退：system-ui → SF Pro Text Bold', '字体回退：-apple-system → SF Pro Display Regular']);
  assert.equal(f.attempts.length, 2);
  const displayOnly = fonts({ 'SF Pro Display': ['Regular'], Inter: ['Regular'] });
  assert.equal((await displayOnly.choose('BlinkMacSystemFont', 16)).family, 'SF Pro Display');
});

test('标准宽度不受候选排序影响，只有显式宽度能选变体', async () => {
  const f = fonts({ 'SF Pro': ['Compressed Regular', 'Condensed Regular', 'Expanded Regular', 'Narrow Regular', 'Wide Regular',
    'Extended Bold', 'Regular', 'Regular Italic'] });
  assert.equal((await f.choose('system-ui', 16)).style, 'Regular');
  assert.equal((await f.choose('system-ui', 16, { fontWeight: '700', fontStretch: 'normal' })).style, 'Regular');
  assert.equal((await f.choose('SF Pro:Compressed Regular', 16)).style, 'Regular');
  assert.equal((await f.choose('system-ui', 16, { fontStretch: 'condensed' })).style, 'Condensed Regular');
  assert.equal((await f.choose('system-ui', 16, { fontStretch: '125%' })).style, 'Expanded Regular');
  assert.equal((await f.choose('system-ui', 16, { fontStretch: '101%' })).style, 'Regular');
  assert.equal((await f.choose('system-ui', 16, { fontStyle: 'italic' })).style, 'Regular Italic');
});

test('系统族与等宽族没有任何候选时只用 Inter，只有变体也视为不可用', async () => {
  const f = fonts({ Inter: ['Regular'] });
  assert.deepEqual(await f.choose('system-ui', 16, { fontFallbacks: ['sans-serif'] }), { family: 'Inter', style: 'Regular' });
  assert.deepEqual(await f.choose('ui-monospace', 16), { family: 'Inter', style: 'Regular' });
  const condensed = fonts({ 'SF Pro': ['Compressed Regular'], 'Helvetica Neue': ['Regular'], Inter: ['Regular'] });
  assert.equal((await condensed.choose('system-ui', 16)).family, 'Helvetica Neue');
});

test('网页字体或 Figma 加载失败时依次尝试候选，报告真实加载结果', async () => {
  const f = fonts({ 'SF Mono': ['Regular'], Menlo: ['Bold'], 'Roboto Mono': ['Regular'], Inter: ['Regular'] },
    ({ family }) => family === 'SF Mono');
  assert.deepEqual(await f.choose('缺失字体', 16, { fontFallbacks: ['monospace'], fontWeight: '700' }), { family: 'Menlo', style: 'Bold' });
  assert.deepEqual(f.attempts.map(font => font.family), ['SF Mono', 'Menlo']);
  assert.deepEqual(f.log, ['字体回退：缺失字体 → Menlo Bold']);
  assert.deepEqual(await f.choose('inter Variable:regular', 16), { family: 'Inter', style: 'Regular' });
  const absent = fonts({ Inter: ['Regular'] }, () => true);
  await assert.rejects(absent.choose('system-ui', 16), /无法加载文字字体/);
  assert.deepEqual(absent.log, []);
});
