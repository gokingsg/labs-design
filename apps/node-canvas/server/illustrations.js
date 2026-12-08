import {composePoses,POSE_COMPOSITE_PREFIX} from './pose-composite.js';
import { readFileSync, existsSync } from 'node:fs';
import { join, basename } from 'node:path';
import { fileURLToPath } from 'node:url';

export const ILLUSTRATION_ROOT = fileURLToPath(new URL('./illustrations/', import.meta.url));
const bad = message => { throw Object.assign(new Error(message), {status:400}); };
export function createIllustrationLibrary({ directory=ILLUSTRATION_ROOT, callWorkflow }) {
  const manifest = JSON.parse(readFileSync(join(directory,'manifest.json'),'utf8'));
  const assets = new Map(manifest.assets.map(a=>[a.id,a]));
  const files = new Set([...manifest.assets.map(a=>a.path),...manifest.characters.map(c=>c.avatarPath).filter(Boolean)]);
  const compositeCache=new Map();
  const get = id => {
    if(typeof id==='string'&&id.startsWith(POSE_COMPOSITE_PREFIX)){
      const ids=id.slice(POSE_COMPOSITE_PREFIX.length).split('~'),members=ids.map(key=>assets.get(key));
      if(members.length<2||members.length>6||members.some(a=>a?.kind!=='pose')||new Set(members.map(a=>a.characterId)).size!==members.length)bad('合并人物参考无效，请重新准备参考。');
      return {id,kind:'pose-composite',name:members.map(a=>a.name).join(' + '),action:'Selected poses',view:'Combined',members};
    }
    const asset=assets.get(id);if(!asset)bad('人物素材不存在，请重新选择。');return asset; };
  const bytes = id => {const a=get(id);if(a.kind==='pose-composite'){if(!compositeCache.has(id)){const buf=composePoses(a.members,m=>readFileSync(join(directory,m.path)));if(compositeCache.size>=12)compositeCache.delete(compositeCache.keys().next().value);compositeCache.set(id,buf);}return {buf:compositeCache.get(id),mime:'image/png',name:'selected-poses.png'};}return {buf:readFileSync(join(directory,a.path)),mime:'image/png',name:basename(a.path)};};
  const publicAsset = a => ({...a,url:'/api/illustrations/assets/'+encodeURIComponent(a.id)});
  const validateSelection = p => {
    if(!p||typeof p!=='object'||Array.isArray(p))bad('人物选择参数无效。');
    if(p.characterIds!==undefined&&!Array.isArray(p.characterIds))bad('人物列表格式无效。');
    const mode=p.selectionMode||'single',reference=p.referenceMode||'sheet';
    const ids=[...new Set(p.characterIds||[])];
    if(!['single','multiple','random'].includes(mode)||!['auto','manual','sheet'].includes(reference))bad('人物选择方式无效。');
    if(ids.some(id=>!manifest.characters.some(c=>c.id===id)))bad('角色不存在。');
    if(mode==='single'&&ids.length!==1)bad('请选择一位人物。');
    if(mode==='multiple'&&(!ids.length||ids.length>6))bad('请选择 1–6 位人物。');
    const count=p.randomCount??1;
    if(mode==='random'&&(!Number.isInteger(count)||count<1||count>6||count>(ids.length||manifest.characters.length)))bad('随机人数须在 1–6 之间，且不超过候选人数。');
    if(String(p.brief||'').length>4000)bad('场景描述不能超过 4000 字。');
    if(reference==='manual'&&(!p.action||!p.view))bad('请选择动作和角度。');
    if(reference==='manual'&&mode!=='random') {
      const missing=ids.filter(id=>!manifest.assets.some(a=>a.characterId===id&&a.kind==='pose'&&a.action===p.action&&a.view===p.view));
      if(missing.length)bad(missing.map(id=>manifest.characters.find(c=>c.id===id).name).join('、')+' 没有这个动作角度，请换一个姿态，或使用 AI 选择／整套参考板。');
    }
    return {stage:'select',selection_mode:mode,character_ids:ids,random_count:count,reference_mode:reference,action:p.action||'',view:p.view||'',brief:String(p.brief||'')};
  };
  return {
    catalog:()=>({...manifest,assets:manifest.assets.map(publicAsset),characters:manifest.characters.map(c=>({...c,avatarUrl:c.avatarPath?'/api/illustrations/files/'+encodeURIComponent(c.avatarPath):'/api/illustrations/files/'+encodeURIComponent(c.previewPath)}))}),
    asset:get, bytes,
    file:rel=>files.has(rel)&&existsSync(join(directory,rel))?join(directory,rel):null,
    async select(payload) {
      const input=validateSelection(payload);
      const selected=await callWorkflow(input);
      const ids=selected.outputs.selected_asset_ids;
      if(!Array.isArray(ids)||!ids.length||ids.length>6||new Set(ids).size!==ids.length)throw new Error('人物工作流返回了无效的素材列表。');
      const chosen=ids.map(get);
      const expected=input.selection_mode==='random'?input.random_count:input.character_ids.length;
      if(chosen.length!==expected||new Set(chosen.map(a=>a.characterId)).size!==expected||chosen.some(a=>input.character_ids.length&&!input.character_ids.includes(a.characterId)))throw new Error('人物工作流返回了不匹配的角色。');
      if(chosen.some(a=>a.kind!==(input.reference_mode==='sheet'?'sheet':'pose')))throw new Error('人物工作流返回了错误的参考类型。');
      if(input.reference_mode==='manual'&&chosen.some(a=>a.action!==input.action||a.view!==input.view))throw new Error('人物工作流返回了不匹配的动作或角度。');
      const merged=input.reference_mode==='auto'&&chosen.length>1?get(POSE_COMPOSITE_PREFIX+ids.join('~')):null;
      if(merged)bytes(merged.id);
      // Keep stable local references. The receiving M1/M2 workflow uploads these bytes
      // once at generation time; preparing a selection does not need transient file IDs.
      return {ok:true,workflowId:selected.workflowId||'28049',libraryRevision:manifest.revision,reason:selected.outputs.reason,assets:(merged?[merged]:chosen).map(publicAsset),...(merged?{selectedAssets:chosen.map(publicAsset),combined:true}:{}),elapsedMs:selected.elapsedMs||0,requestId:selected.requestId};
    }
  };
}
