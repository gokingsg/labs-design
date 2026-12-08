import {executionEdges, assertNodeEnabled} from './bypass.js';
import {PALETTE_ID,extractPalette,normalizePalette} from '../../shared/palette.js';
import {rationaleImage} from './rationale.js';
import {referenceKey} from './creativeReferences.js';
import {selectedProject} from './projectSelection.js';
import {ALPHA_API,currentAssetOrigin} from './alphaClient.js';

export function paletteImage(nodes,edges,node) {
 edges = executionEdges(nodes, edges);
  if (!node) return null;
  // Unfinished upstream jobs must not expose an old params.value result.
  const seen=new Set(); let current=node;
  while(current&&!seen.has(current.id)) {
    seen.add(current.id);
    const edge=edges.find(e=>e.target===current.id&&e.targetHandle==='image');
    if(!edge)break;
    current=nodes.find(n=>n.id===edge.source);
    if(!current||['running','error'].includes(current.data.status))return null;
    if(current.data.defId!=='io.image')break;
  }
  const image=rationaleImage(nodes,edges,node);
  return typeof image==='string'?{url:image,kind:'data'}:image;
}
export function paletteSignature(image,project=selectedProject()) {
  return referenceKey({image:image?{url:image.url,source:image.source||null}:null,project,version:1});
}
export function validPaletteResult(nodes,edges,node,project=selectedProject()) {
  if(!node||node.data.bypass||['running','error'].includes(node.data.status))return null;
  const result=node.data.params?.paletteResult;
  if(!result||result.projectId!==project||result.signature!==paletteSignature(paletteImage(nodes,edges,node),project))return null;
  try {return {...result,colors:normalizePalette(result.colors)};}catch{return null;}
}
export function paletteImageUrl(image) {
  const value=image?.url;
  if(typeof value!=='string')throw Error('没有可用图片，请上传图片或先运行上游节点。');
  if(/^data:image\/(png|jpeg|webp);base64,/i.test(value))return value;
  let url;try{url=new URL(currentAssetOrigin(value),ALPHA_API);}catch{throw Error('图片地址无效。');}
  if(url.origin!==new URL(ALPHA_API).origin||!/^\/api\/(history\/[A-Za-z0-9_-]+\/[A-Za-z0-9_.-]+|file\/[A-Za-z0-9_-]+|illustrations\/assets\/[A-Za-z0-9_%~-]+)$/.test(url.pathname))throw Error('本地取色仅支持已上传图片或本应用素材；不代理任意远程地址，请下载后上传。');
  if(/\.svg$/i.test(url.pathname))throw Error('请使用 PNG、JPEG 或 WebP 原图取色，不支持 SVG。');
  return url.href;
}
export async function readPalettePixels(image) {
  const url=paletteImageUrl(image);
  return new Promise((resolve,reject)=>{
    const img=new Image();img.crossOrigin='anonymous';
    img.onerror=()=>reject(Error('无法读取图片，请确认素材仍可用，或下载原图后重新上传。'));
    img.onload=()=>{try {
      if(!img.naturalWidth||!img.naturalHeight)throw Error('图片尺寸无效。');
      const scale=Math.min(1,256/Math.max(img.naturalWidth,img.naturalHeight)),canvas=document.createElement('canvas');
      canvas.width=Math.max(1,Math.round(img.naturalWidth*scale));canvas.height=Math.max(1,Math.round(img.naturalHeight*scale));
      const ctx=canvas.getContext('2d',{willReadFrequently:true});if(!ctx)throw Error('浏览器不支持图片像素读取。');
      ctx.drawImage(img,0,0,canvas.width,canvas.height);resolve(ctx.getImageData(0,0,canvas.width,canvas.height).data);
    }catch{reject(Error('无法读取图片像素（跨域限制或图片格式不支持），请下载 PNG/JPEG/WebP 后上传。'));}};
    img.src=url;
  });
}
function commit(rf,id,result) {
  const current=rf.getNodes().find(n=>n.id===id);if(!current)return;
  const output={ok:true,node:id,def:PALETTE_ID,status:'done',at:new Date().toISOString(),data:{portType:'palette',value:result},notes:'本地五色提取；角色为建议，可手动调整。'};
  rf.updateNodeData(id,{status:'done',output,params:{...current.data.params,paletteResult:result,value:JSON.stringify(result)}});
  const targets=new Set(executionEdges(rf.getNodes(), rf.getEdges()).filter(e=>e.source===id).map(e=>e.target));
  rf.setNodes(ns=>ns.map(n=>targets.has(n.id)&&n.data.defId==='io.output'?{...n,data:{...n.data,status:'done',output:{...output,node:n.id,def:'io.output'}}}:n));
}
const active=new Set();
export async function runPaletteLive(rf,id,{readPixels=readPalettePixels}={}) {
 assertNodeEnabled(rf, id);
  if(active.has(id))return;active.add(id);
  try {
    const node=rf.getNodes().find(n=>n.id===id);if(!node)throw Error('色板节点不存在。');
    const projectId=selectedProject(),image=paletteImage(rf.getNodes(),rf.getEdges(),node);
    if(!image)throw Error('请选择图片，或先运行上游节点。');
    const signature=paletteSignature(image,projectId);
    rf.updateNodeData(id,{status:'running',output:null});
    const colors=extractPalette(await readPixels(image));
    const current=rf.getNodes().find(n=>n.id===id);if(!current)return;
    if(projectId!==selectedProject()||signature!==paletteSignature(paletteImage(rf.getNodes(),rf.getEdges(),current))){rf.updateNodeData(id,{status:'idle',output:null});return;}
    const result={colors,signature,projectId,method:'local',real:true,module:PALETTE_ID,at:new Date().toISOString()};commit(rf,id,result);return result;
  }catch(error){if(rf.getNodes().some(n=>n.id===id))rf.updateNodeData(id,{status:'error',output:{ok:false,status:'error',notes:error.message}});throw error;}
  finally{active.delete(id);}
}
export function updatePaletteColor(rf,id,index,patch) {
  if(active.has(id))throw Error('正在提取颜色，请稍后编辑。');
  const node=rf.getNodes().find(n=>n.id===id),result=validPaletteResult(rf.getNodes(),rf.getEdges(),node);
  if(!result)throw Error('图片或项目已变化，请重新提取五色。');
  if(!Number.isInteger(index)||index<0||index>=5)throw Error('颜色序号无效。');
  const colors=normalizePalette(result.colors.map((c,i)=>i===index?{...c,...patch}:c));
  const next={...result,colors,edited:true};commit(rf,id,next);return next;
}
