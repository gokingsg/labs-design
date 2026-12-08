import {executionGraph} from './bypass.js';
import {separationPortValue} from '../../shared/separation.js';
import {selectedProject} from './projectSelection.js';
import {referenceKey} from './creativeReferences.js';
import {creativeCacheSignature} from '../../shared/creative.js';
/* Sea Flow Canvas —— 流程引擎(ESM,v0.3)
 *
 * 对画布上的节点图做拓扑排序并逐节点"执行"。
 * 当前只有两类真实行为:
 *   1. 输入节点 —— 产出用户在参数面板填写的值;
 *   2. 纯工程模块 / 确定性节点 —— 对输入做可复现的本地摘要计算。
 * 含 AI 能力的模块产出 MOCK 占位信封,诚实标注"不是模型输出";
 * 真实执行由 alphamate(Alpha Intelligence)工作流承担:
 * 画布导出 schema 草案 → submit_schema.sh 提交 → 在平台试运行。 */

const MOCK_NOTE = '本地 mock 占位:仅示意数据流向,不是模型输出。真实执行请导出 alphamate 工作流。';
const DETERMINISTIC_NOTE = '确定性本地计算,可复现,不依赖模型。';

/* ---------- 图校验与拓扑排序 ---------- */
export function topoSort(nodes, edges) {
  const ids = nodes.map(n => n.id);
  const indeg = {};
  const adj = {};
  ids.forEach(id => { indeg[id] = 0; adj[id] = []; });
  edges.forEach(e => {
    if (!(e.from in indeg) || !(e.to in indeg)) return;
    adj[e.from].push(e.to);
    indeg[e.to] += 1;
  });
  const queue = ids.filter(id => indeg[id] === 0);
  const order = [];
  while (queue.length) {
    const id = queue.shift();
    order.push(id);
    adj[id].forEach(next => {
      indeg[next] -= 1;
      if (indeg[next] === 0) queue.push(next);
    });
  }
  if (order.length !== ids.length) {
    return { ok: false, error: '图中存在环,无法执行。请检查连线。' };
  }
  return { ok: true, order };
}

/* 新增一条边是否会成环(从 to 出发能否到达 from) */
export function wouldCycle(edges, from, to) {
  const adj = {};
  edges.forEach(e => {
    (adj[e.from] = adj[e.from] || []).push(e.to);
  });
  const seen = new Set();
  const stack = [to];
  while (stack.length) {
    const cur = stack.pop();
    if (cur === from) return true;
    if (seen.has(cur)) continue;
    seen.add(cur);
    (adj[cur] || []).forEach(n => stack.push(n));
  }
  return false;
}

/* ---------- 节点执行 ---------- */
function delay(ms) { return new Promise(resolve => setTimeout(resolve, ms)); }

function hashString(text) {
  let h = 2166136261;
  for (let i = 0; i < text.length; i++) { h ^= text.charCodeAt(i); h = Math.imul(h, 16777619); }
  return h >>> 0;
}

function envelope(node, status, data, notes, durationMs) {
  return {
    ok: status !== 'error',
    node: node.id,
    def: node.defId,
    status,
    at: new Date().toISOString(),
    durationMs,
    data,
    notes
  };
}

/* 收集某个节点的输入:{ portName: { from, fromPort, value, upstreamStatus } }
 * multi 端口聚合为数组:{ portName: { multi: true, items: [...], upstreamStatus } } */
function collectInputs(node, edges, outputs, def) {
  const inputs = {};
  const inPorts = def && def.ports ? def.ports.in : [];
  edges.filter(e => e.to === node.id).forEach(e => {
    const upstream = outputs[e.from];
    const item = {
      from: e.from,
      fromPort: e.fromPort,
      value: upstream && upstream.data ? separationPortValue(upstream.data.value,e.fromPort) : undefined,
      upstreamStatus: upstream ? upstream.status : 'missing'
    };
    const portDef = inPorts.find(p => p.name === e.toPort);
    if (portDef && portDef.multi) {
      if (!inputs[e.toPort]) inputs[e.toPort] = { multi: true, items: [], upstreamStatus: 'done' };
      inputs[e.toPort].items.push(item);
      if (item.upstreamStatus !== 'done') inputs[e.toPort].upstreamStatus = item.upstreamStatus;
    } else {
      inputs[e.toPort] = item;
    }
  });
  return inputs;
}

function summarize(value) {
  if (value == null) return '∅';
  if (Array.isArray(value)) return '[' + value.length + ' 项]';
  if (typeof value === 'string') return value.length > 60 ? value.slice(0, 60) + '…' : value;
  if (value && value.placeholder) return '[' + (value.portType || 'data') + ' 占位]';
  if (typeof value === 'object') {
    try { const s = JSON.stringify(value); return s.length > 60 ? s.slice(0, 60) + '…' : s; } catch (e) { return '[object]'; }
  }
  return String(value);
}

