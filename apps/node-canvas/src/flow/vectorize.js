import {executionEdges, assertNodeEnabled} from './bypass.js';
import {ALPHA_API} from './alphaClient.js';
import {projectFetch} from './projectSelection.js';
import {resolveUpstreamImage} from './realRun.js';
import {VECTORIZE_ID,VECTORIZE_MAX_PIXELS} from '../../shared/vectorize.js';
export function readOriginalPNG(file,maxPixels=VECTORIZE_MAX_PIXELS) {
 return new Promise((resolve,reject)=>{
  if(file.type!=='image/png')return reject(Error('请选择 PNG 原图。'));
  if(Number.isFinite(maxPixels)&&file.size>30*1024*1024)return reject(Error('PNG 文件过大，请裁切后重试。'));
  const reader=new FileReader();reader.onerror=()=>reject(Error('读取图片失败。'));
  reader.onload=()=>{const image=new Image();image.onerror=()=>reject(Error('无法读取 PNG 图片。'));image.onload=()=>image.width*image.height>maxPixels?reject(Error('当前支持最多 400 万像素，请裁切后重试。')):resolve(reader.result);image.src=reader.result;};
  reader.readAsDataURL(file);
 });
}
export function vectorizeImage(nodes,edges,node) {
 edges = executionEdges(nodes, edges);
 if(edges.some(e=>e.target===node.id&&e.targetHandle==='image'))return resolveUpstreamImage(nodes,edges,node.id);
 const url=node.data.params?.image;return typeof url==='string'&&url.startsWith('data:image/')?{url,kind:'data'}:null;
}
export function vectorizeValue(data) {
 if(data.bypass||data.status==='running'||data.status==='error')return null;
 if(data.output?.data?.value)return data.output.data.value;
 try{const value=JSON.parse(data.params?.value);return value?.module===VECTORIZE_ID?value:null;}catch{return null;}
}
export function clearVectorizeOutputs(rf,id) {
 const targets=new Set(executionEdges(rf.getNodes(), rf.getEdges()).filter(e=>e.source===id).map(e=>e.target));
 rf.setNodes(ns=>ns.map(n=>targets.has(n.id)&&n.data.defId==='io.output'?{...n,data:{...n.data,status:'idle',output:null,params:{...n.data.params,value:null}}}:n));
}
export async function requestVectorize(payload) {
 const response=await projectFetch(ALPHA_API+'/api/vectorize/run',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(payload)});
 const result=await response.json().catch(()=>null);
 if(!response.ok||!result?.ok)throw Error(result?.error||'无法连接矢量转换服务，请重新打开新版应用。');
 const absolute=u=>u?.startsWith('/')?ALPHA_API+u:u;
 return {...result,candidates:result.candidates.map(c=>({...c,url:absolute(c.url),svgUrl:absolute(c.svgUrl),reportUrl:absolute(c.reportUrl)}))};
}
export async function runVectorizeLive(rf,id,{vectorize=requestVectorize}={}) {
 assertNodeEnabled(rf, id);
 const node=rf.getNodes().find(n=>n.id===id);if(!node||node.data.status==='running')return;
 const runKey=crypto.randomUUID();
 const updateOutputs=output=>rf.setNodes(ns=>ns.map(n=>executionEdges(rf.getNodes(), rf.getEdges()).some(e=>e.source===id&&e.target===n.id)&&n.data.defId==='io.output'?{...n,data:{...n.data,status:output?'review':'idle',output:output?{...output,node:n.id,def:'io.output'}:null,params:{...n.data.params,value:null}}}:n));
 rf.updateNodeData(id,{status:'running',output:null,vectorRun:runKey,params:{...node.data.params,value:null}});updateOutputs(null);
 try {
  const image=vectorizeImage(rf.getNodes(),rf.getEdges(),node);
  if(!image)throw Error('请上传 PNG，或连接并运行上游图片节点。');
  const result=await vectorize({image:image.kind==='data'?image.url:image.source});
  if(!result.candidates?.[0]?.svgUrl)throw Error('转换没有返回 SVG 文件。');
  const current=rf.getNodes().find(n=>n.id===id);if(!current||current.data.vectorRun!==runKey)return;
  const currentImage=vectorizeImage(rf.getNodes(),rf.getEdges(),current);
  if(JSON.stringify(currentImage)!==JSON.stringify(image)){
   rf.updateNodeData(id,{status:'idle',output:null,params:{...current.data.params,value:null}});updateOutputs(null);return;
  }
  const value={...result,real:true,module:VECTORIZE_ID};
  const output={ok:true,node:id,def:VECTORIZE_ID,status:'review',at:new Date().toISOString(),durationMs:result.elapsedMs,data:{portType:'image',value},notes:'转换已完成，请放大复核五官、手指和文字。'};
  rf.updateNodeData(id,{status:'review',output,params:{...current.data.params,value:JSON.stringify(value)}});updateOutputs(output);return value;
 }catch(error){
  const current=rf.getNodes().find(n=>n.id===id);
  if(current?.data.vectorRun===runKey){rf.updateNodeData(id,{status:'error',output:{ok:false,status:'error',notes:error.message},params:{...current.data.params,value:null}});updateOutputs(null);}
  throw error;
 }
}
