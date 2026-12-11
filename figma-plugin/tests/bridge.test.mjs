import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import vm from 'node:vm';

const root = new URL('../', import.meta.url);
const html = readFileSync(new URL('ui.html', root), 'utf8');
const scripts = [...html.matchAll(/<script(?: id="bridge-client")?>([\s\S]*?)<\/script>/g)].map(match => match[1]);
const globals = {AbortController, setTimeout, clearTimeout};
const createBridge = vm.runInNewContext(scripts[0] + '\ncreateLabsBridge', {...globals});
const info = (appId = 'labs-design', serverId = '本机实例') => ({appId, protocol:'labs-figma-bridge/1', serverId});
const job = {id:'样例/1', requestId:'任务?1', serverId:'本机实例', title:'测试抓取'};
const {id, requestId, serverId} = job;
const identity = {id, requestId, serverId};
const capturePath = `/api/captures/${encodeURIComponent(id)}?requestId=${encodeURIComponent(requestId)}`;
const layers = {format:'labs-figma-capture/1', title:'本地测试样例', views:{pc:{},mobile:{}}};
const frames = [{size:'pc', frameId:'1:1', nodeCount:12}, {size:'mobile', frameId:'1:2', nodeCount:5}];
const flush = () => new Promise(resolve => setImmediate(resolve));
const reply = (data, ok = true) => ({ok, json:async () => data, text:async () => JSON.stringify(data)});

function harness(handler, rebuild = async () => frames) {
  const calls = [], statuses = [];
  let enabled = true;
  const bridge = createBridge({
    fetch: async (url, options) => {
      const {hostname, port, pathname, search} = new URL(url);
      assert.equal(hostname, 'localhost');
      assert.equal(options.redirect, 'error');
      const path = pathname + search;
      const body = options.body && JSON.parse(options.body);
      calls.push([Number(port), options.method || 'GET', path, body]);
      return handler(Number(port), path, body);
    },
    isEnabled: () => enabled,
    importLayers: async text => { calls.push(['重建', JSON.parse(text)]); return rebuild(text); },
    setStatus: text => statuses.push(text)
  });
  return {calls, statuses, tick:bridge.tick, enable: value => { enabled = value; }};
}

test('清单仅开放开发版回环端口，页面不加载外部脚本或字体', () => {
  const manifest = JSON.parse(readFileSync(new URL('manifest.json', root), 'utf8'));
  assert.equal(manifest.name, 'Labs Design · 网页图层导入');
  assert.equal(manifest.id, 'labs-design-web-layer-importer');
  assert.deepEqual(manifest.networkAccess.allowedDomains, ['none']);
  assert.deepEqual(manifest.networkAccess.devAllowedDomains, Array.from({length:10}, (_, i) =>
    `http://localhost:${9537+i}`));
  assert.ok(manifest.networkAccess.devAllowedDomains.every(url => !/\d+\.\d+\.\d+\.\d+/.test(new URL(url).hostname)),
    'Figma 清单不接受 IP 地址');
  assert.equal(scripts.length, 2);
  assert.doesNotMatch(html, /<script[^>]+src=|<link\b|@font-face|@import/i);
  // Figma 转发的插件消息 event.source 不是 parent，按来源过滤会让导入永远停在「正在导入」。
  assert.doesNotMatch(html, /event\.source/);
});

test('按端口顺序过滤独立版和不兼容协议，只连接 Labs Design', async () => {
  const fake = harness((port, path) => {
    if (port === 9537) throw new TypeError('连接被拒绝');
    if (port === 9538) return reply(info('web-to-figma'));
    if (port === 9539) return reply({...info(), protocol:'labs-figma-bridge/2'});
    return reply(path === '/api/server-info' ? info() : {pending:null});
  });
  fake.enable(false);
  await fake.tick();
  assert.equal(fake.calls.length, 0);
  fake.enable(true);
  await fake.tick();
  assert.deepEqual(fake.calls.map(([port,, path]) => [port, path]), [
    [9537, '/api/server-info'], [9538, '/api/server-info'], [9539, '/api/server-info'],
    [9540, '/api/server-info'], [9540, '/api/pending?plugin=1.0.0']
  ]);
  assert.equal(fake.statuses.at(-1), '已连接，等待发送');
});

test('按 GET 图层、确认开始、重建、回报完成的顺序投递双宽，重复任务不再重建', async () => {
  const fake = harness((_, path) => {
    if (path === '/api/server-info') return reply(info());
    if (path.startsWith('/api/pending')) return reply({pending:job});
    if (path === capturePath) return reply(layers);
    return reply({ok:true});
  });
  await fake.tick();
  await flush();
  assert.deepEqual(fake.calls, [
    [9537,'GET','/api/server-info',undefined], [9537,'GET','/api/pending?plugin=1.0.0',undefined],
    [9537,'GET',capturePath,undefined], [9537,'POST','/api/sync-start',identity],
    ['重建',layers], [9537,'POST','/api/sync-done',{...identity, success:true, imports:frames}]
  ]);
  assert.deepEqual(fake.statuses, ['正在导入', '已导入 2 个画板、17 个图层。']);
  await fake.tick();
  assert.equal(fake.calls.length, 7);
  assert.equal(fake.calls.at(-1)[2], '/api/pending?plugin=1.0.0');
});

