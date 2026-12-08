import { registerHooks } from 'node:module';
import { readFileSync, writeFileSync } from 'node:fs';

// 模拟试跑黄金样例导出：直接运行网页版 engine.js 的 run()（只读源码），逐节点捕获信封，
// 供 apps/macos 的 PC05aMockGoldenTests 对拍。图形与参数是手写样例，不代表真实平台输出。
// 用法：node tests/fixtures/alpha/image/mock-golden/export-mock-golden.mjs
registerHooks({
  resolve(specifier, context, next) {
    if (specifier === 'react' && context.parentURL === new URL('../../../../../apps/node-canvas/src/i18n.js', import.meta.url).href) {
      return { url: 'data:text/javascript,export function useSyncExternalStore(){throw Error("Unexpected UI hook")}', shortCircuit: true };
    }
    return next(specifier, context);
  },
});
globalThis.localStorage = { getItem: key => (key === 'sea-flow-lang' ? 'zh' : null) };
const root = '../../../../../apps/node-canvas/';
const source = path => import(new URL(root + path, import.meta.url));
const { getDef } = await source('src/flow/registry.js');
const { run } = await source('src/flow/engine.js');
const { creativeCacheSignature } = await source('shared/creative.js');
const { referenceKey } = await source('src/flow/creativeReferences.js');

const PROJECT = '4076';
const imgA = 'data:image/png;base64,AAAA';
const imgB = 'data:image/png;base64,BBBB';
const imgC = 'data:image/png;base64,CCCC';
const BRIEF = '2026 年会主视觉，主题「同行」，需要 KV 与 Banner。';
const LONG_BRIEF = '2026 年会主视觉，主题「同行」，需要 KV、Banner、EDM 与报名页，中文为主，风格延续品牌，输出三套方向供 HR 评审。';
const CREATIVE_PROMPT = 'M1 提示词：以「同行」为主题的年会主视觉，蓝金配色，构图留白。';

const styleResult = {
  ok: true, styleId: 'sea-illustration', elementIds: ['el-wave', 'el-sun'],
  brief: '风格规范节选', reason: '匹配年会主题', missing: [],
  revision: '15eb954fb4c5b20f', assets: [{ id: 'el-wave', name: '海浪' }], signature: 'sig-style-1',
};
const referenceResult = {
  assets: [{ id: 'robert', name: 'Robert', action: 'Stand', view: 'Front', file: 'characters/robert/stand-front.png', mime: 'image/png' }],
  referenceContext: { brief: '人物需求', selectionReason: '单选' },
};
const m1Value = {
  real: true, module: 'M1', plan: '方向 A', titles: ['候选 1', '候选 2'],
  candidates: [{ url: 'data:image/png;base64,DDDD' }, { url: 'data:image/png;base64,EEEE' }], usage: null,
};
const m2Value = {
  real: true, module: 'M2', prompt: '改字', plan: '', titles: ['精修 1'],
  candidates: [{ url: 'data:image/png;base64,FFFF' }], usage: null,
};
const separateValue = {
  real: true, module: 'image.separate', titles: ['前景图（纯白底）', '补全背景'],
  candidates: [
    { role: 'foreground', url: 'data:image/png;base64,F0F0' },
    { role: 'background', url: 'data:image/png;base64,B0B0' },
  ],
  usage: null,
};
const vectorizeValue = {
  real: true, module: 'image.vectorize', titles: ['矢量结果'],
  candidates: [{ url: 'data:image/png;base64,V1V1', svgUrl: '/api/history/vector-1/vectorized.svg' }], usage: null,
};

// Prompt 创意签名（与网页版同一函数计算）。
const creativeSig = ({ brief, designMode, variationKey, images }) =>
  creativeCacheSignature({
    projectId: PROJECT, brief,
    params: { designMode, variationKey },
    references: referenceKey({ images, sources: [] }),
  });

const N = (id, defId, params = {}, extra = {}) => ({ id, defId, params, ...extra });
const E = (id, from, fromPort, to, toPort) => ({ id, from, fromPort, to, toPort });

