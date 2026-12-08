import {executionEdges, assertNodeEnabled} from './bypass.js';
import {service,assetUrl} from './serviceClient.js';
import {selectedProject} from './projectSelection.js';
import {referenceKey} from './creativeReferences.js';
import {imagesFrom} from './presentation.js';
import {validPaletteResult} from './palette.js';
import {SLIDE_STYLE_ID,SLIDE_STYLE_AUTO_ID,SLIDE_STYLE_LIMITS,validateSlideStyleRequest} from '../../shared/slide-style.js';

const ENDPOINTS={[SLIDE_STYLE_ID]:'/api/slide-style/run',[SLIDE_STYLE_AUTO_ID]:'/api/slide-style-auto/run'};

// Brief: a wired text node wins over the text typed into the node, like the PPT node.
export function slideStyleInputs(nodes,edges,node){
 edges = executionEdges(nodes, edges);
 const p=node.data.params||{},briefEdge=edges.find(e=>e.target===node.id&&e.targetHandle==='brief');
 let brief=p.brief||'';
 if(briefEdge){const s=nodes.find(n=>n.id===briefEdge.source);brief=s?.data.defId==='io.brief'?s.data.params?.value:s?.data.output?.data?.value;if(typeof brief!=='string'||!brief.trim())throw Error('已连接的文本内容尚不可用。');}
 const refs=imagesFrom(nodes,edges,node,'refs');
 if(refs.length>SLIDE_STYLE_LIMITS.refs)throw Error(`参考图最多 ${SLIDE_STYLE_LIMITS.refs} 张。`);
 const paletteEdge=edges.find(e=>e.target===node.id&&e.targetHandle==='palette');
 let palette=null;
 if(paletteEdge){const s=nodes.find(n=>n.id===paletteEdge.source);palette=s&&validPaletteResult(nodes,edges,s);if(!palette)throw Error('色板尚未生成或来源已改变，请先重新生成色板。');}
 return {brief:brief.trim(),refs,palette:palette?{colors:palette.colors}:null};
}
export const slideStyleSignature=(inputs,project=selectedProject())=>referenceKey({inputs,project});

// The value flowing downstream: only the chosen direction, never a failed one.
export function selectedSlideStyle(data){
 const result=data.params?.slideStyleResult;if(!result||data.bypass||data.status==='running'||data.status==='error')return null;
 const ok=result.candidates.filter(c=>c.ok),chosen=ok.find(c=>c.id===data.params.selectedDirection)||ok[0];
 return chosen?{module:data.defId||SLIDE_STYLE_ID,historyId:result.historyId,direction:chosen.id,spec:chosen.spec,pages:chosen.pages.map(p=>({...p,url:assetUrl(p)})),notes:chosen.notes}:null;
}

function syncOutputs(rf,id,output){
 const targets=new Set(executionEdges(rf.getNodes(), rf.getEdges()).filter(e=>e.source===id).map(e=>e.target));
 rf.setNodes(ns=>ns.map(n=>targets.has(n.id)&&n.data.defId==='io.output'?{...n,data:{...n.data,status:output?'review':'idle',output}}:n));
}
export function selectSlideStyle(rf,id,direction){
 const node=rf.getNode(id);if(!node)return;
 const params={...node.data.params,selectedDirection:direction},data={...node.data,params};
 const value=selectedSlideStyle(data),output=value?{...node.data.output,data:{portType:'slideStyle',value}}:null;
 params.value=value?JSON.stringify(value):null;
 rf.updateNodeData(id,{params,output});syncOutputs(rf,id,output);
}

const active=new Set();
export async function runSlideStyleLive(rf,id,{run}={}){
 assertNodeEnabled(rf, id);
 if(active.has(id))return;active.add(id);
 try{
  const node=rf.getNode(id),defId=node.data.defId||SLIDE_STYLE_ID;run??=body=>service(ENDPOINTS[defId],body);
  const inputs=validateSlideStyleRequest(slideStyleInputs(rf.getNodes(),rf.getEdges(),node));
  const project=selectedProject(),signature=slideStyleSignature(inputs,project);
  rf.updateNodeData(id,{status:'running',output:null});syncOutputs(rf,id,null);
  const result=await run({...inputs,refs:inputs.refs.map(i=>i.kind==='data'?i.url:i.source)});
  const current=rf.getNode(id);if(!current)return;
  let valid=false;try{valid=signature===slideStyleSignature(validateSlideStyleRequest(slideStyleInputs(rf.getNodes(),rf.getEdges(),current)),project);}catch{}
  if(!valid){rf.updateNodeData(id,{status:'idle'});return;}
  const stored={...result,signature,projectId:project};
  const params={...current.data.params,slideStyleResult:stored,selectedDirection:result.candidates.find(c=>c.ok)?.id,value:null};
  const value=selectedSlideStyle({defId,status:'review',params});
  params.value=JSON.stringify(value);
  const failed=result.candidates.filter(c=>!c.ok).length;
  const output={ok:true,status:'review',node:id,def:defId,data:{portType:'slideStyle',value},notes:`PPT 样式探索 · ${result.candidates.length-failed} 个风格生成成功${failed?`，${failed} 个未完成`:''}；请复核配色、字体与页面。`};
  rf.updateNodeData(id,{status:'review',output,params});syncOutputs(rf,id,output);
  return stored;
 }catch(e){rf.updateNodeData(id,{status:'error',output:{ok:false,status:'error',notes:e.message}});throw e;}finally{active.delete(id);}
}