test('失效任务不重建；重建失败或零图层会回报错误', async () => {
  for (const type of ['下载失效', '领取失效', '重建失败', '零图层']) {
    const fake = harness((_, path) => {
      if (path === '/api/server-info') return reply(info());
      if (path.startsWith('/api/pending')) return reply({pending:job});
      if (path === capturePath) return type === '下载失效' ? reply({error:'该导入任务已失效'}, false) : reply(layers);
      if (path === '/api/sync-start') return reply({ok:type !== '领取失效'});
      return reply({ok:true});
    }, async () => {
      if (type === '重建失败') throw new Error('图层结构无效');
      return [{...frames[0], nodeCount:0}];
    });
    await fake.tick();
    await flush();
    if (type.endsWith('失效')) {
      assert.equal(fake.calls.some(call => call[0] === '重建' || call[2] === '/api/sync-done'), false);
      assert.equal(fake.statuses.at(-1), '导入失败：该导入任务已失效');
    } else {
      const error = type === '重建失败' ? '图层结构无效' : '部分画板没有可编辑图层。';
      assert.deepEqual(fake.calls.at(-1), [9537,'POST','/api/sync-done',{...identity, success:false, imports:[], error}]);
      assert.equal(fake.statuses.at(-1), `导入失败：${error}`);
    }
  }
});

test('重建期间继续轮询，回报断线后重连只重试回报而不重复导入', async () => {
  let resolve, replies = 0;
  const fake = harness((_, path) => {
    if (path === '/api/server-info') return reply(info());
    if (path.startsWith('/api/pending')) return reply({pending:job});
    if (path === capturePath) return reply(layers);
    if (path === '/api/sync-done' && ++replies === 1) throw new TypeError('连接中断');
    return reply({ok:true});
  }, () => new Promise(done => { resolve = done; }));
  await fake.tick();
  await flush();
  await fake.tick();
  assert.equal(fake.calls.at(-1)[2], '/api/pending?plugin=1.0.0');
  resolve(frames);
  await flush();
  assert.match(fake.statuses.at(-1), /自动重连/);
  await fake.tick();
  assert.equal(fake.calls.filter(call => call[0] === '重建').length, 1);
  assert.equal(fake.calls.filter(call => call[2] === '/api/server-info').length, 2);
  assert.equal(fake.calls.filter(call => call[2] === '/api/sync-done').length, 2);
  assert.ok(fake.statuses.includes('已导入 2 个画板、17 个图层。'));
});

test('断开后扫描到端口末尾，再自动连接迁移到新端口的服务', async () => {
  let activePort = 9537;
  const fake = harness((port, path) => {
    if (port !== activePort) throw new TypeError('连接被拒绝');
    return reply(path === '/api/server-info' ? info('labs-design', `实例-${port}`) : {pending:null});
  });
  await fake.tick();
  activePort = 0;
  await fake.tick();
  assert.match(fake.statuses.at(-1), /自动重连/);
  await fake.tick();
  assert.equal(fake.calls.at(-1)[0], 9546);
  assert.equal(fake.statuses.at(-1), '未找到 Labs Design');
  activePort = 9546;
  await fake.tick();
  assert.equal(fake.calls.at(-1)[0], 9546);
  assert.equal(fake.statuses.at(-1), '已连接，等待发送');
});

test('两个页签在 iframe 中发送相同的重建消息，默认文件页不联网', async () => {
  const elements = new Map();
  const getElementById = id => {
    if (!elements.has(id)) elements.set(id, {textContent:'', setAttribute() {}});
    return elements.get(id);
  };
  let listener, period, pending;
  let networkCalls = 0;
  const messages = [];
  const parent = {postMessage({pluginMessage}) {
    messages.push(JSON.parse(JSON.stringify(pluginMessage)));
    queueMicrotask(() => listener({source:parent, data:{pluginMessage:{type:'done', results:frames}}}));
  }};
  vm.runInNewContext(scripts.join('\n'), {
    ...globals, parent, document:{getElementById},
    setInterval(tick, ms) { assert.equal(ms, 1500); period = tick; },
    window:{addEventListener(name, callback) { assert.equal(name, 'message'); listener = callback; },
      async fetch(url) {
        networkCalls++;
        if (url.endsWith('/api/server-info')) return reply(info());
        if (url.includes('/api/pending')) return reply({pending});
        if (url.includes('/api/captures/')) return reply(layers);
        return reply({ok:true});
      }}
  });
  const $ = getElementById;
  $('layout').value = 'auto';
  $('archive').files = [{size:100, text:async () => JSON.stringify(layers)}];
  $('archive').onchange();
  await period();
  await $('import').onclick();
  assert.equal(networkCalls, 0);
  assert.match($('file-status').textContent, /^已导入/);
  pending = job;
  $('bridge-tab').onclick();
  await flush();
  assert.match($('bridge-status').textContent, /^已导入/);
  assert.deepEqual(messages, Array(2).fill({type:'import', document:layers, layout:'auto'}));
});
