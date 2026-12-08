// Canvas -> Alpha's project builder. This exports a build task, never runs a model.
export const ALPHA_PUBLISH_NODES = Object.freeze({
  'io.brief': {title:'输入 · 需求文字',in:{},out:{text:'text'},params:[]},
  'io.image': {title:'输入 · 参考图片',in:{image:'image'},out:{image:'image'},multi:['image'],params:[]},
  'prompt.creative': {title:'提示词优化',role:'creative',in:{brief:'text',refs:'image'},out:{prompt:'text'},params:['designMode']},
  'design.slideStyle': {title:'PPT · 样式探索',role:'slideStyle',in:{brief:'text',refs:'image',palette:'palette'},out:{style:'slideStyle'},multi:['refs'],params:[]},
  'design.slideStyleAuto': {title:'PPT · 风格自拟',role:'slideStyleAuto',in:{brief:'text',refs:'image',palette:'palette'},out:{style:'slideStyle'},multi:['refs'],params:[]},
  'design.presentation': {title:'生成 · PPT 整套演示',role:'deck',in:{brief:'text',style:'slideStyle',logo:'image',attachments:'image'},out:{presentation:'presentation'},multi:['attachments'],params:['pageCount']},
  'design.palette': {title:'品牌 · 五色色板',in:{image:'image'},out:{palette:'palette'},params:[]},
  'io.output': {title:'输出 · 结果',in:{result:'any'},out:{},params:[]}
});
const bad=message=>{throw Object.assign(new Error(message),{status:400});};
const descriptor=n=>Object.hasOwn(ALPHA_PUBLISH_NODES,n.defId)?ALPHA_PUBLISH_NODES[n.defId]:null;

export function alphaPublishScope(graph,{scope='all',selectedId}={}) {
  if(!graph||!Array.isArray(graph.nodes)||!graph.nodes.length||!Array.isArray(graph.edges))bad('画布中还没有可交接的功能。');
  // Copy graph structure only. Runtime results/media can be very large and are never exported.
  const copyNodes=nodes=>nodes.map(n=>({id:n.id,defId:n.defId,params:n.params}));
  const copyEdges=edges=>edges.map(e=>({from:e.from,fromPort:e.fromPort,to:e.to,toPort:e.toPort}));
  if(scope==='all')return {nodes:copyNodes(graph.nodes),edges:copyEdges(graph.edges)};
  if(!['connected','selected'].includes(scope))bad('发布范围无效。');
  if(!graph.nodes.some(n=>n.id===selectedId))bad('请先选择功能链中的一个节点。');
  const ids=new Set([selectedId]);
  if(scope==='connected'){
    let changed=true;
    while(changed){changed=false;for(const e of graph.edges)if(ids.has(e.from)||ids.has(e.to)){
      for(const id of [e.from,e.to])if(!ids.has(id)){ids.add(id);changed=true;}
    }}
  }
  return {nodes:copyNodes(graph.nodes.filter(n=>ids.has(n.id))),edges:copyEdges(graph.edges.filter(e=>ids.has(e.from)&&ids.has(e.to)))};
}

function defaultParams(node){
  const p=node.params||{},out={};
  if(node.defId==='prompt.creative')out.designMode=p.designMode==='logo'?'logo':'general';
  if(node.defId==='design.presentation'){
    const count=Number(p.pageCount);out.pageCount=Number.isInteger(count)&&count>=2&&count<=30?count:10;
  }
  return out;
}

