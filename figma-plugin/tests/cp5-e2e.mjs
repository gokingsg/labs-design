import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {setTimeout as sleep} from 'node:timers/promises';
import vm from 'node:vm';

const port = Number(process.argv[2]);
assert.ok(Number.isInteger(port) && port >= 9537 && port <= 9546, '请传入登记范围内的桥接端口');
const html = readFileSync(new URL('../ui.html', import.meta.url), 'utf8');
const script = html.match(/<script id="bridge-client">([\s\S]*?)<\/script>/)?.[1];
assert.ok(script, '未找到插件协议脚本');
const createBridge = vm.runInNewContext(`${script}\ncreateLabsBridge`, {AbortController, setTimeout, clearTimeout});
const calls = [], statuses = [];
let rebuilt = 0;
const bridge = createBridge({
  async fetch(raw, options) {
    const url = new URL(raw);
    assert.equal(url.protocol, 'http:');
    assert.equal(url.hostname, '127.0.0.1');
    assert.ok(Number(url.port) >= 9537 && Number(url.port) <= port);
    const response = await fetch(raw, options);
    if (Number(url.port) === port) calls.push([options.method ?? 'GET', url.pathname, response.status]);
    return response;
  },
  isEnabled: () => true,
  async importLayers(text) {
    assert.equal(++rebuilt, 1);
    const layers = JSON.parse(text);
    assert.equal(layers.format, 'labs-figma-capture/1');
    assert.equal(layers.mock, true);
    assert.deepEqual(Object.keys(layers.views).sort(), ['mobile', 'pc']);
    return [{size:'pc', frameId:'测试:1', nodeCount:12}, {size:'mobile', frameId:'测试:2', nodeCount:5}];
  },
  setStatus: text => statuses.push(text)
});

await bridge.tick();
for (let deadline = Date.now() + 5000; !statuses.some(text => /^已导入|^导入失败/.test(text)) && Date.now() < deadline;) {
  await sleep(25);
}
assert.equal(statuses.at(-1), '已导入 2 个画板、17 个图层。');
assert.equal(rebuilt, 1);
assert.match(calls[2]?.[1] ?? '', /^\/api\/captures\/[\da-f-]+$/i);
assert.deepEqual(calls, [
  ['GET', '/api/server-info', 200], ['GET', '/api/pending', 200],
  ['GET', calls[2][1], 200], ['POST', '/api/sync-start', 200], ['POST', '/api/sync-done', 200]
]);
console.log(calls.map(([method, path, status]) => `${method} ${path.replace(/\/captures\/.+/, '/captures/<id>')} ${status}`).join(' → '));
console.log(`模拟重建：${statuses.at(-1)}`);
