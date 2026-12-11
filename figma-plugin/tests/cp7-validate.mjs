import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { pathToFileURL } from 'node:url';

// 执行插件原样的校验与消息入口；只替换需要 Figma 文档的图层重建阶段。
const source = readFileSync(new URL('../code.js', import.meta.url), 'utf8');
const start = source.indexOf('\nfunction validateTree(root)');
assert.ok(start > 0, '未找到插件校验入口');

export async function validateCapture(document) {
  const messages = [];
  const figma = { showUI() {}, ui: { postMessage: message => messages.push(message) } };
  const context = vm.createContext({ figma, __html__: '', busy: false, currentLayoutMode: '', offlineAssets: {}, stagedFrames: [],
    rebuildFromDOM(dom, _title, size) {
      const queue = [dom.root], types = {};
      while (queue.length) {
        const node = queue.pop();
        types[node.type] = (types[node.type] ?? 0) + 1;
        if (Array.isArray(node.children)) for (const child of node.children) queue.push(child);
      }
      return { size, types, nodeCount: Object.values(types).reduce((a, b) => a + b, 0) };
    },
  });
  vm.runInContext(source.slice(start), context, { filename: 'figma-plugin/code.js' });
  await figma.ui.onmessage({ type: 'import', document });
  assert.equal(messages.length, 1);
  assert.equal(messages[0].type, 'done', messages[0].message);
  const results = Array.from(messages[0].results);
  assert.deepEqual(results.map(result => result.size).sort(), Object.keys(document.views).sort());
  return results;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [, , path, ...widths] = process.argv;
  assert.ok(path, '请传入 figma-import.json');
  const results = await validateCapture(JSON.parse(readFileSync(path, 'utf8')));
  if (widths.length) assert.deepEqual(results.map(result => result.size).sort(), widths.sort());
  console.log(JSON.stringify(results));
}