export function compileAlphaPublish({graph,name='我的在线功能',project,scope='all',selectedId,requirements=''}={}){
  if(typeof name!=='string'||!name.trim()||name.length>100)bad('请填写 1–100 字的功能名称。');
  if(typeof requirements!=='string'||requirements.length>4000)bad('页面要求最多 4000 字。');
  if(!project||!/^\d+$/.test(String(project.id)))bad('请先选择 Alpha 项目。');
  const selected=alphaPublishScope(graph,{scope,selectedId});
  const ids=new Map();
  for(const node of selected.nodes){
    if(typeof node.id!=='string'||!node.id||ids.has(node.id))bad('画布存在重复或无效的节点。');
    const def=descriptor(node);
    if(!def)bad(`“${node.defId}”尚未接入 Alpha 前端交接。当前支持需求文字、参考图片、提示词优化、PPT 样式探索、风格自拟、五色色板、整套生成和结果输出。`);
    ids.set(node.id,node);
  }
  const edges=[],occupied=new Set(),indegree=new Map([...ids.keys()].map(id=>[id,0]));
  for(const edge of selected.edges){
    const a=ids.get(edge.from),b=ids.get(edge.to);
    if(!a||!b)bad('画布连线指向了不存在的节点。');
    const out=descriptor(a).out[edge.fromPort],input=descriptor(b).in[edge.toPort];
    if(!out||!input||(input!=='any'&&input!==out))bad('画布连线的端口不存在或类型不匹配。');
    const key=`${edge.to}:${edge.toPort}`;
    if(occupied.has(key)&&!descriptor(b).multi?.includes(edge.toPort))bad('同一输入端口存在多条连线。');
    occupied.add(key);indegree.set(edge.to,indegree.get(edge.to)+1);
    edges.push({from:edge.from,fromPort:edge.fromPort,to:edge.to,toPort:edge.toPort});
  }
  const queue=selected.nodes.filter(n=>!indegree.get(n.id)).map(n=>n.id),order=[];
  while(queue.length){const id=queue.shift();order.push(id);for(const e of edges.filter(e=>e.from===id)){
    indegree.set(e.to,indegree.get(e.to)-1);if(!indegree.get(e.to))queue.push(e.to);
  }}
  if(order.length!==ids.size)bad('画布存在循环连线，请先调整后再交接。');
  const workflows=[],byRole=new Map();
  const nodes=order.map((id,index)=>{
    const node=ids.get(id),def=descriptor(node),ref=`N${index+1}`;
    let workflow=null;
    if(def.role){
      const workflowId=String(project.workflows?.[def.role]||'');
      if(!/^\d+$/.test(workflowId))bad(`当前项目尚未配置“${def.title}”对应的 Alpha 工作流。`);
      workflow={id:workflowId,url:`https://ai.insea.io/workflows/${workflowId}`};
      if(!byRole.has(def.role)){const item={role:def.role,title:def.title,...workflow};byRole.set(def.role,item);workflows.push(item);}
    }
    return {id,ref,defId:node.defId,title:def.title,execution:workflow?'alpha-workflow':'browser',...(workflow?{workflow}:{}),
      inputs:Object.entries(def.in).map(([name,type])=>({name,type,multiple:!!def.multi?.includes(name)})),
      outputs:Object.entries(def.out).map(([name,type])=>({name,type})),params:defaultParams(node)};
  });
  if(!workflows.length)bad('请在交接范围中包含至少一个 Alpha 功能节点。');
  const selections=edges.filter(e=>e.toPort==='style'&&ids.get(e.to)?.defId==='design.presentation').map(e=>({
    afterNode:e.from,beforeNode:e.to,type:'select-style',policy:'user-selects-then-explicitly-starts-next-step'
  }));
  const resourceKeys=[];
  if(nodes.some(n=>['design.slideStyle','design.slideStyleAuto'].includes(n.defId)))resourceKeys.push('slideSkeletons','slideDocument');
  if(nodes.some(n=>n.defId==='design.slideStyle'))resourceKeys.push('styleLibrary');
  if(nodes.some(n=>n.defId==='design.presentation'))resourceKeys.push('keyLayouts','slideDocument');
  if(nodes.some(n=>n.defId==='design.palette'))resourceKeys.push('palette');
  const projectId=String(project.id);
  return {schemaVersion:'sea-alpha-frontend/2',name:name.trim(),requirements:requirements.trim(),project:{id:projectId,name:project.name||projectId,
    url:`https://ai.insea.io/projects/${projectId}`,assistantUrl:`https://ai.insea.io/projects/${projectId}/workflows?buff=true`},
    dataPolicy:'framework-only',nodes,edges,order,workflows,selections,resourceKeys:[...new Set(resourceKeys)],
    versionPolicy:'latest-published-on-each-new-run',runtimeContentIncluded:false,generatedResultsIncluded:false};
}