const scenarios = [
  {
    name: 'kv-flow',
    comment: '主链路：需求→创意→M1→输出；多路参考图、风格与人物节点、缺输入与说明节点报错。',
    nodes: [
      N('n1', 'io.brief', { value: BRIEF }),
      N('n6', 'io.image', { images: [imgA, imgB] }),
      N('n7', 'io.style', { styleResult }),
      N('n8', 'io.character', { referenceResult }),
      N('n9', 'prompt.creative', {
        brief: '', designMode: 'general', variationKey: 'vk-1', images: [imgC],
        creativeResult: {
          m1_prompt: CREATIVE_PROMPT,
          signature: creativeSig({ brief: BRIEF, designMode: 'general', variationKey: 'vk-1', images: [imgC, imgA, imgB] }),
        },
      }),
      N('n2', 'M1'),
      N('n3', 'io.output'),
      N('n4', 'M2'),
      N('n5', 'design.rationale'),
      N('n10', 'io.character'),
      N('n11', 'io.style'),
    ],
    edges: [
      E('e1', 'n1', 'text', 'n9', 'brief'),
      E('e2', 'n6', 'image', 'n9', 'refs'),
      E('e3', 'n9', 'prompt', 'n2', 'brief'),
      E('e4', 'n6', 'image', 'n2', 'refs'),
      E('e5', 'n7', 'style', 'n2', 'style'),
      E('e6', 'n2', 'candidates', 'n3', 'result'),
      E('e7', 'n2', 'candidates', 'n5', 'image'),
    ],
  },
  {
    name: 'replay-and-errors',
    comment: '历史回放、测试节点回放、错误分支、旁路阻断与旁路穿通、分离端口切片。',
    nodes: [
      N('n1', 'M1', { restoredFrom: { runId: '20260102_120000-ab12', at: '2026-01-02T12:00:00.000Z' }, value: JSON.stringify(m1Value) }),
      N('n2', 'M2', { restoredFrom: { runId: 'r2' }, value: '{"real":false}' }),
      N('n3', 'io.m2lab', { value: JSON.stringify(m2Value) }),
      N('n4', 'image.fusion'),
      N('n5', 'image.fusion', { value: 'plain text' }),
      N('n6', 'image.vectorize', { value: JSON.stringify(vectorizeValue) }),
      N('n7', 'design.palette'),
      N('n8', 'io.brief'),
      N('n9', 'io.output'),
      N('n10', 'io.brief', { value: '被跳过的需求' }, { bypass: true }),
      N('n11', 'M9'),
      N('n12', 'M9', {}, { bypass: true }),
      N('n13', 'io.brief', { value: '穿通需求' }),
      N('n14', 'M9'),
      N('n15', 'io.brief', { value: '把标题改成「同行 2026」' }),
      N('n16', 'M2'),
      N('n17', 'image.separate', { value: JSON.stringify(separateValue) }),
      N('n18', 'M2'),
    ],
    edges: [
      E('e1', 'n1', 'candidates', 'n7', 'image'),
      E('e2', 'n10', 'text', 'n11', 'query'),
      E('e3', 'n13', 'text', 'n12', 'query'),
      E('e4', 'n12', 'answer', 'n14', 'query'),
      E('e5', 'n1', 'candidates', 'n16', 'image'),
      E('e6', 'n15', 'text', 'n16', 'instruction'),
      E('e7', 'n17', 'background', 'n18', 'image'),
      E('e8', 'n15', 'text', 'n18', 'instruction'),
    ],
  },
  {
    name: 'multi-and-summary',
    comment: '多路输入聚合、超长需求截断、确定性模块摘要、缺必填输入。',
    nodes: [
      N('n1', 'io.image', { images: [imgA] }),
      N('n2', 'io.image', { images: [imgB] }),
      N('n3', 'io.image', { value: imgC }),
      N('n4', 'io.brief', { value: LONG_BRIEF }),
      N('n5', 'io.file', { value: '/tmp/年会KV.png' }),
      N('n6', 'io.brief', { value: LONG_BRIEF }),
      N('n7', 'io.config', { value: '{"a":1}' }),
      N('n8', 'M1'),
      N('n9', 'M7'),
      N('n10', 'M9'),
    ],
    edges: [
      E('e1', 'n1', 'image', 'n8', 'refs'),
      E('e2', 'n2', 'image', 'n8', 'refs'),
      E('e3', 'n3', 'image', 'n8', 'refs'),
      E('e4', 'n4', 'text', 'n8', 'brief'),
      E('e5', 'n5', 'file', 'n9', 'file'),
      E('e6', 'n7', 'config', 'n9', 'config'),
      E('e7', 'n6', 'text', 'n10', 'query'),
    ],
  },
  {
    name: 'creative',
    comment: 'Prompt 创意签名：logo 模式、签名不符、非法模式、连线需求与未探索。',
    nodes: [
      N('n1', 'prompt.creative', {
        brief: 'logo 需求', designMode: 'logo', variationKey: 'vk2', images: [imgA],
        creativeResult: {
          m1_prompt: 'logo 提示词',
          signature: creativeSig({ brief: 'logo 需求', designMode: 'logo', variationKey: 'vk2', images: [imgA, imgB] }),
        },
      }),
      N('n2', 'prompt.creative', { brief: '需求', creativeResult: { m1_prompt: 'x', signature: 'wrong' } }),
      N('n3', 'prompt.creative', { brief: '需求', designMode: 'neon', creativeResult: { m1_prompt: 'x', signature: 'y' } }),
      N('n4', 'prompt.creative', {
        brief: '', designMode: 'general',
        creativeResult: {
          m1_prompt: '连线需求提示词',
          signature: creativeSig({ brief: '有线需求', designMode: 'general', variationKey: '', images: [] }),
        },
      }),
      N('n5', 'prompt.creative', { brief: '需求' }),
      N('n6', 'io.image', { images: [imgB] }),
      N('n7', 'io.brief', { value: '有线需求' }),
    ],
    edges: [
      E('e1', 'n6', 'image', 'n1', 'refs'),
      E('e2', 'n7', 'text', 'n4', 'brief'),
    ],
  },
  {
    name: 'cycle',
    comment: '成环整次失败。',
    nodes: [N('n1', 'M9'), N('n2', 'M9')],
    edges: [E('e1', 'n1', 'answer', 'n2', 'query'), E('e2', 'n2', 'answer', 'n1', 'query')],
  },
];

