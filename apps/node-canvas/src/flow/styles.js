import {executionEdges, assertNodeEnabled} from './bypass.js';
import {projectFetch,selectedProject} from './projectSelection.js';
import {prepareOnce} from './referenceJobs.js';
import {ALPHA_API} from './alphaClient.js';
export async function loadStyles(){const r=await projectFetch(ALPHA_API+'/api/styles');const j=await r.json();if(!r.ok||!j.ok)throw Error(j.error||'无法读取风格库');return j}
export function styleSource(nodes,edges,id){
 edges = executionEdges(nodes, edges);const es=edges.filter(e=>e.target===id&&e.targetHandle==='style');if(es.length>1)throw Error('每次生成只能接入一个风格节点。');const n=nodes.find(n=>n.id===es[0]?.source);return n?.data.defId==='io.style'?n:null}
export function styleBrief(nodes,edges,node,fallback=''){
 edges = executionEdges(nodes, edges);
 const e=edges.find(e=>e.target===node.id&&e.targetHandle==='brief');
 const wired=nodes.find(n=>n.id===e?.source)?.data.params?.value;
 return [...new Set([wired,node.data.params?.brief,fallback].flatMap(v=>typeof v==='string'?v.split(/\n\s*\n/):[]).filter(v=>typeof v==='string'&&v.trim()))].join('\n\n');
}
export async function runStyleReference(rf,id,{brief='',budget=6,force=false}={}){
 assertNodeEnabled(rf, id);
 const node=rf.getNodes().find(n=>n.id===id);if(!node)throw Error('风格节点不存在。');
 const p=node.data.params||{},scene=styleBrief(rf.getNodes(),rf.getEdges(),node,brief);
 const catalog=await loadStyles();
 const signature=JSON.stringify({projectId:selectedProject(),mode:p.mode||'auto',limit:p.limit||3,elementIds:p.elementIds||[],scene,budget,revision:catalog.revision});
 if(!force&&p.styleResult?.signature===signature)return p.styleResult;
 rf.updateNodeData(id,{status:'running',output:null});
 try{
  const r=await projectFetch(ALPHA_API+'/api/styles/select',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({mode:p.mode||'auto',limit:p.limit||3,elementIds:p.elementIds||[],brief:scene,budget})});
  const j=await r.json();if(!r.ok||!j.ok)throw Error(j.error||'元素检索失败');
  const current=rf.getNodes().find(n=>n.id===id);
  if(!current||JSON.stringify({...current.data.params,styleResult:undefined})!==JSON.stringify({...p,styleResult:undefined})||styleBrief(rf.getNodes(),rf.getEdges(),current,brief)!==scene)throw Error('需求或风格设置已改变，请重新检索。');
  const result={...j,signature};rf.updateNodeData(id,{params:{...current.data.params,styleResult:result},status:'done',output:{ok:true,status:'done',data:{portType:'config',value:result},notes:j.reason}});return result;
 }catch(e){rf.updateNodeData(id,{status:'error',output:{ok:false,notes:e.message}});throw e}
}
export async function prepareStyleInput(rf,targetId,brief='',budget=6){const n=styleSource(rf.getNodes(),rf.getEdges(),targetId);if(!n)return undefined;const r=await runStyleReference(rf,n.id,{brief,budget:Math.max(0,budget)});return {styleId:r.styleId,elementIds:r.elementIds,brief:r.brief,reason:r.reason}}