async function runNode(node, def, inputs) {
  const t0 = performance.now();

  if (Object.values(inputs).some(input => input.upstreamStatus === 'missing' || input.upstreamStatus === 'error')) {
    return envelope(node, 'error', null, '已连接的上游没有可用数据，请检查跳过状态或先运行上游节点。', performance.now() - t0);
  }

  if(['design.presentation','design.palette'].includes(def.id))return envelope(node,'error',null,'请使用节点内的生成按钮；本地 mock 运行不会调用 PPT 或取色。',performance.now()-t0);
  if(def.id==='design.rationale')return envelope(node,'error',null,'请在英文设计说明节点上生成或复制说明。',performance.now()-t0);

  /* 输入节点:产出用户配置的值(multi 传图节点产出数组) */
  if (def.kind === 'input') {
    if(def.id==='prompt.creative') {
      const brief=inputs.brief?.value??node.params?.brief??'',r=node.params?.creativeResult;
      const valid=r?.signature===creativeCacheSignature({projectId:selectedProject(),brief,params:node.params||{},references:referenceKey({images:[...(node.params?.images||[]),...(typeof inputs.refs?.value==='string'?[inputs.refs.value]:Array.isArray(inputs.refs?.value)?inputs.refs.value:[])],sources:[]})});
      return valid?envelope(node,'done',{portType:'text',value:r.m1_prompt},'已探索的创意提示词。',performance.now()-t0):envelope(node,'error',null,'请先在 Prompt 创意节点探索创意。',performance.now()-t0);
    }
    if(def.id==='io.style'){const r=node.params?.styleResult;return r?envelope(node,'done',{portType:'config',value:r},'风格规范与元素参考。',performance.now()-t0):envelope(node,'error',null,'请先准备风格参考；真实生成时会自动检索。',performance.now()-t0);}
    if(def.id==='io.character') {
      const assets=node.params?.referenceResult?.assets;
      return assets?.length?envelope(node,'done',{portType:'image',value:{illustrationAssets:assets,referenceContext:node.params.referenceResult.referenceContext}},'已选择的人物参考与创作需求。',performance.now()-t0):envelope(node,'error',null,'请先在人物节点生成参考。',performance.now()-t0);
    }
    if(def.id==='io.image'&&inputs.image?.value!==undefined)return envelope(node,'done',{portType:'image',value:inputs.image.value},'继承上游参考图。',performance.now()-t0);
    let value = node.params && node.params.value != null && node.params.value !== ''
      ? node.params.value
      : null;
    if (def.param && def.param.multi) {
      const arr = node.params && Array.isArray(node.params.images) ? node.params.images : [];
      value = arr.length ? arr : value; /* 兼容旧存档的单图 value */
      if (Array.isArray(value) && !value.length) value = null;
    }
    if (value == null) {
      return envelope(node, 'error', null, '输入节点未填写内容。', performance.now() - t0);
    }
    return envelope(node, 'done', { portType: def.ports.out[0].type, value }, '用户提供的输入。', performance.now() - t0);
  }

  /* 输出节点:收集上游结果 */
  if (def.kind === 'output') {
    const incoming = inputs.result;
    if (!incoming || incoming.value === undefined) {
      return envelope(node, 'error', null, '输出节点没有连入任何结果。', performance.now() - t0);
    }
    return envelope(node, 'done', { portType: 'any', value: incoming.value }, '最终结果(来源:' + incoming.from + ')。', performance.now() - t0);
  }

  // History restoration replays the saved asset, never replaces it with a mock.
  if (node.params?.restoredFrom && node.params.value && ['M1','M2'].includes(def.id)) {
    try {
      const value=JSON.parse(node.params.value);
      if(value?.real&&value.candidates?.length)return envelope(node,'review',{portType:'image',value},'历史存档结果（未重新生成）。',performance.now()-t0);
    } catch { /* fall through to ordinary validation */ }
  }

  /* 测试节点(lab):产出最近一次真实生成结果(params.value),供下游消费。
   * value 是 JSON 字符串时解析为对象,下游输出节点可直接渲染候选预览。 */
  if (def.kind === 'lab' || ['image.fusion','image.separate','image.vectorize','design.slideStyle','design.slideStyleAuto'].includes(def.id)) {
    const raw = node.params && node.params.value ? node.params.value : null;
    if (!raw) {
      return envelope(node, 'error', null, '测试节点还没有真实执行结果(先在节点上运行一次「生成预览 / 精修」)。', performance.now() - t0);
    }
    let value = raw;
    try { const o = JSON.parse(raw); if (o && typeof o === 'object') value = o; } catch { /* 保留原字符串 */ }
    return envelope(node, 'done', { portType: def.ports?.out?.[0]?.type || 'image', value }, '测试节点最近一次 alphamate 真实生成结果。', performance.now() - t0);
  }

  /* 必填输入检查(模块与原子节点共用;内部原子定义无端口时跳过) */
  const inPorts = def.ports ? def.ports.in : [];
  const outType = def.ports && def.ports.out.length ? def.ports.out[0].type : 'any';
  const missing = inPorts.filter(p => !p.optional && !inputs[p.name]);
  if (missing.length) {
    return envelope(node, 'error', null, '缺少必填输入:' + missing.map(p => p.name).join(', '), performance.now() - t0);
  }
  const upstreamBad = Object.keys(inputs).filter(k => inputs[k].upstreamStatus === 'error' || inputs[k].upstreamStatus === 'missing');
  if (upstreamBad.length) {
    return envelope(node, 'error', null, '上游节点未成功:' + upstreamBad.map(k => inputs[k].from).join(', '), performance.now() - t0);
  }

  /* 模块节点:对外是一个整体能力;内部原子链在编译 alphamate 草案时展开。
   * 含 AI 原子能力的模块本地只能 mock,标待复核;纯工程模块做确定性摘要。 */
  if (def.kind === 'module') {
    const inputSummary = {};
    Object.keys(inputs).forEach(k => {
      inputSummary[k] = inputs[k] && inputs[k].multi ? '[' + inputs[k].items.length + ' 项多路输入]' : summarize(inputs[k].value);
    });
    if (def.execKind === 'ai') {
      const wait = 300 + hashString(node.id) % 500;
      await delay(wait);
      return envelope(node, 'review',
        { portType: def.ports.out[0].type, value: { placeholder: true, module: def.id, received: inputSummary } },
        '本地 mock 占位:模块内部由 ' + def.atoms.join(' → ') + ' 执行,含 AI 能力,需复核;真实执行由 alphamate 工作流承担。',
        performance.now() - t0);
    }
    await delay(120);
    return envelope(node, 'done',
      { portType: outType, value: { deterministic: true, module: def.id, received: inputSummary } },
      '确定性本地计算(内部:' + def.atoms.join(' → ') + '),可复现,不依赖模型。',
      performance.now() - t0);
  }

  /* 内部原子节点(正常不出现在画布;保留以兼容旧存档) */
  if (def.kind === 'deterministic') {
    const stats = {};
    Object.keys(inputs).forEach(k => {
      const v = inputs[k].value;
      stats[k] = typeof v === 'string' ? { chars: v.length } : { type: (v && v.portType) || typeof v };
    });
    const seed = hashString(node.id + JSON.stringify(stats));
    await delay(80);
    return envelope(node, 'done',
      { portType: outType, value: { deterministic: true, seed, inputs: stats } },
      DETERMINISTIC_NOTE,
      performance.now() - t0);
  }

  /* AI 原子节点(旧存档兼容):mock 占位 */
  const wait = 200 + hashString(node.id) % 400;
  await delay(wait);
  const inputSummary = {};
  Object.keys(inputs).forEach(k => { inputSummary[k] = summarize(inputs[k].value); });
  return envelope(node, 'review',
    { portType: outType, value: { placeholder: true, capability: def.id, received: inputSummary } },
    MOCK_NOTE,
    performance.now() - t0);
}

