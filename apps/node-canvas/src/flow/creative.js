import {executionEdges, assertNodeEnabled} from './bypass.js';
import {projectFetch,selectedProject} from './projectSelection.js';
import {creativeReferences,creativeSignature} from './creativeReferences.js';
import {ALPHA_API} from './alphaClient.js';
import {prepareOnce} from './referenceJobs.js';
import {normalizeDesignMode,creativeContract,matchesCreativeHistory} from '../../shared/creative.js';
export const CREATIVE_ID='prompt.creative';
export function creativeBrief(nodes,edges,node) {
 edges = executionEdges(nodes, edges);
 const incoming=edges.filter(e=>e.target===node.id&&e.targetHandle==='brief');
 if(incoming.length>1)throw Error('创意节点只能接入一份原始需求。');
 if(incoming.length){const source=nodes.find(n=>n.id===incoming[0].source);if(source?.data.defId!=='io.brief')throw Error('请将 Brief 文本接入创意节点。');return String(source.data.params?.value||'');}
 return String(node.data.params?.brief||'');
}
export function runCreative(rf,id,{force=false}={}) {
 assertNodeEnabled(rf, id);
 const node=rf.getNodes().find(n=>n.id===id);
 if(!node)return Promise.reject(Error('创意节点不存在。'));
 const brief=creativeBrief(rf.getNodes(),rf.getEdges(),node),p=node.data.params||{};
 const refs=creativeReferences(rf.getNodes(),rf.getEdges(),node);
 const mode=normalizeDesignMode(p.designMode),projectId=selectedProject();
 const signature=creativeSignature(brief,p,refs);
 const matchesCurrent=current=>{
  if(!current)return false;
  try{return creativeSignature(creativeBrief(rf.getNodes(),rf.getEdges(),current),current.data.params||{},creativeReferences(rf.getNodes(),rf.getEdges(),current))===signature;}catch{return false;}
 };
 return prepareOnce(rf,id,signature,async()=>{
  const latest=rf.getNodes().find(n=>n.id===id);
  if(!matchesCurrent(latest))throw Error('需求已改变，请重新探索创意。');
   if(!force&&latest?.data.params?.creativeResult?.signature===signature)return latest.data.params.creativeResult;
  if(!brief.trim()||brief.length>2800)throw Error('请连接或填写 1–2800 字符的原始需求。');
  if(!matchesCurrent(latest))throw Error('需求已改变，请重新探索创意。');
   const runKey=crypto.randomUUID();
   rf.updateNodeData(id,{status:'running',output:null,creativeRun:runKey});
  try {
   const history=(latest?.data.params?.creativeHistory||[]).filter(h=>matchesCreativeHistory(h,{mode,projectId,brief,references:refs.key})).slice(-10);
   const response=await projectFetch(ALPHA_API+'/api/creative/run',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({brief,design_mode:mode,images:refs.images,sources:refs.sources,variation_key:p.variationKey||'',recent_history:history.map(h=>h.memory).join('\n')})});
   const result=await response.json();if(!response.ok||!result.ok)throw Error(result.error||'创意生成失败');
   const current=rf.getNodes().find(n=>n.id===id);
   if(current?.data.creativeRun!==runKey||!matchesCurrent(current))throw Error('需求已改变，请重新探索创意。');
   const creativeResult={...result,signature};
   rf.updateNodeData(id,{status:'done',params:{...current.data.params,creativeResult,creativeHistory:[...(current.data.params?.creativeHistory||[]).filter(h=>!matchesCreativeHistory(h,{mode,projectId,brief,references:refs.key})).slice(-90),...history,{contract:creativeContract(mode),designMode:mode,projectId,brief,references:refs.key,memory:result.concept_memory}].slice(-100)},output:{ok:true,status:'done',data:{portType:'text',value:result.m1_prompt},notes:result.creative_directive}});
   return creativeResult;
  }catch(e){
    const current=rf.getNodes().find(n=>n.id===id);
    if(current?.data.creativeRun===runKey&&matchesCurrent(current))rf.updateNodeData(id,{status:'error',output:{ok:false,status:'error',notes:e.message}});
    else if(current?.data.creativeRun===runKey&&current.data.status==='running')rf.updateNodeData(id,{status:'idle',output:null});
    throw e;
   }
 });
}
export async function prepareM1Brief(rf,id) {
 const edges=executionEdges(rf.getNodes(), rf.getEdges()).filter(e=>e.target===id&&e.targetHandle==='brief');
 if(edges.length!==1)throw Error('请为 M1 接入一份需求。');
 const source=rf.getNodes().find(n=>n.id===edges[0].source);
 if(source?.data.defId===CREATIVE_ID)return (await runCreative(rf,source.id)).m1_prompt;
 const value=source?.data.params?.value;
 if(typeof value!=='string'||!value.trim())throw Error('请填写原始需求。');
 return value;
}
