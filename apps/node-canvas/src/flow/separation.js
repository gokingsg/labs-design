import {executionEdges, assertNodeEnabled} from './bypass.js';
import {ALPHA_API,normalizeFileUrl} from './alphaClient.js';
import {projectFetch} from './projectSelection.js';
import {resolveUpstreamImage} from './realRun.js';
import {SEPARATION_ID,separationPortValue} from '../../shared/separation.js';
export async function requestSeparation(payload){
 const response=await projectFetch(ALPHA_API+'/api/separation/run',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(payload)});
 const r=await response.json().catch(()=>null);
 if(!response.ok||!r?.ok)throw Error(r?.error||'分离服务不可用，请更新并重新打开应用。');
 return {...r,candidates:(r.candidates||[]).map(c=>({...c,url:normalizeFileUrl(c.url?.startsWith('/')?ALPHA_API+c.url:c.url)}))};
}
export function separationImage(nodes, edges, node) {
 edges = executionEdges(nodes, edges);
  if (edges.some(e=>e.target===node.id&&e.targetHandle==='image')) return resolveUpstreamImage(nodes,edges,node.id);
  const url=node.data.params?.image;
  return typeof url==='string'&&url.startsWith('data:image/')?{url,kind:'data'}:null;
}
export async function runSeparationLive(rf,id,{separate=requestSeparation}={}) {
 assertNodeEnabled(rf, id);
  const node=rf.getNodes().find(n=>n.id===id);if(!node||node.data.status==='running')return;
  try {
    const image=separationImage(rf.getNodes(),rf.getEdges(),node);
    if(!image)throw Error('请上传图片，或连接并运行上游图像节点。');
    const input={image:image.kind==='data'?image.url:image.source,subjects:node.data.params?.subjects};
    rf.updateNodeData(id,{status:'running',output:null,params:{...node.data.params,value:null}});
    const result=await separate(input);
    if(!['foreground','background'].every(role=>result.candidates?.some(c=>c.role===role&&c.url)))throw Error('分离未返回完整的前景图和背景图，请重试。');
    const value={...result,real:true,module:SEPARATION_ID};
    const output={ok:true,node:id,def:SEPARATION_ID,status:'review',at:new Date().toISOString(),data:{portType:'image',value},notes:'请检查前景的人物与文字；背景遮挡区域由 AI 补全。'};
    const current=rf.getNodes().find(n=>n.id===id);if(!current)return;
    rf.updateNodeData(id,{status:'review',output,params:{...current.data.params,value:JSON.stringify(value)}});
    const edges=executionEdges(rf.getNodes(), rf.getEdges()).filter(e=>e.source===id);
    rf.setNodes(ns=>ns.map(n=>{
      const e=edges.find(e=>e.target===n.id);if(!e||n.data.defId!=='io.output')return n;
      return {...n,data:{...n.data,status:'review',output:{...output,node:n.id,def:'io.output',data:{portType:'image',value:separationPortValue(value,e.sourceHandle)}}}};
    }));
    return value;
  }catch(error){rf.updateNodeData(id,{status:'error',output:{ok:false,status:'error',notes:error.message}});throw error;}
}
