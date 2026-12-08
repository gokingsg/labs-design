import {mkdirSync,writeFileSync,readFileSync} from 'node:fs';
import {join,dirname} from 'node:path';
import {fileURLToPath} from 'node:url';
import {randomUUID} from 'node:crypto';
import skeletons from '../shared/slide-style-skeletons.json' with {type:'json'};
import {SLIDE_STYLE_SLOTS,SLIDE_STYLE_ASSETS,validateSlideStyleRequest,pageDocument} from '../shared/slide-style.js';

// Modes: library = three styles drawn from the DESIGN.md library; auto = the workflow proposes its own.
// Runs always use the workflow's latest published version.
// Fields each slot's art director returns through structured output (design_md only in auto mode).
export const SLIDE_STYLE_PLAN_FIELDS=['name','movement','philosophy','keywords','palette','heading_font','body_font','font_note','design_md','theme_css','page_notes'];

const LIBRARY_DIR=join(dirname(fileURLToPath(import.meta.url)),'..','shared','design-md');
const bad=message=>{throw Object.assign(Error(message),{status:400})};
const EXT={'image/png':'png','image/jpeg':'jpg','image/webp':'webp'};
const ROLES=['background','surface','primary','secondary','accent','text','muted'];

// DESIGN.md style library (VoltAgent/awesome-design-md); each run draws distinct styles at random.
export function loadStyleLibrary(dir=LIBRARY_DIR){
 return JSON.parse(readFileSync(join(dir,'index.json'),'utf8')).map(s=>({...s,doc:()=>readFileSync(join(dir,`${s.id}.md`),'utf8')}));
}
export function pickStyles(library,count=SLIDE_STYLE_SLOTS,random=Math.random){
 const pool=[...library],picked=[];
 while(picked.length<count&&pool.length)picked.push(pool.splice(Math.floor(random()*pool.length),1)[0]);
 return picked;
}

// One skeleton per page node, structure only.
export const pageSkeletons=()=>Object.fromEntries(skeletons.pages.map(({id,label,name,capacity,canvas,slots,shapes})=>[`skel_${id}`,JSON.stringify({id,label,name,capacity,canvas,slots,shapes})]));
const cleanPage=text=>typeof text==='string'?text.replace(/^\s*```[a-z]*\s*/i,'').replace(/```\s*$/,'').trim():'';

