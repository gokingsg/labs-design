import {executionGraph} from './bypass.js';
/* Sea Flow Canvas —— alphamate(Alpha Intelligence)schema 草案编译器(ESM,v0.3)
 *
 * 把画布图编译为 Alpha Intelligence 工作流 schema 的【草案骨架】:
 *   输入节点      → start 节点的 fields
 *   M 功能模块    → 编译期展开为其原子能力子图(G/V/K/E → 平台节点)
 *   输出节点      → end 节点
 *
 * 诚实边界:导出的是【草案】,不是可直接提交的完整 schema。
 * 模型选择、提示词、变量引用、知识库 ID 等需要在 alphamate 平台上补全,
 * 并用 scripts/submit_schema.sh 提交(lint 会校验),最后试运行。
 * 参考:/alphamate skill 的 references/flows/ 文档。 */
import { getDef } from './registry.js';

/* 节点 id 清洗:仅字母数字下划线,不以数字开头 */
function sanitizeId(raw) {
  let id = String(raw).toLowerCase().replace(/[^a-z0-9_]/g, '_');
  if (!/^[a-z_]/.test(id)) id = 'n_' + id;
  return id;
}

/* 画布节点 id → alphamate 节点 id(追加能力编号避免冲突) */
function alphaId(node) {
  return sanitizeId(node.defId + '_' + node.id);
}

/* 上游变量引用:{{<scope>:<var_id>}}(alphamate 语法),草案阶段用 TODO 占位 */
function refPlaceholder(fromAlphaId, fromPort) {
  return '{{' + fromAlphaId + ':TODO_' + fromPort + '}}';
}

function buildStartFields(inputNodes) {
  return inputNodes.map(n => {
    const def = getDef(n.defId);
    return {
      id: sanitizeId(n.id) + '_id',
      name: sanitizeId(n.id),
      type: def.alpha.fieldType,
      constraints: { required: true }
    };
  });
}

function buildCapabilityNode(node, def, edges) {
  const incoming = edges.filter(e => e.to === node.id);
  const refs = {};
  incoming.forEach(e => { refs[e.toPort] = e.from; });

  const nodeId = alphaId(node);
  const base = { type: def.alpha.type, id: nodeId };

  /* 每个输入端口留一条 TODO 占位;内部原子定义无端口时仅留补全提示 */
  const inPorts = def.ports ? def.ports.in : [];
  const inputs = [];
  inPorts.forEach(p => {
    if (refs[p.name]) {
      inputs.push({
        name: p.name,
        type: 'string',
        value: 'TODO: 引用上游变量 ' + refPlaceholder(sanitizeId(refs[p.name]), p.name)
      });
    } else if (!p.optional) {
      inputs.push({ name: p.name, type: 'string', value: 'TODO: 未连线的必填输入,需补常量或变量引用' });
    }
  });
  inputs.push({ name: '_todo', type: 'string', value: def.alpha.note + ' 此草案需按 alphamate references/flows/nodes/ 文档补全该节点类型的全部必填 inputs。' });
  base.inputs = inputs;
  return base;
}

/* 模块展开:返回 { nodes, edges, first, last, titles } —— 在编译期展开为原子子图 */
function expandModule(moduleNode, def) {
  const nodes = [];
  const edges = [];
  const ids = [];
  const titles = {};
  def.atoms.forEach((atomId, i) => {
    const nid = sanitizeId(atomId + '_' + moduleNode.id + '_' + i);
    ids.push(nid);
    const atomDef = getDef(atomId);
    titles[nid] = atomDef ? atomDef.title : atomId;
    if (!atomDef || !atomDef.alpha) return;
    nodes.push({
      type: atomDef.alpha.type,
      id: nid,
      inputs: [{ name: '_todo', type: 'string', value: atomDef.alpha.note + '(由模块 ' + def.id + ' 展开)' }]
    });
    if (i > 0) edges.push({ from_id: ids[i - 1], to_id: nid });
  });
  return { nodes, edges, first: ids[0], last: ids[ids.length - 1], titles };
}

