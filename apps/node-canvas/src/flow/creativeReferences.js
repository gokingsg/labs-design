import {executionEdges} from './bypass.js';
import {selectedProject} from './projectSelection.js';
import {creativeCacheSignature} from '../../shared/creative.js';
import {ALPHA_API,normalizeFileUrl} from './alphaClient.js';
import {candidateSource} from './assetReferences.js';
// Compact cache identity, never used for authentication or access control.
export function referenceKey(references) {
 const text=JSON.stringify(references);let a=2166136261,b=5381;
 for(let i=0;i<text.length;i++){a=Math.imul(a^text.charCodeAt(i),16777619);b=Math.imul(b,33)^text.charCodeAt(i)}
 return `${text.length}:${a>>>0}:${b>>>0}`;
}
export function creativeReferences(nodes,edges,node) {
 edges = executionEdges(nodes, edges);
 const images=[...(node.data.params?.images||[])],sources=[],previews=images.map(url=>({url,local:true})),seen=new Set();
 function visit(id){
  if(seen.has(id))return;seen.add(id);
  const n=nodes.find(n=>n.id===id);if(!n)throw Error('参考图片节点不存在。');
  const p=n.data.params||{};
  if(n.data.defId==='io.image'){
   const own=Array.isArray(p.images)?p.images:typeof p.value==='string'&&p.value.startsWith('data:')?[p.value]:[];
   images.push(...own);previews.push(...own.map(url=>({url})));
   const relay=edges.filter(e=>e.target===id&&e.targetHandle==='image');
   if(!own.length&&!relay.length)throw Error('已连接的参考图节点没有图片，请先上传。');
   relay.forEach(e=>visit(e.source));return;
  }
  if(n.data.defId==='io.character'){
   const assets=p.referenceResult?.assets||[];
   if(!assets.length)throw Error('请先在人物参考节点准备图片。');
   for(const a of assets){sources.push({assetId:a.id});previews.push({url:ALPHA_API+a.url})}return;
  }
  const v=n.data.output?.data?.value;
  if(v?.real&&v.candidates?.length){const c=v.candidates[p.selectedCand??0];if(!c)throw Error('所选参考候选图不存在。');sources.push(candidateSource(c));previews.push({url:normalizeFileUrl(c.url)});return;}
  throw Error('请先运行上游图片节点，或连接已上传的参考图。');
 }
 edges.filter(e=>e.target===node.id&&e.targetHandle==='refs').forEach(e=>visit(e.source));
 if(images.length+sources.length>6)throw Error('创意参考图合计最多 6 张，请移除多余图片。');
 return {images,sources,previews,key:referenceKey({images,sources})};
}
export function creativeSignature(brief,params,refs){return creativeCacheSignature({brief,params,references:refs.key,projectId:selectedProject()})}