/* hooks: onStatus(nodeId, status), onOutput(nodeId, envelope), onDone(summary), onError(msg) */
export async function run(nodes, edges, defs, hooks) {
  hooks = hooks || {};
  const skipped = nodes.filter(n => n.bypass).length;
  ({nodes, edges} = executionGraph({nodes, edges}, defs, {keepBlocked:true}));
  const sorted = topoSort(nodes, edges);
  if (!sorted.ok) {
    if (hooks.onError) hooks.onError(sorted.error);
    return { ok: false, error: sorted.error };
  }
  const byId = {};
  nodes.forEach(n => { byId[n.id] = n; });
  const outputs = {};
  let failed = 0, review = 0;
  for (const id of sorted.order) {
    const node = byId[id];
    const def = defs(node.defId);
    if (!def) {
      outputs[id] = { ok: false, status: 'error', notes: '未知节点类型:' + node.defId };
      failed++;
      continue;
    }
    if (hooks.onStatus) hooks.onStatus(id, 'running');
    const inputs = collectInputs(node, edges, outputs, def);
    let result;
    try {
      result = await runNode(node, def, inputs);
    } catch (err) {
      result = envelope(node, 'error', null, '执行异常:' + (err && err.message), 0);
    }
    outputs[id] = result;
    if (result.status === 'error') failed++;
    if (result.status === 'review') review++;
    if (hooks.onStatus) hooks.onStatus(id, result.status);
    if (hooks.onOutput) hooks.onOutput(id, result);
  }
  const summary = { ok: failed === 0, total: sorted.order.length, failed, review, skipped };
  if (hooks.onDone) hooks.onDone(summary);
  return summary;
}
