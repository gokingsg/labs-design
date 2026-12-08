import {VECTORIZE_ID} from '../shared/vectorize.js';
import {normalizeDesignMode,creativeContract} from '../shared/creative.js';
import {SEPARATION_ID,separationPortValue,DEFAULT_FOREGROUND} from '../shared/separation.js';
import {FUSION_ID} from '../shared/fusion.js';
import { FINAL_POLISH_ID, FINAL_POLISH_PROMPT, isRefinement } from '../shared/refinement.js';
import { mkdirSync, existsSync, readFileSync, writeFileSync, renameSync } from 'node:fs';
import { join } from 'node:path';
import { randomUUID } from 'node:crypto';

const ports = {
  [VECTORIZE_ID]:{in:{image:'image'},out:{image:'image'}},
  [SEPARATION_ID]: {in:{image:'image'},out:{foreground:'image',background:'image'}},
  [FUSION_ID]: {in:{background:'image',foreground:'image'},out:{image:'image'}},
  'prompt.creative': {in:{brief:'text',refs:'image'},out:{prompt:'text'}},
  [FINAL_POLISH_ID]: { in: {image:'image',style:'config'}, out:{image:'image'} },
  'io.brief': { in: {}, out: { text: 'text' } },
  'io.image': { in: {image:'image'}, out: { image: 'image' } },
  'io.style': {in:{brief:'text'},out:{style:'config'}},
  'io.character': {in:{brief:'text'},out:{image:'image'}},
  'io.output': { in: { result: 'any' }, out: {} },
  M1: { in: { brief: 'text', refs: 'image', style:'config' }, out: { candidates: 'image' } },
  M2: { in: { image: 'image', instruction: 'text', style:'config' }, out: { image: 'image' } }
};
const bad = message => { throw Object.assign(new Error(message), { status: 400 }); };
const copy = x => structuredClone(x);
export function compileGraph(graph) {
  if (!graph || !Array.isArray(graph.nodes) || !graph.nodes.length || graph.nodes.length > 30 || !Array.isArray(graph.edges)) bad('工作流需要 1–30 个节点及连线。');
  const nodes = graph.nodes.map(n => ({ id: n.id, defId: n.defId, params: n.defId===FINAL_POLISH_ID ? {...n.params,instruction:FINAL_POLISH_PROMPT} : n.params || {} }));
  const ids = new Set();
  for (const n of nodes) {
    if (!/^[\w-]+$/.test(n.id) || ids.has(n.id)) bad('节点 ID 无效或重复。');
    ids.add(n.id);
    if(n.defId==='prompt.creative')normalizeDesignMode(n.params.designMode);
    if (!ports[n.defId]) bad(`${n.defId} 尚未接通真实执行，不能发布。当前支持 M1、M2、PNG 转 SVG、前景背景分离、前景背景融合、终稿细节强化与输入 / 输出节点。`);
  }
  if (!nodes.some(n => (n.defId==='M1'||n.defId===VECTORIZE_ID||n.defId===FUSION_ID||n.defId===SEPARATION_ID||isRefinement(n.defId)))) bad('请包含生成、精修或前景背景融合模块。');
  const edges = graph.edges.map(e => ({ from: e.from, fromPort: e.fromPort, to: e.to, toPort: e.toPort }));
  const occupied = new Set();
  for (const e of edges) {
    const a = nodes.find(n => n.id === e.from), b = nodes.find(n => n.id === e.to);
    const out = a && ports[a.defId].out[e.fromPort], input = b && ports[b.defId].in[e.toPort];
    if (!out || !input || (input !== 'any' && out !== input)) bad('连线端口不存在或类型不匹配。');
    const key = `${e.to}:${e.toPort}`;
    if (occupied.has(key)) bad('发布版每个输入端口只支持一条连线。');
    occupied.add(key);
  }
  const order = [];
  while (order.length < nodes.length) {
    const next = nodes.find(n => !order.includes(n.id) && edges.filter(e => e.to === n.id).every(e => order.includes(e.from)));
    if (!next) bad('工作流存在循环连线。');
    order.push(next.id);
  }
  const terminals=nodes.filter(n=>!edges.some(e=>e.from===n.id));
  if(terminals.length!==1 || !['M1','M2',FUSION_ID,SEPARATION_ID,VECTORIZE_ID,FINAL_POLISH_ID,'io.output'].includes(terminals[0].defId)) bad('发布版需要一个最终结果；请连接或移除未使用的节点。');
  if(terminals[0].defId==='io.output') {
    const e=edges.find(e=>e.to===terminals[0].id);
    const source=nodes.find(n=>n.id===e?.from);
    if(!source || ports[source.defId].out[e.fromPort]!=='image') bad('最终输出必须连接图像结果。');
  }
  const fields = [];
  const hasCharacterSource=(id,seen=new Set())=>{
    if(seen.has(id))return false;seen.add(id);
    const n=nodes.find(n=>n.id===id);
    if(n?.defId==='io.character')return true;
    if(n?.defId!=='io.image')return false;
    return edges.filter(e=>e.to===id&&e.toPort==='image').some(e=>hasCharacterSource(e.from,seen));
  };
  const add = (key, label, type, required = true, value) => fields.push({ key, label, type, required, ...(value !== undefined ? { default: value } : {}) });
  for (const n of nodes) {
    if (n.defId === 'io.brief') add(n.id, edges.some(e=>e.from===n.id&&e.toPort==='instruction') ? '修改说明' : '活动需求', 'text', true, n.params.value || '');
    if (n.defId === 'io.image' && !occupied.has(`${n.id}:image`)) add(n.id, '参考图片', 'image');
    if(n.defId===SEPARATION_ID)add(`${n.id}.subjects`,'前景元素','text',false,n.params.subjects||DEFAULT_FOREGROUND);
    if(n.defId===FUSION_ID)add(`${n.id}.instruction`,'融合要求','text',false,n.params.instruction||'');
    for (const [port, type] of Object.entries(ports[n.defId].in)) {
      if (occupied.has(`${n.id}:${port}`)) continue;
      if(n.defId==='io.image')continue;
      if(port==='style')continue;
      if(n.defId==='prompt.creative'){if(port==='brief')add(`${n.id}.brief`,'创意原始需求','text',true,n.params.brief||'');else add(`${n.id}.refs`,'创意参考图片','image',false);continue;}
      if(n.defId==='io.style'){if(!n.params.brief)add(`${n.id}.brief`,'风格场景描述','text',false,'');continue;}
      if(n.defId==='io.character'){if(!n.params.brief)add(`${n.id}.brief`,'人物场景描述','text',false,'');continue;}
      if (n.defId === 'io.output') bad('结果输出节点必须连接上游。');
      const key = `${n.id}.${port}`;
      if(n.defId===VECTORIZE_ID){add(key,'PNG 原图',type,true,n.params.image||undefined);continue;}
      if(n.defId===SEPARATION_ID){add(key,'原图',type,true,n.params.image||undefined);continue;}
      if(n.defId===FUSION_ID){add(key,port==='background'?'背景图':'前景图',type,true,n.params[port]||undefined);continue;}
      const label = {brief:'活动需求',refs:'参考图片',image:'需要修改的图片',instruction:'修改说明'}[port];
      const characterCreative=n.defId==='M2'&&n.params.referenceBehavior!=='refine'&&(edges.some(e=>e.to===n.id&&e.toPort==='style')||edges.filter(e=>e.to===n.id&&e.toPort==='image').some(e=>hasCharacterSource(e.from)));
      add(key, label, type, port !== 'refs'&&!(['instruction','image'].includes(port)&&characterCreative), port === 'instruction' ? n.params.instruction || '' : undefined);
    }
  }
  return { nodes, edges, order, fields, output: { type: 'image_candidates', reviewRequired: true } };
}
function validateInputs(def, inputs) {
  if (!inputs || typeof inputs !== 'object' || Array.isArray(inputs)) bad('inputs 必须是对象。');
  const result = {};
  for (const f of def.fields) {
    const v = inputs[f.key] ?? f.default;
    if (v === undefined || v === null || v === '') { if (f.required) bad(`请填写${f.label}。`); continue; }
    if (f.type === 'text' && (typeof v !== 'string' || !v.trim() || v.length > (f.key.endsWith('.instruction') ? 2000 : 4000))) bad(`${f.label}长度或格式不正确。`);
    if (f.type === 'image' && !(typeof v === 'string' && /^data:image\//.test(v)) && !(v && typeof v === 'object' && !Array.isArray(v) && (typeof v.fileId === 'string' || typeof v.assetId === 'string' || (typeof v.historyId === 'string' && typeof v.file === 'string')))) bad(`${f.label}需要上传图片或提供素材引用。`);
    result[f.key] = v;
  }
  return result;
}
export function createWorkflowService({ directory, generate, refine, fuse, separate, vectorize, selectIllustrations, selectStyle, creative, getProjectId=()=> '4076', runInProject=(_id,work)=>work() }) {
  mkdirSync(directory, { recursive: true });
  const path = join(directory, 'workflows.json');
  const state = existsSync(path) ? JSON.parse(readFileSync(path, 'utf8')) : { workflows: {}, jobs: {} };
  state.creativeHistory ||= {};
  const save = () => { writeFileSync(path + '.tmp', JSON.stringify(state)); renameSync(path + '.tmp', path); };
  for (const job of Object.values(state.jobs)) if (['queued','running'].includes(job.status)) Object.assign(job, {status:'failed',error:'后台重启中断了任务，请重新提交。',finishedAt:new Date().toISOString()});
  for (const [id, name, defId] of [['visual-generate','生成主视觉方案','M1'],['visual-refine','修改主视觉','M2'],['visual-fusion','前景背景融合',FUSION_ID],['visual-separate','前景背景分离',SEPARATION_ID],['visual-vectorize','PNG 转 SVG',VECTORIZE_ID]]) {
    if (!state.workflows[id]) {
      const graph = { nodes:[{id:'main',defId,params:{}}],edges:[] };
      state.workflows[id] = {id,name,draft:graph,versions:[{version:1, publishedAt:new Date().toISOString(), definition:compileGraph(graph)}]};
    }
  }
  save();
  const workflow = id => { const w = Object.hasOwn(state.workflows,id) ? state.workflows[id] : null; if (!w) throw Object.assign(new Error('工作流不存在。'),{status:404}); return w; };
  const publicJob = j => { const {inputs, ...result} = j; return copy(result); };
  let busy = false;
  async function pump() {
    if (busy) return;
    const j = Object.values(state.jobs).find(j => j.status === 'queued'); if (!j) return;
    busy = true;
    const def = workflow(j.workflowId).versions.find(v => v.version === j.version).definition;
    try {
      await runInProject(j.projectId||'4076',async()=>{
      j.status='running'; j.startedAt=new Date().toISOString();save();
      const values=Object.create(null),briefOrigins=Object.create(null);
      const input = (n, port) => { const e=def.edges.find(e=>e.to===n.id && e.toPort===port);return e ? separationPortValue(values[e.from],e.fromPort) : j.inputs[`${n.id}.${port}`]; };
      const imageInput=(n,port)=>{
        const value=input(n,port);
        if(!value?.candidates)return value;
        const edge=def.edges.find(e=>e.to===n.id&&e.toPort===port);
        const owner=def.nodes.find(n=>n.id===edge?.from);
        const index=owner?.defId===SEPARATION_ID?0:Number.isInteger(owner?.params.selectedCand)?owner.params.selectedCand:0;
        const c=value.candidates[index];if(!c)bad('所选候选图不存在。');
        return {fileId:c.id,workflowId:c.workflowId,historyId:c.historyId,file:c.file,...(c.provenance?{provenance:c.provenance}:{})};
      };
      for (const id of def.order) {
        const n=def.nodes.find(n=>n.id===id);j.currentNode=id;save();
        if (n.defId === 'io.brief') values[id]=j.inputs[id];
        if (n.defId === 'io.image') values[id]=input(n,'image')||j.inputs[id];
        if (n.defId === 'io.character') {
          if(!selectIllustrations)bad('人物参考服务尚未接通。');
          const brief=[input(n,'brief'),n.params.brief].filter(v=>typeof v==='string'&&v.trim()).join('\n\n');
          const r=await selectIllustrations({...n.params,brief});
          values[id]={illustrationIds:r.assets.map(a=>a.id),referenceContext:{brief,selectionReason:r.reason}};
        }
        if(n.defId==='prompt.creative') {
          if(!creative)bad('创意服务尚未接通。');
          const design_mode=normalizeDesignMode(n.params.designMode);
           const brief=input(n,'brief'), key=creativeContract(design_mode)+':'+(j.projectId||'4076')+':'+j.workflowId+':'+n.id;
          const ref=imageInput(n,'refs'), images=[...(n.params.images||[])],sources=[];
          if(typeof ref==='string')images.push(ref);
          else if(ref?.illustrationIds)sources.push(...ref.illustrationIds.map(assetId=>({assetId})));
          else if(ref)sources.push(ref);
          const referenceIdentity=JSON.stringify({images,sources});
          const history=(state.creativeHistory[key]||[]).filter(h=>h.brief===brief&&h.references===referenceIdentity).slice(-10);
          const r=await creative({brief,design_mode,images,sources,variation_key:n.params.variationKey||'',recent_history:history.map(h=>h.memory).join('\n')});
          values[id]=r.m1_prompt;briefOrigins[id]=brief;
          state.creativeHistory[key]=[...history,{brief,references:referenceIdentity,memory:r.concept_memory}].slice(-10);
        }
        if(n.defId==='io.style')values[id]={...n.params,brief:[input(n,'brief'),n.params.brief].filter(v=>typeof v==='string'&&v.trim()).join('\n\n')};
        const prepareStyle=async(brief,budget)=>{const p=input(n,'style');if(!p)return undefined;if(!selectStyle)bad('风格服务尚未接通。');const r=await selectStyle({...p,brief:[...new Set([p.brief,brief].filter(Boolean).flatMap(v=>v.split(/\n\s*\n/)))].join('\n\n'),budget:Math.max(0,budget)});return {styleId:r.styleId,elementIds:r.elementIds,brief:r.brief,reason:r.reason};};
        if (n.defId === 'M1') {
          const refs=imageInput(n,'refs');
          const style=await prepareStyle(input(n,'brief'),6-(refs?.illustrationIds?.length||(refs?1:0)));
          const r=await generate({style,brief:input(n,'brief'),originalBrief:briefOrigins[def.edges.find(e=>e.to===n.id&&e.toPort==='brief')?.from]||input(n,'brief'),images:typeof refs==='string'?[refs]:[],illustrationIds:refs?.illustrationIds,source:typeof refs==='object'&&!refs?.illustrationIds?refs:undefined,count:3});
          values[id]=r;j.result=r;
        }
        if(n.defId===VECTORIZE_ID){
          if(!vectorize)bad('PNG 转 SVG 服务尚未接通。');
          const r=await vectorize({image:imageInput(n,'image')});values[id]={...r,module:VECTORIZE_ID};j.result=values[id];
        }
        if(n.defId===SEPARATION_ID){
          if(!separate)bad('前景背景分离服务尚未接通。');
          const r=await separate({image:imageInput(n,'image'),subjects:j.inputs[`${n.id}.subjects`]||DEFAULT_FOREGROUND});
          values[id]={...r,module:SEPARATION_ID};j.result=values[id];
        }
        if(n.defId===FUSION_ID){
          if(!fuse)bad('图像融合服务尚未接通。');
          const r=await fuse({background:imageInput(n,'background'),foreground:imageInput(n,'foreground'),instruction:j.inputs[`${n.id}.instruction`]||''});
          values[id]=r;j.result=r;
        }
        if (isRefinement(n.defId)) {
          const source=imageInput(n,'image');
          const creative=(source?.illustrationIds||input(n,'style'))&&n.defId==='M2'&&n.params.referenceBehavior!=='refine';
          if(!creative&&source?.illustrationIds?.length>1)bad('保留原图精修只能使用一张底图；多人请使用参考人物创作。');
          const instruction=n.defId===FINAL_POLISH_ID?FINAL_POLISH_PROMPT:input(n,'instruction');
          const style=await prepareStyle([source?.referenceContext?.brief,instruction].filter(Boolean).join('\n\n'),6-(source?.illustrationIds?.length||(source?1:0)));
          const creativeInput={...(source?.illustrationIds?source:source?typeof source==='string'?{image:source}:{source}:{}),style,referenceMode:'character_create',referenceContext:{...source?.referenceContext,brief:[...new Set([source?.referenceContext?.brief,style?.brief].filter(Boolean).flatMap(v=>v.split(/\n\s*\n/)))].join('\n\n')}};
          const r=await refine({instruction,...(style&&!creative?{style,referenceMode:'style_refine'}:{}),...(creative?creativeInput:typeof source==='string'?{image:source}:{source:source?.illustrationIds?{assetId:source.illustrationIds[0]}:source})});
          values[id]=r;j.result=r;
        }
        if (n.defId === 'io.output') {values[id]=input(n,'result');if(values[id]?.candidates)j.result=values[id];}
        j.completedNodes.push(id);save();
      }
      j.status='succeeded';
      });
    } catch(e) {j.status='failed';j.error=e.message;}
    finally {j.finishedAt=new Date().toISOString();save();busy=false;queueMicrotask(pump);}
  }
  return {
    list: () => Object.values(state.workflows).map(w=>({id:w.id,name:w.name,versions:w.versions.map(v=>({version:v.version,publishedAt:v.publishedAt,fields:v.definition.fields,output:v.definition.output}))})),
    get: id => copy(workflow(id)),
    draft: ({id,name,graph}) => {
      if (typeof name !== 'string' || !name.trim() || name.length>100) bad('请输入 1–100 字的功能名称。');
      compileGraph(graph);
      const w=id?workflow(id):{id:randomUUID(),versions:[]};
      w.name=name.trim();w.draft=copy(graph);state.workflows[w.id]=w;save();return copy(w);
    },
    publish: id => { const w=workflow(id); const definition=compileGraph(w.draft);const v={version:w.versions.length+1,publishedAt:new Date().toISOString(),definition};w.versions.push(v);save();return copy(v); },
    submit: (id,{version,inputs,requestId}) => {
      const w=workflow(id), v=w.versions.find(v=>v.version===Number(version));
      if(!v) bad('必须指定已发布的版本号。');
      const checked=validateInputs(v.definition,inputs);
      const projectId=getProjectId();
      if(requestId) {
        const old=Object.values(state.jobs).find(j=>j.workflowId===id && j.requestId===requestId && (j.projectId||'4076')===projectId);
        if(old){if(old.version!==v.version || JSON.stringify(old.inputs)!==JSON.stringify(checked)) bad('同一请求标识不能用于不同输入。');return publicJob(old);}
      }
      if(Object.values(state.jobs).filter(j=>['running','queued'].includes(j.status)).length>=20) bad('任务队列已满，请稍后再试。');
      const j={id:randomUUID(),projectId,workflowId:id,version:v.version,inputs:checked,requestId,status:'queued',createdAt:new Date().toISOString(),completedNodes:[],totalNodes:v.definition.nodes.length};
      state.jobs[j.id]=j;save();queueMicrotask(pump);return publicJob(j);
    },
    jobs: () => Object.values(state.jobs).filter(j=>(j.projectId||'4076')===getProjectId()).map(publicJob).reverse(),
    job: id => {const j=Object.hasOwn(state.jobs,id)?state.jobs[id]:null;if(!j)throw Object.assign(new Error('任务不存在。'),{status:404});return publicJob(j);}
  };
}
