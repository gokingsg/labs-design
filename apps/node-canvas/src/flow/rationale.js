import {executionEdges, assertNodeEnabled} from './bypass.js';
import {resolveUpstreamImage} from './realRun.js';
import {selectedProject} from './projectSelection.js';
import {referenceKey} from './creativeReferences.js';
import {service} from './serviceClient.js';
export function rationaleImage(nodes,edges,node,seen=new Set()) {
 edges = executionEdges(nodes, edges);
 if(seen.has(node.id))return null;seen.add(node.id);
 const edge=edges.find(e=>e.target===node.id&&e.targetHandle==='image');
 if(edge){const source=nodes.find(n=>n.id===edge.source);if(source?.data.defId==='io.image'&&edges.some(e=>e.target===source.id&&e.targetHandle==='image'))return rationaleImage(nodes,edges,source,seen);return resolveUpstreamImage(nodes,edges,node.id);}
 return node.data.params?.image||null;
}
export function rationaleSignature(image,context,project=selectedProject()){return referenceKey({image,context,project});}
const active=new Set();
export async function runRationaleLive(rf,id){
 assertNodeEnabled(rf, id);
 if(active.has(id))return;active.add(id);
 try{
 const node=rf.getNode(id),image=rationaleImage(rf.getNodes(),rf.getEdges(),node),context=node.data.params?.context||'';
 if(!image)throw Error('请选择图片，或先运行上游节点。');
 const signature=rationaleSignature(image,context);
 rf.updateNodeData(id,{status:'running',output:null});
 const result=await service('/api/rationale/run',{image:image.kind==='data'?image.url:image.source,context});
 const current=rf.getNode(id);if(!current)return;
 if(signature!==rationaleSignature(rationaleImage(rf.getNodes(),rf.getEdges(),current),current.data.params?.context||'')){rf.updateNodeData(id,{status:'idle'});return;}
 const output={ok:true,status:'done',data:{portType:'text',value:result.text}};
 rf.updateNodeData(id,{status:'done',output,params:{...current.data.params,rationaleResult:{...result,signature}}});
 const downstream=executionEdges(rf.getNodes(), rf.getEdges()).filter(e=>e.source===id).map(e=>e.target);
 rf.setNodes(ns=>ns.map(n=>downstream.includes(n.id)&&n.data.defId==='io.output'?{...n,data:{...n.data,status:'done',output}}:n));
 return result;
 }catch(e){rf.updateNodeData(id,{status:'error',output:{ok:false,notes:e.message}});throw e;}finally{active.delete(id);}
}
