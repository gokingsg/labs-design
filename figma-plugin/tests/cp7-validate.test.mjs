import test from 'node:test';
import assert from 'node:assert/strict';
import { validateCapture } from './cp7-validate.mjs';

function document(root, width = 375) {
  return { format: 'labs-figma-capture/1', title: '离线校验夹具', views: { mobile: { dom: { page: { width, height: 812 }, root } } } };
}

test('CP7 校验器执行真实插件入口并接受单宽旋转节点', async () => {
  const importable = document({ type: 'element', children: [{ type: 'transform', children: [{ type: 'text' }] }] });
  assert.deepEqual(await validateCapture(importable), [{ size: 'mobile', types: { element: 1, transform: 1, text: 1 }, nodeCount: 3 }]);
});

test('CP7 校验器拒绝不支持的节点类型、坏尺寸和空画板', async () => {
  await assert.rejects(() => validateCapture(document({ type: 'element', children: [{ type: 'unknown' }] })), /图层结构无效/);
  await assert.rejects(() => validateCapture(document({ type: 'element' }, 0)), /图层包画板尺寸无效/);
  await assert.rejects(() => validateCapture({ ...document({ type: 'element' }), views: {} }), /图层包没有可导入的画板/);
});