export function compile(graph) {
  graph = executionGraph(graph);
  const startFields = [];
  const alphaNodes = [];
  const alphaEdges = [];
  const warnings = [];
  if(graph.nodes.some(n=>['design.palette','design.presentation'].includes(n.defId)))warnings.push('PPT 和五色色板目前仅支持画布内真实运行，此 Alpha 草案不含完整集成，请勿用于覆盖 chatflow 29458。');
  if(graph.nodes.some(n=>n.defId==='image.vectorize'))warnings.push('PNG 转 SVG 已接通项目 4076 的完整工作流 28578。此草案仅表示能力骨架；请使用节点的「转换为 SVG」或本地发布功能执行完整链路，不要用本草案覆盖工作流 28578。');
  if(graph.nodes.some(n=>n.defId==='io.style'))warnings.push('风格节点由本地元素库和独立检索工作流执行，此 Alpha 草案不包含完整运行时；请使用画布真实执行或本地发布功能。');
  if(graph.nodes.some(n=>n.defId==='io.character'))warnings.push('人物参考的运行时已接通 workflow 28049；此草案导出仅保留图片输入字段，不包含素材存储与自动选图逻辑。独立接入时使用 illustration-reference.json 及素材包。');

  if(graph.nodes.some(n=>n.defId==='prompt.creative'))warnings.push('Prompt 创意在桌面端调用 workflow 28174；此 Alpha 草案仅保留文本输入，不包含创意探索逻辑，请使用画布真实执行或本地发布功能。');
  const inputNodes = graph.nodes.filter(n => { const d = getDef(n.defId); return d && d.kind === 'input'; });
  const outputNodes = graph.nodes.filter(n => n.defId === 'io.output');
  const capNodes = graph.nodes.filter(n => { const d = getDef(n.defId); return d && (d.kind === 'ai' || d.kind === 'deterministic'); });
  const modNodes = graph.nodes.filter(n => { const d = getDef(n.defId); return d && d.kind === 'module'; });

  if (!inputNodes.length) warnings.push('没有输入节点,start 节点将没有字段。');
  if (!outputNodes.length) warnings.push('没有输出节点,end 节点输出为占位。');

  startFields.push(...buildStartFields(inputNodes));

  /* 模块展开为原子子图 */
  const moduleMap = {}; /* moduleNodeId -> { first, last } */
  const moduleTitles = {};
  const moduleGroups = [];
  modNodes.forEach(mn => {
    const def = getDef(mn.defId);
    const sub = expandModule(mn, def);
    moduleMap[mn.id] = sub;
    Object.assign(moduleTitles, sub.titles);
    alphaNodes.push(...sub.nodes);
    alphaEdges.push(...sub.edges);
    moduleGroups.push({
      id: sanitizeId(mn.id),
      title: def.title,
      node_ids: sub.nodes.map(n => n.id)
    });
  });

  /* 画布上直接放置的原子节点(旧存档兼容) */
  capNodes.forEach(n => {
    const def = getDef(n.defId);
    if (!def.alpha) { warnings.push(n.defId + ' 没有 alphamate 映射,已跳过。'); return; }
    alphaNodes.push(buildCapabilityNode(n, def, graph.edges));
  });

  /* 边:canvas node id → alpha id(模块节点映射到子图首/尾) */
  function toAlpha(id, isSource) {
    if (moduleMap[id]) return isSource ? moduleMap[id].last : moduleMap[id].first;
    const node = graph.nodes.find(n => n.id === id);
    if (!node) return null;
    const def = getDef(node.defId);
    if (!def) return null;
    if (def.kind === 'input' || def.kind === 'lab') return 'start_node';
    if (def.kind === 'output') return 'end_node';
    return alphaId(node);
  }
  graph.edges.forEach(e => {
    const from = toAlpha(e.from, true);
    const to = toAlpha(e.to, false);
    if (!from || !to || from === to) return;
    alphaEdges.push({ from_id: from, to_id: to });
  });

  /* start 与 end */
  const startNode = { type: 'start', id: 'start_node', fields: startFields };
  const endNode = {
    type: 'end', id: 'end_node',
    outputs: outputNodes.length
      ? [{ name: 'result', type: 'string', value: 'TODO: 引用最终结果变量,如 {{<上游节点id>:<输出变量>}}' }]
      : [{ name: 'result', type: 'string', value: 'TODO: 连接输出节点后重新导出' }]
  };

  /* meta:节点标题,便于在 alphamate 画布上阅读 */
  const meta = {};
  Object.keys(moduleTitles).forEach(id => { meta[id] = { title: moduleTitles[id] }; });
  graph.nodes.forEach(n => {
    const def = getDef(n.defId);
    if (!def) return;
    if (def.kind === 'ai' || def.kind === 'deterministic') meta[alphaId(n)] = { title: def.title };
  });

  const schema = {
    schema: {
      nodes: [startNode, ...alphaNodes, endNode],
      edges: alphaEdges,
      agent_links: [],
      node_groups: moduleGroups,
      meta,
      custom_types: []
    },
    envVars: [],
    userVars: []
  };

  return { schema, warnings };
}

export const SUBMIT_STEPS = [
  '1. 在 https://ai.insea.io 的目标项目中新建一个 workflow,记下 workflowID。',
  '2. 在 alphamate skill 目录运行 bash scripts/authenticate.sh(会话过期时)。',
  '3. 把本草案与 read_schema.sh 读回的 schema_<workflowID>.json 合并(以平台结构为准)。',
  '4. 按 references/flows/nodes/ 文档补全每个节点的必填 inputs(模型、提示词、变量引用)。',
  '5. 运行 bash scripts/submit_schema.sh --id=<workflowID> --type=workflow,根据 lint 错误修正至通过。',
  '6. 试运行(trial_run)验证后,再决定是否发布。'
];

export const SUBMIT_STEPS_EN = [
  '1. Create a workflow in the target project at https://ai.insea.io and note its workflowID.',
  '2. In the alphamate skill directory, run bash scripts/authenticate.sh (when the session expires).',
  '3. Merge this draft with the schema_<workflowID>.json read back by read_schema.sh (the platform structure wins).',
  '4. Complete every node\'s required inputs (model, prompts, variable references) per references/flows/nodes/ docs.',
  '5. Run bash scripts/submit_schema.sh --id=<workflowID> --type=workflow and fix lint errors until it passes.',
  '6. Verify with a trial run before considering any release.'
];