// The art director's structured fields become the card spec as-is; nothing here rejects a style.
export function specFromFields(o={}){
 const palette=String(o.palette||'').split('\n').map(line=>{
  const hex=line.match(/#[0-9a-f]{6}\b/i)?.[0];if(!hex)return null;
  const rest=line.slice(line.indexOf(hex)+7).trim(),role=ROLES.find(r=>rest.toLowerCase().startsWith(r))||'accent';
  return {hex:hex.toUpperCase(),role,usage:rest.slice(role.length).replace(/^[\s:：,，-]+/,'')};
 }).filter(Boolean);
 const first=stack=>String(stack||'').split(',')[0].trim().replace(/^["']|["']$/g,'');
 return {
  name:o.name||'未命名风格',
  mood:{keywords:String(o.keywords||'').split(/[，,、]/).map(k=>k.trim()).filter(Boolean),summary:o.philosophy||''},
  palette,
  typography:{heading:{family:first(o.heading_font),fallback:o.heading_font||'',note:o.font_note||''},body:{family:first(o.body_font),fallback:o.body_font||''}}
 };
}

// One slot's outputs: from the end node when the run completed, otherwise from the per-node
// results the stream reported, so a finished slot survives another slot's failure.
function slotOutputs(data,n){
 const end=data.outputs||{},nodes=data.nodes||{};
 const fromEnd=k=>end[`s${n}_${k}`],art=nodes[`art_${n}`]?.fields||{};
 const field=k=>fromEnd(k)??art[k];
 const pages=Object.fromEntries(skeletons.pages.map(p=>[p.id,cleanPage(fromEnd(p.id)??nodes[`${p.id}_${n}`]?.text)]));
 return {...Object.fromEntries(SLIDE_STYLE_PLAN_FIELDS.map(k=>[k,field(k)])),pages,hero:fromEnd('hero')??nodes[`hero_${n}`]?.files};
}

export function createSlideStyleService({mode='library',credential,readImage,upload,call,download,optimize=async image=>image,directory,getProjectId,library=mode==='library'?loadStyleLibrary():[],random=Math.random}){
 const auto=mode==='auto';
 return async function slideStyle(payload={}){
  let p;try{p=validateSlideStyleRequest(payload);}catch(error){bad(error.message);}
  const cred={workflowId:credential.workflowId,token:credential.token};
  if(!cred.workflowId||!cred.token)bad('此项目未配置 PPT 样式探索，请在后台环境配置 ALPHA_SLIDE_STYLE_WORKFLOW_ID 与 TOKEN。');
  const images=[];
  for(const [i,source] of p.refs.entries()){
   const image=await readImage(source,i);
   if(!EXT[image.mime])bad('参考图仅支持 PNG、JPEG 或 WebP。');
   images.push({...image,name:`ref-${i+1}.${EXT[image.mime]}`});
  }
  const refs=[];for(const image of images)refs.push(await upload(image,cred));
  // Library mode draws the styles here; auto mode leaves them to the workflow's concept node.
  const styles=auto?Array.from({length:SLIDE_STYLE_SLOTS},(_,i)=>({id:`auto-${i+1}`,label:''})):pickStyles(library,SLIDE_STYLE_SLOTS,random);
  // One run builds all three styles in independent slots of the same workflow.
  const data=await call({brief:p.brief,refs,palette_json:p.palette?JSON.stringify(p.palette):'',
   ...(auto?{}:Object.fromEntries(styles.map((s,i)=>[`style_${i+1}`,s.doc()]))),...pageSkeletons()},cred);
  const concept=k=>data.outputs?.[k]??data.nodes?.concept?.fields?.[k];

  const id='slidestyle-'+randomUUID(),dir=join(directory,id),base='/api/history/'+id+'/';
  mkdirSync(dir,{recursive:true});
  images.forEach(image=>writeFileSync(join(dir,image.name),image.buf));
  const runError=data.status==='succeeded'?'':(data.error?.message||data.status||'未返回成功状态');
  const candidates=await Promise.all(styles.map(async (style,i)=>{
   const n=i+1,outputs=slotOutputs(data,n),base_c={id:style.id,slot:n,label:style.label||concept(`style_${n}_name`)||outputs.name||`风格 ${n}`,source:auto?concept(`style_${n}_brief`)||'':style.description};
   const written=skeletons.pages.filter(page=>outputs.pages[page.id]);
   if(!written.length)return {...base_c,ok:false,error:'该风格未完成：'+(runError||'没有返回页面。')};
   try{
    const spec=specFromFields(outputs),themeCss=outputs.theme_css||'';
    const assets={},assetFiles=[];
    for(const key of SLIDE_STYLE_ASSETS){
     const file=outputs[key]?.[0];if(!file?.id)continue;
     const image=await optimize(await download(file.id,cred));
     const ext=EXT[image.mime]||'png',name=`${style.id}-${key}.${ext}`;
     writeFileSync(join(dir,name),image.buf);
     assets[key]=`data:${image.mime||'image/png'};base64,${image.buf.toString('base64')}`;
     assetFiles.push({key,file:name,url:base+name});
    }
    writeFileSync(join(dir,`${style.id}-plan.json`),JSON.stringify({style:style.id,...Object.fromEntries(SLIDE_STYLE_PLAN_FIELDS.map(k=>[k,outputs[k]]))},null,2));
    if(outputs.design_md)writeFileSync(join(dir,`${style.id}-DESIGN.md`),outputs.design_md);
    const pages=written.map(page=>{
     const file=`${style.id}-${page.id}.html`;
     writeFileSync(join(dir,file),pageDocument({themeCss,html:outputs.pages[page.id],title:`${spec.name} · ${page.label}`,assets,pageId:page.id}));
     return {id:page.id,label:page.label,file,url:base+file};
    });
    return {...base_c,ok:true,spec,movement:outputs.movement||'',philosophy:outputs.philosophy||'',notes:outputs.page_notes||'',pages,assets:assetFiles,planUrl:base+`${style.id}-plan.json`,...(outputs.design_md?{designMdUrl:base+`${style.id}-DESIGN.md`}:{})};
   }catch(error){
    return {...base_c,ok:false,error:error.message};
   }
  }));
  if(!candidates.some(c=>c.ok))throw Object.assign(Error('PPT 样式探索失败：'+(runError||candidates.map(c=>`${c.label}：${c.error}`).join('；'))),{status:502});
  const out={ok:true,type:'slideStyle',mode,workflowId:cred.workflowId,historyId:id,...(auto?{understanding:concept('understanding')||''}:{}),candidates,elapsedMs:data.elapsed_time_ms,requestId:data.request_id,usage:data.usage};
  writeFileSync(join(dir,'meta.json'),JSON.stringify({...out,id,at:new Date().toISOString(),kind:'slideStyle',projectId:getProjectId(),brief:p.brief||'PPT 样式探索',refs:images.map((image,i)=>({file:image.name,mime:image.mime,title:'参考图 '+(i+1)}))},null,2));
  return out;
 };
}