export function alphaPublishTask(manifest){
  const m=manifest,byId=new Map(m.nodes.map(n=>[n.id,n]));
  const label=id=>{const n=byId.get(id);return `${n.ref}「${n.title}」`;};
  const lines=[`请在 Alpha 项目 ${m.project.name}（${m.project.id}）搭建并上线“${m.name}”的前端。`,
    `项目：${m.project.url}`,'','先读取以下 Alpha 链接，核对各工作流最新已发布版本的开始输入、结束输出和文件接口；链接是接口定义的一手来源：',
    ...m.workflows.map(w=>`- ${w.title}：${w.url}`),'',
    '请通过文件工具读取用户上传的 alpha-frontend-framework.json。该文件只包含功能框架：manifest 定义节点、端口、连线及运行设置，recipes 说明编排规则，resourceDependencies 声明静态依赖，不包含文件正文。只实现列出的节点和连线，不要求用户重新描述节点。不要把整份文件展开到聊天窗口。',
    '','节点与执行归属：',...m.nodes.map(n=>`- ${n.ref}「${n.title}」：${n.workflow?n.workflow.url:'浏览器本地输入、计算或展示，无独立 Alpha 工作流。'}`),
    '','按以下端口传递数据（分支都必须保留）：',...m.edges.map(e=>`- ${label(e.from)}.${e.fromPort} → ${label(e.to)}.${e.toPort}`)];
  const fanouts=m.nodes.map(n=>({n,targets:m.edges.filter(e=>e.from===n.id)})).filter(x=>x.targets.length>1);
  if(fanouts.length)lines.push('','共享结果：',...fanouts.map(({n,targets})=>`- ${label(n.id)}的同一次输出供 ${targets.map(e=>label(e.to)).join('、')} 使用，不要在每个分支重复运行上游。`));
  const settings=m.nodes.filter(n=>n.defId==='design.presentation'||n.defId==='prompt.creative');
  if(settings.length)lines.push('','画布配置：',...settings.map(n=>`- ${label(n.id)}：${n.defId==='design.presentation'?`默认 ${n.params.pageCount} 页`:`设计模式 ${n.params.designMode}`}。其余配置见本 JSON 的 manifest.nodes[].params。`));
  if(m.selections.length)lines.push('','人工选择步骤：',...m.selections.map(s=>`- ${label(s.afterNode)}返回方向后先展示候选与关键页预览，让用户明确选用。选用后由用户主动点击运行${label(s.beforeNode)}；不要自动挑第一项继续付费生成。`));
  lines.push('','实现要求（涉及某种节点的规则仅在本图含该节点时适用）：',
    '- 按连线取值，连线输入优先于节点内默认值；没有连线的输入转成页面表单。需求文字、图片等输入节点本身不调用模型。',
    '- 提示词优化的 prompt 对应 Alpha 输出 m1_prompt；将同一输出原样传给所有相连的 brief，不再额外改写、漏传或重复优化。',
    '- 引用图只能沿实际 refs/image 连线传递，不能因为节点共享文字就自动共享图像。每个目标工作流分别上传文件，不假定跨工作流文件引用通用。',
    '- 本框架没有导出原始需求、参考图、已生成内容、候选、历史或缓存。把这些值设计成网站运行时输入或输出，初始表单不填入画布旧数据。',
    '- 使用 Alpha 用户登录态与 Web App 接口（webapp=true），不嵌入 token，不连接用户电脑上的 localhost 服务。每次新运行读取最新已发布版本，不能运行 dev 或固定旧版本。',
    '- 使用流式事件显示真实状态，保留任务/运行记录并支持恢复；断流先查询原任务，不能自动重复提交付费生成。普通用户只需页面和工作流运行权限，不应被要求具备管理工作流的权限。',
    '- 工作流内部管理或加载的资源沿用线上来源。本框架只声明静态依赖，未携带骨架、风格库、图片或文件正文；如接口要求前端传入资源，从项目已有实现或配置取得，缺少来源时明确报告，不用虚构内容代替。',
    '- 把选中风格的 DESIGN.md、theme_css、page_notes、示范页和封面图片继续传到整套节点。整套 Alpha 入参的映射、data-page/data-kind 转换、素材顺序与离线HTML组装见 recipes。',
    '- 预览和下载必须绑定真实封面、Logo和内容图片；不要返回缺少图片变量的空白模板。提供最终页、审查意见及初稿对比，下载自包含 HTML。',
    '- 将生成的页面放进隔离预览，不授予页面脚本或同源权限。生成内容保留人工复核提示，不增加内容过滤或自动删改用户文字。',
    '- 使用现有工作流，不改动其提示词、模型、结构或已发布版本。不要自动运行付费工作流做测试；构建与夹具检查可以自行完成，真实联调由用户发起。',
    '- 网站沿用项目已有的访问范围和 Alpha 登录；检查网站、各工作流 Web App 是否启用，报告实际发布状态与访问链接，不能把构建上传当成已经上线。');
  if(m.requirements)lines.push('','页面要求：',m.requirements);
  lines.push('','请直接完成前端搭建与构建检查，并说明可预览地址、正式访问地址及仍需处理的事项。');
  return lines.join('\n');
}

export function alphaPublishLaunchText(manifest){
  return [
    '请读取我上传的 alpha-frontend-framework.json，在下方 Alpha 项目搭建并上线对应的前端功能。',
    `项目：${manifest.project.url}`,
    `功能：${manifest.name}`,
    '先读取这些工作流链接，核对最新已发布接口：',
    ...manifest.workflows.map(w=>`- ${w.title}：${w.url}`),
    '节点、端口、连线和交互规则以文件中的 task、manifest、recipes 为准。文件只描述框架，不包含参考图、需求正文、生成结果或资源文件正文；运行时内容由网站用户输入或沿用线上来源。请通过文件工具解析 JSON，不要把全文展开到聊天窗口。'
  ].join('\n');
}
