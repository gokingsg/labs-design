import {executionEdges, assertNodeEnabled} from './bypass.js';
import {ALPHA_API, normalizeFileUrl} from './alphaClient.js';
import {projectFetch} from './projectSelection.js';
import {resolveUpstreamImage} from './realRun.js';
import {FUSION_ID} from '../../shared/fusion.js';

export function fusionImage(nodes, edges, node, role) {
 edges = executionEdges(nodes, edges);
  // A connected source always wins; an empty source must not silently use an old upload.
  if (edges.some(e=>e.target===node.id&&e.targetHandle===role)) return resolveUpstreamImage(nodes,edges,node.id,role);
  const url=node.data.params?.[role];
  return typeof url==='string'&&url.startsWith('data:image/')?{url,kind:'data'}:null;
}
export async function runFusionLive(rf,id) {
 assertNodeEnabled(rf, id);
  const node=rf.getNodes().find(n=>n.id===id);
  if(!node)throw Error('融合节点不存在。');
  if(node.data.status==='running')return;
  try {
    const payload={instruction:node.data.params?.instruction||''};
    for(const [role,label] of [['background','背景图'],['foreground','前景图']]) {
      const img=fusionImage(rf.getNodes(),rf.getEdges(),node,role);
      if(!img)throw Error('请选择'+label+'，或先运行连接到该端口的上游节点。');
      payload[role]=img.kind==='data'?img.url:img.source;
    }
    rf.updateNodeData(id,{status:'running',output:null});
    const response=await projectFetch(ALPHA_API+'/api/fusion/run',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(payload)});
    const r=await response.json();
    if(!response.ok||!r.ok)throw Error(r.error||'融合失败，请重试。');
    const value={...r,real:true,module:FUSION_ID,candidates:r.candidates.map(c=>({...c,url:normalizeFileUrl(ALPHA_API+c.url)}))};
    const output={ok:true,node:id,def:FUSION_ID,status:'review',at:new Date().toISOString(),durationMs:r.elapsedMs,data:{portType:'image',value},notes:'前景背景融合完成，请复核主体与边缘。'};
    const current=rf.getNodes().find(n=>n.id===id);
    if(!current)return r;
    rf.updateNodeData(id,{status:'review',output,params:{...current.data.params,value:JSON.stringify(value),selectedCand:0}});
    // Only direct output nodes receive this result; downstream processing still needs to run.
    const ids=executionEdges(rf.getNodes(), rf.getEdges()).filter(e=>e.source===id).map(e=>e.target);
    rf.setNodes(ns=>ns.map(n=>ids.includes(n.id)&&n.data.defId==='io.output'?{...n,data:{...n.data,status:'review',output:{...output,node:n.id,def:'io.output'}}}:n));
    return r;
  } catch(error) {
    rf.updateNodeData(id,{status:'error',output:{ok:false,status:'error',notes:error.message}});
    throw error;
  }
}
