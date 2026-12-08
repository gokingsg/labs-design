import { registerHooks } from 'node:module';
import { writeFileSync } from 'node:fs';

// 只运行纯数据与图规则；i18n 引用的 React hook 不会被调用，无需安装前端依赖。
registerHooks({
  resolve(specifier, context, next) {
    if (specifier === 'react' && context.parentURL === new URL('../../../apps/node-canvas/src/i18n.js', import.meta.url).href) {
      return { url: 'data:text/javascript,export function useSyncExternalStore(){throw Error("Unexpected UI hook")}', shortCircuit: true };
    }
    return next(specifier, context);
  },
});
// i18n 只读取语言偏好；不启用 window，vendor 会把 SEA_MAP 写入 globalThis。
globalThis.localStorage = { getItem: key => key === 'sea-flow-lang' ? 'zh' : null };
const root = '../../../apps/node-canvas/';
const source = path => import(new URL(root + path, import.meta.url));
const { allDefs, getDef, PORT_TYPES, compatible, nodeExecutor, isNodeAvailable, defTitle } = await source('src/flow/registry.js');
const { makeNode, defaultWidth, nextId } = await source('src/flow/nodeFactory.js');
const { topoSort, wouldCycle } = await source('src/flow/engine.js');
const { executionEdges, executionGraph } = await source('src/flow/bypass.js');
const { compileGraph } = await source('server/workflows.js');
const { LABS_TEMPLATES } = await source('src/labs-templates.js');
const { getLang } = await source('src/i18n.js');
const save = (name, data) => writeFileSync(new URL(name, import.meta.url), JSON.stringify(data, null, 2) + '\n');

const definitions = Object.values(allDefs()).map(def => {
  const executor = nodeExecutor(def.id) || 'unavailable';
  // WORKFLOW_ROLES 不导出；记录 isNodeAvailable 请求的第一个键，避免复制角色表。
  let role;
  if (executor === 'alpha') isNodeAvailable(def.id, new Proxy({}, { get: (_, key) => (role = key, '123') }));
  const ports = list => (list || []).map(({name, type, optional = false, multi = false}) => ({name, type, optional, multi}));
  return {
    id: def.id, title: defTitle(def, getLang()), group: def.group, kind: def.kind, summary: def.summary || '',
    boundary: def.boundary ?? null, inputs: ports(def.ports?.in), outputs: ports(def.ports?.out),
    defaultParams: def.defaultParams || {}, param: def.param ?? null, executor, role,
    defaultWidth: defaultWidth(def.id), component: def.component || 'sea', internal: !!def.internal,
  };
});
const types = Object.keys(PORT_TYPES);
save('catalog.json', { count: definitions.length, definitions, types, compatibility: types.map(a => types.map(b => compatible(a, b))) });

const epoch = 1733659200000;
Date.now = () => epoch; // 固定工厂时钟，ID 与夹具可复现。
save('ids.json', { epoch, samples: [undefined, '', 'M2', 'e', 'e'].map(prefix => ({prefix, id: nextId(prefix)})) });
const draftNode = ({id, type, position, style, width, height, data}) => ({
  id, type, position, style, width, height, data: {defId: data.defId, params: data.params || {}, bypass: !!data.bypass},
});
const templates = LABS_TEMPLATES.map(template => {
  const {id, name, summary, nodes, edges} = template;
  // 以模板左上坐标为原点；网页版居中插入时仅改变统一偏移。
  const made = Object.fromEntries(nodes.map(n => [n.key, makeNode(n.defId, {x: n.x, y: n.y})]));
  return { id, name, summary, draft: {
    nodes: Object.values(made).map(draftNode),
    edges: edges.map(([from, sourceHandle, to, targetHandle]) => ({id: nextId('e'), source: made[from].id, sourceHandle, target: made[to].id, targetHandle, type:'default'})),
    viewport: null,
  }};
});
save('templates.json', templates);

const edge = (from, fromPort, to, toPort) => ({from, fromPort, to, toPort});
const arrows = pairs => pairs.map(([from, to]) => edge(from, 'image', to, 'image'));
const rfEdges = edges => edges.map(({from, fromPort, to, toPort}, i) => ({id:`e${i}`, source:from, sourceHandle:fromPort, target:to, targetHandle:toPort, type:'default'}));
save('rules.json', [
  [['c','a','b','d'], [['a','c'],['b','d']]],
  [['a','b','c'], [['a','c'],['a','b'],['absent','a']]],
  [['a','b','c'], [['a','b'],['b','c'],['c','a']]],
  [['a','b'], [['a','b'],['a','b']]],
  [[], []],
].map(([ids, pairs]) => {
  const edges = arrows(pairs);
  const queries = [['a','a'],['a','b'],['b','a'],['c','a'],['c','d'],['a','absent']];
  return {ids, edges:rfEdges(edges), topology:topoSort(ids.map(id => ({id})), edges),
    cycles:queries.map(([from,to]) => ({from,to, expected:wouldCycle(edges,from,to)}))};
}));

