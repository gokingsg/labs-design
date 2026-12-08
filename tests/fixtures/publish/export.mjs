// Node-only, offline reference export from the frozen web service.
// Usage: node tests/fixtures/publish/export.mjs [path-to-native-workflows.json]
import assert from 'node:assert/strict';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { compileGraph, createWorkflowService } from '../../../apps/node-canvas/server/workflows.js';
import { alphaPublishScope } from '../../../apps/node-canvas/shared/alpha-publish.js';
import { createAlphaPublishService } from '../../../apps/node-canvas/server/alpha-publish.js';

const root = fileURLToPath(new URL('../../../', import.meta.url));
const output = fileURLToPath(new URL('./', import.meta.url));
const scratch = join(root, 'apps/macos/.build/pc10-tmp/publish-fixtures');
mkdirSync(scratch, { recursive: true });
const name = '旧版主视觉';
const created = '2026-12-08T00:00:00.000Z';
const newer = '2026-12-08T01:00:00.000Z';
const first = { nodes: [{ id: 'main', defId: 'M1', params: {} }], edges: [] };
const second = { nodes: [{ id: 'main', defId: 'M2', params: { instruction: '柔化色彩' } }], edges: [] };
const legacy = {
  workflows: {
    legacy: { id: 'legacy', name, draft: second, versions: [
      { version: 1, publishedAt: created, definition: compileGraph(first) },
      { version: 2, publishedAt: newer, definition: compileGraph(second) },
    ], futureField: { keep: true } },
  }, jobs: {}, creativeHistory: { prior: [{ brief: '需求', references: '{"images":[],"sources":[]}', memory: '旧想法' }] }, futureTopLevel: [1, 2],
};
const file = join(scratch, 'workflows.json');
if (process.argv[2]) {
  writeFileSync(file, readFileSync(process.argv[2]));
  const service = createWorkflowService({ directory: scratch });
  const app = service.list().find(w => w.name === '原生往返');
  assert.deepEqual(app.versions.map(v => v.version), [1, 2]);
  assert.equal(service.get(app.id).description, '原生说明');
  assert.equal(service.get('legacy').futureField.keep, true);
  assert.equal(service.get('legacy').versions[0].definition.fields[0].key, 'main.brief');
  assert.equal(service.get('legacy').versions[1].definition.fields[0].key, 'main.image');
  assert.equal(service.publish(app.id).version, 3);
  console.log(`网页版成功读取原生存档：${service.list().length} 个应用，原生 v1/v2 可读，可原地发布 v3`);
} else {
  writeFileSync(file, JSON.stringify(legacy));
  const service = createWorkflowService({ directory: scratch });
  const state = JSON.parse(readFileSync(file, 'utf8'));
  for (const workflow of Object.values(state.workflows)) {
    if (workflow.id.startsWith('visual-')) workflow.versions[0].publishedAt = created;
  }
  for (const status of ['queued', 'running', 'succeeded']) state.jobs[status] = {
    id: status, workflowId: 'legacy', version: 1, inputs: { 'main.brief': '需求' }, requestId: 'old-' + status,
    status, createdAt: created, completedNodes: status === 'succeeded' ? ['main'] : [], totalNodes: 1, webExtra: true,
  };
  const capture = fn => { try { fn(); } catch (e) { return e.message; } throw new Error('预期源函数拒绝'); };
  const errors = {
    empty: capture(() => compileGraph({ nodes: [], edges: [] })),
    name: capture(() => service.draft({ name: ' ', graph: first })),
    version: capture(() => service.submit('legacy', { version: 3, inputs: {} })),
    inputs: capture(() => service.submit('legacy', { version: 1, inputs: [] })),
    required: capture(() => service.submit('legacy', { version: 1, inputs: {} })),
    text: capture(() => service.submit('legacy', { version: 1, inputs: { 'main.brief': ' ' } })),
    image: capture(() => service.submit('legacy', { version: 2, inputs: { 'main.image': 'x' } })),
  };
  const graph = { nodes: [
    { id: 'brief', defId: 'io.brief', params: { value: '不应导出的需求正文' } },
    { id: 'image', defId: 'io.image', params: { value: 'data:image/png;base64,aGVsbG8=' } },
    { id: 'style', defId: 'design.slideStyle', params: { styleResult: '不应导出的结果' } },
    { id: 'palette', defId: 'design.palette', params: {} },
    { id: 'deck', defId: 'design.presentation', params: { pageCount: '12', deckResult: '不应导出的结果' } },
    { id: 'out', defId: 'io.output', params: {} },
    { id: 'creative', defId: 'prompt.creative', params: { designMode: 'logo', creativeResult: '不应导出的结果' } },
  ], edges: [
    { from: 'brief', fromPort: 'text', to: 'style', toPort: 'brief' },
    { from: 'brief', fromPort: 'text', to: 'deck', toPort: 'brief' },
    { from: 'image', fromPort: 'image', to: 'palette', toPort: 'image' },
    { from: 'palette', fromPort: 'palette', to: 'style', toPort: 'palette' },
    { from: 'style', fromPort: 'style', to: 'deck', toPort: 'style' },
    { from: 'deck', fromPort: 'presentation', to: 'out', toPort: 'result' },
  ] };
  const project = { id: '4076', name: 'Sea AI Design', workflows: { creative: '28174', slideStyle: '29723', deck: '29769' } };
  const alpha = createAlphaPublishService({ getProject: () => project });
  const scopes = Object.fromEntries(['all', 'connected', 'selected'].map(scope => {
    const options = { scope, selectedId: 'deck' };
    const { kit, filename } = alpha({ graph, name: ' 离线设计 ', requirements: ' 桌面优先 ', ...options });
    kit.createdAt = created;
    return [scope, { scoped: alphaPublishScope(graph, options), kit, filename }];
  }));
  for (const [name, value] of Object.entries({ 'workflows': state, 'validation': errors, 'alpha': { graph, project, scopes } })) {
    writeFileSync(join(output, `${name}.json`), JSON.stringify(value, null, 2) + '\n');
  }
  console.log('已从网页版离线生成工作流、校验文案、三种交接范围');
}
