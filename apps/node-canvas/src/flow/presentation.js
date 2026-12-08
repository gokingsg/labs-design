import {executionEdges, assertNodeEnabled} from './bypass.js';
import {service} from './serviceClient.js';
import {selectedProject} from './projectSelection.js';
import {referenceKey} from './creativeReferences.js';
import {resolveNodeOutputImage} from './realRun.js';
import {validPaletteResult} from './palette.js';
import {validateDeckRequest} from '../../shared/deck.js';
import {selectedSlideStyle} from './slideStyle.js';

export function imagesFrom(nodes,edges,node,handle,seen=new Set()){
 edges = executionEdges(nodes, edges);
 if(!node||seen.has(node.id))throw Error('图片来源存在循环或已移除。');
 const next=new Set(seen);next.add(node.id);
 const wires=edges.filter(e=>e.target===node.id&&e.targetHandle===handle);
 return wires.flatMap(e=>{
  const source=nodes.find(n=>n.id===e.source);if(!source)throw Error('图片来源已移除。');
  if(source.data.defId==='io.image'){
   if(edges.some(e=>e.target===source.id&&e.targetHandle==='image'))return imagesFrom(nodes,edges,source,'image',next);
   const p=source.data.params||{},urls=p.images?.length?p.images:typeof p.value==='string'?[p.value]:[];
   if(!urls.length)throw Error('已连接的图片节点还没有图片。');
   return urls.map(url=>({url,kind:'data'}));
  }
  if(['running','error'].includes(source.data.status))throw Error('请等待上游图片节点生成成功。');
  const image=resolveNodeOutputImage(source,e.sourceHandle);if(!image)throw Error('已连接图片尚不可用，请先运行上游。');return [image];
 });
}
export function presentationInputs(nodes,edges,node){
 edges = executionEdges(nodes, edges);
 const p=node.data.params||{},briefEdge=edges.find(e=>e.target===node.id&&e.targetHandle==='brief');
 let brief=p.brief||'';
 if(briefEdge){const s=nodes.find(n=>n.id===briefEdge.source);brief=s?.data.defId==='io.brief'?s.data.params?.value:s?.data.output?.data?.value;if(typeof brief!=='string'||!brief.trim())throw Error('已连接的文本内容尚不可用。');}
 const logos=imagesFrom(nodes,edges,node,'logo');if(logos.length>1)throw Error('Logo 端口只接受一张图片，请将其放在独立图像输入节点。');
 const attachments=imagesFrom(nodes,edges,node,'attachments');if(attachments.length>6)throw Error('图片附件最多 6 张。');
 const paletteEdge=edges.find(e=>e.target===node.id&&e.targetHandle==='palette');
 let palette=null;
 if(paletteEdge){const s=nodes.find(n=>n.id===paletteEdge.source);palette=s&&validPaletteResult(nodes,edges,s);if(!palette)throw Error('色板尚未生成或来源已改变，请先重新生成色板。');}
 // The style is whatever the upstream PPT style node currently has selected.
 const styleEdge=edges.find(e=>e.target===node.id&&e.targetHandle==='style');
 let style=null;
 if(styleEdge){const s=nodes.find(n=>n.id===styleEdge.source);style=s&&selectedSlideStyle(s.data);if(!style)throw Error('上游 PPT 样式节点还没有选用的风格，请先生成并选用。');}
 return {brief,pageCount:Number(p.pageCount||10),style:style?{historyId:style.historyId,direction:style.direction,name:style.spec?.name||'',palette:style.spec?.palette||[]}:null,logo:logos[0]||null,attachments,palette:palette?{colors:palette.colors}:null};
}
export const presentationSignature=(inputs,project=selectedProject())=>referenceKey({inputs,project});
const active=new Set();
export async function runPresentationLive(rf,id){
 assertNodeEnabled(rf, id);
 if(active.has(id))return;active.add(id);
 try{
  const node=rf.getNode(id),inputs=presentationInputs(rf.getNodes(),rf.getEdges(),node);validateDeckRequest(inputs);
  const project=selectedProject(),signature=presentationSignature(inputs,project);
  rf.updateNodeData(id,{status:'running',output:null});
  const wire=i=>i.kind==='data'?i.url:i.source;
  const result=await service('/api/deck/run',{...inputs,style:{historyId:inputs.style.historyId,direction:inputs.style.direction},logo:inputs.logo?wire(inputs.logo):null,attachments:inputs.attachments.map(wire)});
  const current=rf.getNode(id);if(!current)return;
  let valid=false;try{valid=signature===presentationSignature(presentationInputs(rf.getNodes(),rf.getEdges(),current));}catch{}
  if(!valid){rf.updateNodeData(id,{status:'idle'});return;}
  const value={...result,signature,projectId:project},output={ok:true,status:'review',data:{portType:'presentation',value},notes:`Alpha 工作流 ${result.workflowId} · ${result.pages.length} 页 · 请复核内容与版式。`};
  rf.updateNodeData(id,{status:'review',output,params:{...current.data.params,presentationResult:value}});
  const ids=executionEdges(rf.getNodes(), rf.getEdges()).filter(e=>e.source===id).map(e=>e.target);
  rf.setNodes(ns=>ns.map(n=>ids.includes(n.id)&&n.data.defId==='io.output'?{...n,data:{...n.data,status:'review',output}}:n));
  return value;
 }catch(e){rf.updateNodeData(id,{status:'error',output:{ok:false,status:'error',notes:e.message}});throw e;}finally{active.delete(id);}
}
