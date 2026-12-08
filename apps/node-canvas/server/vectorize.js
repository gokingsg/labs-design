import {mkdirSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {randomUUID} from 'node:crypto';
import {Resvg} from '@resvg/resvg-js';
import {VECTORIZE_MAX_PIXELS} from '../shared/vectorize.js';

const bad=message=>{throw Object.assign(Error(message),{status:400})};
export function pngDimensions(buf) {
 if(!Buffer.isBuffer(buf)||buf.length<33||!buf.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10]))||buf.toString('ascii',12,16)!=='IHDR')bad('请选择 PNG 原图；其他格式请先保存为 PNG。');
 const width=buf.readUInt32BE(16),height=buf.readUInt32BE(20);
 if(!width||!height||width*height>VECTORIZE_MAX_PIXELS)bad('PNG 转 SVG 当前支持最多 400 万像素，请裁切后重试。');
 return {width,height};
}
export function renderVector(svg,dimensions) {
 if(typeof svg!=='string'||svg.length>20000000||!/^\s*(?:<\?xml[^>]*>\s*)?<svg\b/i.test(svg))throw Error('转换未返回有效的 SVG。');
 if(/<!DOCTYPE|<!ENTITY|<(?:script|foreignObject|image|iframe|style|use)\b|\son\w+\s*=|(?:href|src)\s*=|url\s*\(/i.test(svg))throw Error('SVG 包含不支持的外部内容，未保存结果。');
 const renderer=new Resvg(svg,{font:{loadSystemFonts:false}});
 if(renderer.width!==dimensions.width||renderer.height!==dimensions.height)throw Error('SVG 尺寸与 PNG 原图不一致。');
 return renderer.render().asPng();
}
export function createVectorizeService({credential,readImage,upload,call,directory,getProjectId}) {
 return async function vectorize(payload={}) {
  const source=payload.image;
  if(!(typeof source==='string'?/^data:image\/png;base64,/.test(source):source&&typeof source==='object'&&!Array.isArray(source)&&(source.fileId||source.assetId||(source.historyId&&source.file))))bad('请上传 PNG 原图，或连接已有图片。');
  const cred={workflowId:credential.workflowId,token:credential.token};
  if(!cred.workflowId||!cred.token)bad('此项目未配置 PNG 转 SVG，请在项目菜单选择 Sea AI Design。');
  const image=await readImage(source);const dimensions=pngDimensions(image.buf);
  const data=await call({image:await upload({...image,mime:'image/png',name:'source.png'},cred)},cred);
  if(data.status!=='succeeded')throw Error('PNG 转 SVG 失败：'+(data.error?.message||data.status||'未返回成功状态'));
  const svg=data.outputs?.svg;const png=renderVector(svg,dimensions);
  let report,annotations;
  try{report=JSON.parse(data.outputs.report);annotations=JSON.parse(data.outputs.annotations);}catch{throw Error('转换缺少质量报告或区域信息，请重试。');}
  if(!report||typeof report!=='object'||Array.isArray(report)||!Array.isArray(annotations?.regions))throw Error('转换返回的质量报告格式不正确。');
  const id='vector-'+randomUUID(),dir=join(directory,id);mkdirSync(dir,{recursive:true});
  writeFileSync(join(dir,'vectorized.svg'),svg);writeFileSync(join(dir,'preview.png'),png);writeFileSync(join(dir,'source.png'),image.buf);
  writeFileSync(join(dir,'quality.json'),JSON.stringify(report,null,2));writeFileSync(join(dir,'regions.json'),JSON.stringify(annotations));
  const base='/api/history/'+id+'/';
  const candidate={id,workflowId:cred.workflowId,historyId:id,file:'preview.png',mime:'image/png',title:'SVG 预览',url:base+'preview.png',svgUrl:base+'vectorized.svg',svgFile:'vectorized.svg',reportUrl:base+'quality.json'};
  const result={ok:true,workflowId:cred.workflowId,historyId:id,titles:['SVG 预览'],candidates:[candidate],report,elapsedMs:data.elapsed_time_ms,requestId:data.request_id,usage:data.usage};
  writeFileSync(join(dir,'meta.json'),JSON.stringify({...result,id,at:new Date().toISOString(),kind:'vectorize',projectId:getProjectId(),brief:'PNG 转 SVG',refs:[{file:'source.png',mime:'image/png',title:'PNG 原图'}]},null,2));
  return result;
 };
}
