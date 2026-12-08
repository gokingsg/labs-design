import {readFileSync} from 'node:fs';
import {join,basename} from 'node:path';
import {fileURLToPath} from 'node:url';
const bad=m=>{throw Object.assign(new Error(m),{status:400})};
export function createStyleLibrary({directory=fileURLToPath(new URL('./styles/',import.meta.url)),callWorkflow}={}){
 const manifest=JSON.parse(readFileSync(join(directory,'manifest.json'),'utf8'));
 const byId=new Map(manifest.assets.map(a=>[a.id,a]));
 const asset=id=>{if(!byId.has(id))bad('元素不存在，请重新选择。');return byId.get(id)};
 const publicAsset=a=>({...a,url:'/api/styles/assets/'+a.id});
 function resolve(value){
  if(value==null)return null;
  if(value.styleId!==manifest.id)bad('风格不存在。');
  if(!Array.isArray(value.elementIds)||value.elementIds.length>6||new Set(value.elementIds).size!==value.elementIds.length)bad('元素参考应为最多6个不同素材。');
  const selected=value.elementIds.map(asset);
  return {styleId:manifest.id,revision:manifest.revision,definition:manifest.style.generation_prompt_en,elements:selected.map(a=>({id:a.id,name:a.name,category:a.category,view:a.view})),elementIds:selected.map(a=>a.id),brief:String(value.brief||'').slice(0,4000),reason:String(value.reason||'').slice(0,1500)};
 }
 return {asset,resolve,
  bytes:id=>{const a=asset(id);return {buf:readFileSync(join(directory,a.path)),mime:'image/png',name:basename(a.path)}},
  catalog:()=>({id:manifest.id,name:manifest.name,revision:manifest.revision,rules:manifest.style.rules,palette:manifest.style.palette,assets:manifest.assets.map(publicAsset)}),
  async select(p){
   if(!p||typeof p!=='object')bad('风格参数无效。');
   const mode=p.mode||'auto',limit=p.limit??3,budget=p.budget??6,brief=String(p.brief||'').trim();
   if(!['auto','manual','rules'].includes(mode))bad('元素选择方式无效。');
   if(!Number.isInteger(limit)||limit<1||limit>6||!Number.isInteger(budget)||budget<0||budget>6)bad('元素数量须在1–6之间。');
   if(brief.length>4000)bad('需求不能超过4000字。');
   let ids=[],reason='仅传入风格规范。',missing='';
   if(mode==='manual'){
    if(!Array.isArray(p.elementIds))bad('请选择元素。');
    ids=[...new Set(p.elementIds)];ids.forEach(asset);
    if(ids.length>Math.min(limit,budget))bad('手选元素超过剩余参考图名额，请减少元素或人物。');
    reason='使用手动选择的元素作为造型参考。';
   }else if(mode==='auto'&&budget>0){
    if(!brief)bad('请连接 prompt 或填写场景需求，以便 AI 检索元素。');
    const r=await callWorkflow({brief,limit:Math.min(limit,budget),catalog_json:JSON.stringify(manifest.assets.map(({id,name,category,classification,view})=>({id,name,category,classification,view})))});
    try{ids=JSON.parse(r.outputs.selection_json)}catch{throw Error('元素检索返回格式错误。')}
    if(!Array.isArray(ids)||ids.length>Math.min(limit,budget)||new Set(ids).size!==ids.length||ids.some(id=>!byId.has(id)))throw Error('元素检索返回了无效素材。');
    reason=String(r.outputs.reason||'');missing=String(r.outputs.missing||'');
   }else if(mode==='auto')reason='人物或其他参考图已占满6张，本次仅传入风格规范。';
   const result={styleId:manifest.id,elementIds:ids,brief,reason};
   return {ok:true,...result,missing,revision:manifest.revision,assets:ids.map(id=>publicAsset(asset(id)))};
  }
 };
}