const bypassCases = [
  ['无旁路', {a:'io.image',z:'io.output'}, [], [], [edge('a','image','z','result')]],
  ['串联旁路及多路来源', {a:'io.image',b:'io.image',x:'io.image',y:'io.image',z:'io.image',single:'io.output'}, ['x','y'], [], [
    edge('a','image','x','image'),edge('b','image','x','image'),edge('x','image','y','image'),edge('y','image','z','image'),edge('y','image','single','result')]],
  ['同名优先，否则注册顺序', {a:'io.image',b:'io.image',x:'image.fusion',z:'io.output'}, ['x'], [], [
    edge('a','image','x','foreground'),edge('b','image','x','background'),edge('x','image','z','result')]],
  ['同名胜过精确类型，精确类型胜过端口顺序', {a:'io.image',b:'io.image',x:'fixture.relay',z:'io.output'}, ['x'], [], [
    edge('a','image','x','any'),edge('b','image','x','exact'),edge('x','matched','z','result'),edge('x','any','z','result')],
    {id:'fixture.relay', inputs:[{name:'any',type:'any',optional:false,multi:false},{name:'exact',type:'image',optional:false,multi:false}],
      outputs:[{name:'matched',type:'image',optional:false,multi:false},{name:'any',type:'image',optional:false,multi:false}]}],
  ['未接入与缺失来源保留空线', {a:'io.image',x:'M2',y:'M2',z:'io.output',w:'io.output'}, ['x','y'], ['a','w'], [
    edge('a','image','x','image'),edge('x','image','z','result'),edge('y','image','z','result'),edge('a','image','z','result'),edge('a','image','w','result')]],
  ['旁路环与最终类型过滤', {a:'io.brief',x:'io.image',y:'io.image',z:'io.output',w:'M2'}, ['x','y'], [], [
    edge('y','image','x','image'),edge('x','image','y','image'),edge('x','image','z','result'),edge('a','text','x','image'),edge('x','image','w','image')]],
];
save('bypass.json', bypassCases.map(([name, defs, bypass, unavailable, wires, custom]) => {
  const nodes = Object.entries(defs).map(([id,defId]) => ({id, type:'sea', position:{x:0,y:0}, data:{defId, params:{}, bypass:bypass.includes(id), unavailable:unavailable.includes(id)}}));
  const edges = rfEdges(wires);
  const registry = id => custom && custom.id === id ? {ports:{in:custom.inputs,out:custom.outputs}} : getDef(id);
  const execution = executionGraph({nodes:nodes.map(({id,data}) => ({id,...data})), edges:wires.map((wire,i) => ({id:edges[i].id,...wire}))}, registry);
  return {name, nodes, edges, unavailable, custom, expected:executionEdges(nodes,edges,registry),
    active:execution.nodes.map(n => n.id), unblocked:execution.edges.map(e => e.id)};
}));

const n = (id, defId, params = {}) => ({id,defId,params});
const m = n('m','M1'), b = n('b','io.brief',{value:'年会'}), o = n('o','io.output');
const text = edge('b','text','m','brief'), result = edge('m','candidates','o','result');
const cases = [
  ['空图', [], []], ['超限', Array.from({length:31}, (_,i) => n(`n${i}`,'M1')), []],
  ['30 节点及 ID 边界', Array.from({length:30}, (_,i) => n(`n_-${i}`,'io.image')).map((node,i) => i === 29 ? n(node.id,'image.vectorize') : node),
    Array.from({length:29}, (_,i) => edge(`n_-${i}`,'image',`n_-${i+1}`,'image'))],
  ['非法 ID', [n('有 空格','M1')], []], ['空 ID', [n('','M1')], []], ['重复 ID',[m,m],[]],
  ['没有生成节点',[b],[]], ['创意模式错误',[n('p','prompt.creative',{designMode:'wrong'}),m],[]],
  ['创意模式不能为 null',[n('p','prompt.creative',{designMode:null}),m],[]],
  ['端口不存在',[m,b],[edge('b','missing','m','brief')]], ['空端口',[m,b],[edge('b',null,'m','brief')]],
  ['端口类型不符',[m,b],[edge('b','text','m','refs')]], ['节点不存在',[m],[edge('b','text','m','brief')]],
  ['多输入不允许',[m,n('a','io.image'),n('b','io.image')],[edge('a','image','m','refs'),edge('b','image','m','refs')]],
  ['发布环',[m,n('r','M2')],[edge('m','candidates','r','image'),edge('r','image','m','refs')]],
  ['多个末端',[m,b],[]], ['末端模块限制',[m,n('s','prompt.creative')],[edge('m','candidates','s','refs')]],
  ['末端输出须图像',[m,b,o,n('p','prompt.creative')],[edge('m','candidates','p','refs'),edge('b','text','p','brief'),edge('p','prompt','o','result')]],
  ['生成后输出',[o,m,b],[text,result]],
  ['发布排序每步重新扫描',[m,b,n('i','io.brief'),n('r','M2')],[text,edge('m','candidates','r','image'),edge('i','text','r','instruction')]],
  ['人物经图片中转',[n('r','M2'),n('i','io.image'),n('c','io.character')],[edge('c','image','i','image'),edge('i','image','r','image')]],
  ['人物保留原图',[n('r','M2',{referenceBehavior:'refine'}),n('c','io.character',{brief:'已填写'})],[edge('c','image','r','image')]],
  ['直连图像素材',[n('r','M2'),n('i','io.image'),b],[edge('i','image','r','image'),edge('b','text','r','instruction')]],
  ['分离默认字段',[n('s','image.separate',{image:{assetId:'fixture'}})],[]],
  ['风格与创意默认字段',[n('s','io.style'),m,n('p','prompt.creative')],[edge('s','style','m','style'),edge('p','prompt','m','brief')]],
  ...definitions.map(def => [`白名单 ${def.id}`,[n('module',def.id,{instruction:'示例'})],[]]),
];
save('compile.json', cases.map(([name,nodes,edges]) => {
  let expected, error;
  try { expected = compileGraph({nodes,edges}); } catch (e) { if (e.status !== 400) throw e; error = e.message; }
  return {name, nodes, edges:rfEdges(edges), expected, error};
}));

