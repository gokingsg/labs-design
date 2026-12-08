import {executionEdges, assertNodeEnabled} from './bypass.js';
import {projectFetch,selectedProject} from './projectSelection.js';
import {prepareOnce} from './referenceJobs.js';
import { ALPHA_API } from './alphaClient.js';

export async function loadIllustrations() {
  const response=await projectFetch(ALPHA_API+'/api/illustrations');
  const result=await response.json();if(!response.ok||!result.ok)throw new Error(result.error||'无法读取人物库，请更新后台。');
  return result;
}
export function referenceSignature(params, brief='') {
  return JSON.stringify({projectId:selectedProject(),referenceSource:params.referenceMode==='auto'?'sample-poseboard-v1':'sample-v1',selectionMode:params.selectionMode||'single',characterIds:params.characterIds||[],randomCount:params.randomCount||1,referenceMode:params.referenceMode||'sheet',action:params.action||'',view:params.view||'',brief:params.brief||brief});
}
function sceneFor(rf,node,fallback) {
  const edge=executionEdges(rf.getNodes(), rf.getEdges()).find(e=>e.target===node.id&&e.targetHandle==='brief');
  const source=rf.getNodes().find(n=>n.id===edge?.source);
  return [source?.data.params?.value,node.data.params?.brief].filter(v=>typeof v==='string'&&v.trim()).join('\n\n') || String(fallback||'');
}
export function runCharacterReference(rf,id,options={}) {
 assertNodeEnabled(rf, id);
  const n=rf.getNodes().find(n=>n.id===id);
  const key=n?referenceSignature({...n.data.params,brief:sceneFor(rf,n,options.brief)}):'';
  return prepareOnce(rf,id,key,()=>prepareCharacterReference(rf,id,options));
}
async function prepareCharacterReference(rf,id,{brief='',force=false}={}) {
  const node=rf.getNodes().find(n=>n.id===id);if(!node)throw new Error('人物节点不存在。');
  const params=node.data.params||{};const scene=sceneFor(rf,node,brief);
  const signature=referenceSignature({...params,brief:scene});
  if(!force&&params.referenceResult?.signature===signature)return params.referenceResult;
  rf.updateNodeData(id,{status:'running',output:null});
  try {
    const response=await projectFetch(ALPHA_API+'/api/illustrations/select',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({...params,referenceResult:undefined,value:undefined,brief:scene})});
    const result=await response.json();if(!response.ok||!result.ok)throw new Error(result.error||'人物参考选择失败。');
    const current=rf.getNodes().find(n=>n.id===id);if(!current)throw new Error('人物节点已移除。');
    if(referenceSignature({...current.data.params,brief:sceneFor(rf,current,brief)})!==signature)throw new Error('人物设置已更改，请重新生成参考。');
    const referenceResult={...result,signature,referenceContext:{brief:scene,selectionReason:result.reason}};
    rf.updateNodeData(id,{status:'done',params:{...current.data.params,referenceResult},output:{ok:true,status:'done',data:{portType:'image',value:{illustrationAssets:result.assets,referenceContext:referenceResult.referenceContext}},notes:result.reason}});
    return referenceResult;
  } catch(error) {
    rf.updateNodeData(id,{status:'error',output:{ok:false,status:'error',notes:error.message}});throw error;
  }
}
// Follow only reference relays, never silently consume outputs from unexecuted design modules.
export async function gatherReferenceInputs(rf,targetId,brief='') {
  const images=[],illustrationIds=[],seen=new Set();
  async function visit(id) {
    if(seen.has(id))return;seen.add(id);
    const node=rf.getNodes().find(n=>n.id===id);if(!node)return;
    const p=node.data.params||{};
    if(node.data.defId==='io.character') {
      const result=await runCharacterReference(rf,id,{brief});illustrationIds.push(...result.assets.map(a=>a.id));return;
    }
    if(node.data.defId==='io.image') {
      images.push(...(Array.isArray(p.images)?p.images:typeof p.value==='string'&&p.value.startsWith('data:')?[p.value]:[]));
      for(const e of executionEdges(rf.getNodes(), rf.getEdges()).filter(e=>e.target===id&&e.targetHandle==='image'))await visit(e.source);
    }
  }
  for(const edge of executionEdges(rf.getNodes(), rf.getEdges()).filter(e=>e.target===targetId&&e.targetHandle==='refs'))await visit(edge.source);
  const uniqueIds=[...new Set(illustrationIds)];
  if(images.length+uniqueIds.length>6)throw new Error('参考图合计最多 6 张，请减少人物或其他参考图。');
  return {images,illustrationIds:uniqueIds};
}
export function visibleCharacterAssets(nodes,edges,id,seen=new Set()) {
 edges = executionEdges(nodes, edges);
  if(seen.has(id))return [];seen.add(id);
  const node=nodes.find(n=>n.id===id);if(!node||node.data.bypass||node.data.unavailable)return [];
  if(node.data.defId==='io.character')return node.data.params?.referenceResult?.assets||[];
  if(node.data.defId!=='io.image')return [];
  return edges.filter(e=>e.target===id&&e.targetHandle==='image').flatMap(e=>visibleCharacterAssets(nodes,edges,e.source,seen));
}

// A character reference carries the current upstream brief as well as its pixels.
export function characterInputs(nodes, edges, targetId) {
 edges = executionEdges(nodes, edges);
  const found=[],seen=new Set();
  function visit(id){
    if(seen.has(id))return;seen.add(id);
    const n=nodes.find(n=>n.id===id);if(!n)return;
    if(n.data.defId==='io.character'){
      const p=n.data.params||{};
      const e=edges.find(e=>e.target===id&&e.targetHandle==='brief');
      const wired=nodes.find(n=>n.id===e?.source)?.data.params?.value;
      found.push({nodeId:id,brief:[wired,p.brief].filter(v=>typeof v==='string'&&v.trim()).join('\n\n'),result:p.referenceResult});return;
    }
    if(n.data.defId==='io.image')edges.filter(e=>e.target===id&&e.targetHandle==='image').forEach(e=>visit(e.source));
  }
  edges.filter(e=>e.target===targetId&&e.targetHandle==='image').forEach(e=>visit(e.source));
  return found;
}
export async function prepareCharacterInputs(rf,targetId) {
  const sources=characterInputs(rf.getNodes(),rf.getEdges(),targetId);
  const assets=[],reasons=[];
  for(const source of sources){
    const result=await runCharacterReference(rf,source.nodeId);
    assets.push(...result.assets);if(result.reason)reasons.push(result.reason);
  }
  const unique=[...new Map(assets.map(a=>[a.id,a])).values()];
  if(unique.length>6)throw new Error('人物参考最多 6 张。');
  return {illustrationIds:unique.map(a=>a.id),referenceContext:{brief:[...new Set(sources.map(s=>s.brief).filter(Boolean))].join('\n\n'),selectionReason:reasons.join('\n')}};
}
