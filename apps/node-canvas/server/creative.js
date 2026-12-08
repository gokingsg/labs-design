import {randomUUID} from 'node:crypto';
import {normalizeDesignMode} from '../shared/creative.js';
const bad = message => { throw Object.assign(new Error(message), {status:400}); };
export function createCreativeService({callWorkflow}) {
 return async function creative(payload) {
  if (!payload || typeof payload.brief !== 'string' || !payload.brief.trim() || payload.brief.length > 2800) bad('创意探索需要 1–2800 字符的原始需求。');
  const design_mode=normalizeDesignMode(payload.design_mode);
   const brief=payload.brief, recent_history=payload.recent_history??'', variation_key=payload.variation_key??'';
  if(typeof recent_history!=='string'||recent_history.length>16000||typeof variation_key!=='string'||variation_key.length>200)bad('创意历史或探索编号过长。');
  const images=payload.images??[],sources=payload.sources??[];
  if(!Array.isArray(images)||!Array.isArray(sources)||images.length+sources.length>6)bad('创意参考图合计最多 6 张。');
  if(images.some(v=>typeof v!=='string'||!/^data:image\/(png|jpeg|webp|gif);base64,[A-Za-z0-9+/=\s]+$/.test(v)||v.length>14000000))bad('参考图需为 PNG、JPEG、WebP 或 GIF，单张不超过 10 MB。');
  if(sources.some(v=>!v||typeof v!=='object'||Array.isArray(v)||!['assetId','fileId','historyId'].some(k=>typeof v[k]==='string'&&v[k])))bad('参考图片引用无效。');
  const r=await callWorkflow({brief,recent_history,variation_key:variation_key||randomUUID(),images,sources,design_mode});
  const o=r.outputs;
  if(!o||typeof o.m1_prompt!=='string'||!o.m1_prompt.trim())throw Error('创意服务未返回有效提示词，请重试。');
   if(design_mode==='logo'&&o.design_mode!=='logo')throw Error('Alpha 提示词工作流尚未支持 Logo 模式，请发布新版工作流后重试。');
  return {ok:true,...o,creative_directive:o.m1_prompt,elapsedMs:r.elapsedMs};
 };
}