// 5 个内置模板（PC01 从 src/labs-templates.js 导出的 tests/fixtures/graph/templates.json）：
// 「原样插入」即用户插入模板后直接点「模拟试跑」；「填入输入」把需求与参考图填上再跑。
// 集成负责人补充（2026-12-08），对应 PC05a 验收「对 5 个模板逐个跑一遍」。
const templates = JSON.parse(readFileSync(new URL('../../../graph/templates.json', import.meta.url), 'utf8'));
for (const template of templates) {
  const toScenario = fill => ({
    name: `template:${template.id}${fill ? '+inputs' : ''}`,
    comment: `模板「${template.name}」${fill ? '填入需求与参考图后' : '原样插入后'}模拟试跑。`,
    nodes: template.draft.nodes.map(node => {
      const params = { ...node.data.params };
      if (fill && node.data.defId === 'io.brief') params.value = BRIEF;
      if (fill && node.data.defId === 'io.image') params.images = [imgA];
      return N(node.id, node.data.defId, params, node.data.bypass ? { bypass: true } : {});
    }),
    edges: template.draft.edges.map(edge => E(edge.id, edge.source, edge.sourceHandle, edge.target, edge.targetHandle)),
  });
  scenarios.push(toScenario(false), toScenario(true));
}

const results = [];
for (const scenario of scenarios) {
  const outputs = {};
  const hooks = {
    onOutput: (id, envelope) => {
      outputs[id] = {
        status: envelope.status,
        portType: envelope.data?.portType ?? null,
        value: envelope.data?.value === undefined ? null : envelope.data.value,
        notes: envelope.notes,
        mock: envelope.mock === true,
      };
    },
  };
  const summary = await run(scenario.nodes, scenario.edges, getDef, hooks);
  results.push({ ...scenario, summary, outputs });
}

// 签名/哈希向量：原生 JSStringify 与 MockRunExecutor 的签名计算必须逐字节一致（缓存命中前提）。
const signatureVectors = [
  { brief: '年会主视觉', designMode: 'general', variationKey: '', images: [], sources: [] },
  { brief: 'logo 需求', designMode: 'logo', variationKey: 'vk2', images: [imgA, imgB], sources: [] },
  { brief: '含 emoji 的需求 🎈', designMode: 'general', variationKey: 'vk-3', images: [imgC], sources: ['https://example.com/a.png'] },
].map(v => ({
  ...v,
  references: referenceKey({ images: v.images, sources: v.sources }),
  signature: creativeCacheSignature({
    projectId: PROJECT, brief: v.brief,
    params: { designMode: v.designMode, variationKey: v.variationKey },
    references: referenceKey({ images: v.images, sources: v.sources }),
  }),
}));

// hashString 向量（engine.js 的模块内函数，这里按同一算法逐行复制计算，仅用于夹具）。
const hashString = text => {
  let h = 2166136261;
  for (let i = 0; i < text.length; i++) { h ^= text.charCodeAt(i); h = Math.imul(h, 16777619); }
  return h >>> 0;
};
const hashVectors = ['n1', 'm1', 'iobrief_lx3k9a2', '年会', '🎈'].map(text => ({ text, hash: hashString(text) }));

const payload = {
  source: 'apps/node-canvas/src/flow/engine.js run() 钩子导出（只读源码，不修改源项目）',
  notes: '模拟试跑黄金样例：图形与参数为手写样例，不是真实平台输出；durationMs/at 不参与对拍。',
  projectId: PROJECT,
  scenarios: results,
  signatureVectors,
  hashVectors,
};
writeFileSync(new URL('mock-golden.json', import.meta.url), JSON.stringify(payload, null, 2) + '\n');
console.log('mock-golden.json:', results.map(s => `${s.name}(${Object.keys(s.outputs).length} 节点)`).join(', '));