// 运行时只使用编入 Swift 的数据，不读夹具也不依赖 Node 或 SwiftPM 资源。
if (process.argv.includes('--swift')) {
  const swift = path => new URL(`../../../apps/macos/Sources/LabsGraphCore/${path}`, import.meta.url);
  const q = value => '"' + value.replaceAll('\\', '\\\\').replaceAll('"', '\\"')
    .replace(/[\u0000-\u001f]/g, c => `\\u{${c.charCodeAt(0).toString(16)}}`) + '"';
  const json = value => {
    if (value === null) return '.null';
    if (Array.isArray(value)) return value.length ? `[${value.map(json).join(', ')}]` : '.array([])';
    if (typeof value === 'object') return Object.keys(value).length ? dictionary(value) : '.object([:])';
    return typeof value === 'string' ? q(value) : String(value);
  };
  const dictionary = obj => Object.keys(obj).length ? `[${Object.entries(obj).map(([key,value]) => `${q(key)}: ${json(value)}`).join(', ')}]` : '[:]';
  const port = p => `.init(name: ${q(p.name)}, type: .${p.type}${p.optional ? ', optional: true' : ''}${p.multi ? ', multi: true' : ''})`;
  const param = ({key,label,kind,placeholder,accept,multi,...extra}) =>
    `.init(key: ${q(key)}, label: ${q(label)}, kind: ${q(kind)}${placeholder ? ', placeholder: '+q(placeholder) : ''}${accept ? ', accept: '+q(accept) : ''}${multi ? ', multi: true' : ''}${Object.keys(extra).length ? ', extra: '+dictionary(extra) : ''})`;
  const header = '// 由 tests/fixtures/graph/export-graph-fixtures.mjs --swift 生成，请勿手改。\n';
  writeFileSync(swift('NodeCatalog.generated.swift'), header + `\nextension NodeCatalog {\n    static let definitions: [NodeDefinition] = [\n${definitions.map(d =>
    `        .init(id: ${q(d.id)}, title: ${q(d.title)}, group: ${q(d.group)}, kind: ${q(d.kind)},\n              summary: ${q(d.summary)}, boundary: ${d.boundary === null ? 'nil' : q(d.boundary)},\n              inputs: [${d.inputs.map(port).join(', ')}], outputs: [${d.outputs.map(port).join(', ')}],\n              defaultParams: ${dictionary(d.defaultParams)}, param: ${d.param ? param(d.param) : 'nil'},\n              executor: ${d.role ? `.alpha(role: ${q(d.role)})` : '.'+d.executor}, defaultWidth: ${d.defaultWidth}),`).join('\n')}\n    ]\n\n    static let components: [String: String] = [${definitions.filter(d => d.component !== 'sea').map(d => `${q(d.id)}: ${q(d.component)}`).join(', ')}]\n    static let internalIDs: Set<String> = [${definitions.filter(d => d.internal).map(d => q(d.id)).join(', ')}]\n}\n`);
  writeFileSync(swift('GraphTemplates.generated.swift'), header + `\nextension GraphTemplates {\n    public static let all: [GraphTemplate] = [\n${LABS_TEMPLATES.map(t =>
    `        .init(id: ${q(t.id)}, name: ${q(t.name)}, summary: ${q(t.summary)}, nodes: [\n${t.nodes.map(n => `            .init(key: ${q(n.key)}, definitionID: ${q(n.defId)}, x: ${n.x}, y: ${n.y}),`).join('\n')}\n        ], links: [\n${t.edges.map(e => `            .init(${e.map(q).join(', ')}),`).join('\n')}\n        ]),`).join('\n')}\n    ]\n}\n`);
}
