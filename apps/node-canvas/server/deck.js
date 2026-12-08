import {mkdirSync,writeFileSync,readFileSync,existsSync} from 'node:fs';
import {join,dirname} from 'node:path';
import {fileURLToPath} from 'node:url';
import {randomUUID} from 'node:crypto';
import deckLayouts from '../shared/deck-layouts.json' with {type:'json'};
import {validateDeckRequest} from '../shared/deck.js';
import {pageDocument} from '../shared/slide-style.js';

const LIBRARY_DIR=join(dirname(fileURLToPath(import.meta.url)),'..','shared','design-md');
const bad=(message,status=400)=>{throw Object.assign(Error(message),{status})};
const EXT={'image/png':'png','image/jpeg':'jpg','image/webp':'webp'};
// The style node's key pages, by the deck layout each one restyles.
const KEY_LAYOUT=Object.fromEntries(deckLayouts.layouts.filter(l=>l.example).map(l=>[l.example,l.id]));
const KINDS=Object.keys(KEY_LAYOUT);
// Content examples every page sees; pages with their own key layout also get that one.
const SHARED_EXAMPLES=['three','kpi'];
const VAR_LIMIT=1900000;
const cleanPage=text=>typeof text==='string'?text.replace(/^\s*```[a-z]*\s*/i,'').replace(/```\s*$/,'').trim():'';
// The style's theme scopes key-page rules by data-page; deck pages carry that name as data-kind instead.
const toKind=css=>css.replace(new RegExp(`data-page=(["']?)(${KINDS.join('|')})\\1`,'g'),'data-kind="$2"');

// The selected style as the style node saved it: plan fields, DESIGN.md, key pages and the cover image.
export function loadStyle({historyId,direction},findFile){
 const read=file=>{const path=findFile(historyId,file);return path?readFileSync(path):null;};
 const meta=read('meta.json');if(!meta)bad('找不到上游样式的生成记录，请重新运行 PPT 样式节点。');
 const candidate=JSON.parse(meta).candidates?.find(c=>c.id===direction&&c.ok);
 const planBuf=read(`${direction}-plan.json`);if(!candidate||!planBuf)bad('上游选用的风格不可用，请在样式节点重新选用。');
 const plan=JSON.parse(planBuf);
 const libraryDoc=join(LIBRARY_DIR,`${direction}.md`);
 const designMd=plan.design_md||read(`${direction}-DESIGN.md`)?.toString('utf8')||(existsSync(libraryDoc)?readFileSync(libraryDoc,'utf8'):'');
 const examples={};
 for(const kind of KINDS){
  const html=read(`${direction}-${kind}.html`)?.toString('utf8');if(!html)continue;
  // Back to the page body, with an inlined cover image turned back into its variable.
  const body=(html.match(/<body>([\s\S]*)<\/body>/)?.[1]||'').replace(/url\("data:[^"]+"\)/g,'var(--asset-hero)');
  examples[kind]=toKind(body);
 }
 let hero=null;
 for(const ext of ['jpg','png','webp']){const buf=read(`${direction}-hero.${ext}`);if(buf){hero={buf,mime:ext==='jpg'?'image/jpeg':'image/'+ext};break;}}
 return {name:candidate.spec?.name||candidate.label||direction,label:candidate.label||'',spec:candidate.spec||null,designMd,pageNotes:plan.page_notes||'',themeCss:toKind(plan.theme_css||''),examples,hero};
}

const dataUrl=image=>`data:${image.mime};base64,${Buffer.from(image.buf).toString('base64')}`;

// All pages in one self-contained file: the theme once, each page's scoped styles with its section.
function deckDocument({themeCss,pages,title,assets}){
 let css=themeCss,body=pages.map(p=>p.html).join('\n');const vars=[];
 for(const [key,value] of Object.entries(assets)){
  if(!css.includes('--asset-'+key)&&!body.includes('--asset-'+key))continue;
  const url=`url("${value}")`;
  if(url.length<VAR_LIMIT)vars.push(`--asset-${key}:${url}`);
  else{const re=new RegExp(`var\\(\\s*--asset-${key}\\s*\\)`,'g');css=css.replace(re,url);body=body.replace(re,url);}
 }
 const csp="default-src 'none'; img-src data:; style-src 'unsafe-inline'; font-src data:";
 return `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="${csp}"><meta name="viewport" content="width=1008"><title>${title.replace(/[<&"]/g,'')}</title><style>html,body{margin:0;padding:0}body{background:#1d1d1f;display:flex;flex-direction:column;align-items:center;gap:24px;padding:24px 0}.slide{position:relative;width:960px;height:540px;overflow:hidden;box-sizing:border-box;flex:none}${vars.length?`:root{${vars.join(';')}}`:''}${css}</style></head><body>${body}</body></html>`;
}

export function createDeckService({credential,findFile,readImage,upload,call,optimize=async image=>image,directory,getProjectId}){
 return async function deck(payload={}){
  let p;try{p=validateDeckRequest(payload);}catch(error){bad(error.message);}
  const cred={workflowId:credential.workflowId,token:credential.token};
  if(!cred.workflowId||!cred.token)bad('此项目未配置整套 PPT 生成，请在后台环境配置 ALPHA_DECK_WORKFLOW_ID 与 TOKEN。');
  const style=loadStyle(p.style,findFile);
  // Logo keeps its own format (transparency); content images are compressed like the cover.
  const images=[];
  if(p.logo){const logo=await readImage(p.logo,0);if(!EXT[logo.mime])bad('Logo 仅支持 PNG、JPEG 或 WebP。');images.push({...logo,key:'logo'});}
  for(const [i,source] of p.attachments.entries()){
   const image=await optimize(await readImage(source,i+1));
   if(!EXT[image.mime])bad('图片附件仅支持 PNG、JPEG 或 WebP。');
   images.push({...image,key:`img-${i+1}`});
  }
  const files=[];
  for(const image of images)files.push(await upload({...image,name:`${image.key}.${EXT[image.mime]}`},cred));
  const assetsJson={hero:!!style.hero,logo:!!p.logo,images:images.filter(i=>i.key!=='logo').map(i=>i.key),attached_in_order:images.map(i=>i.key)};
  const examples=Object.fromEntries(Object.entries(style.examples).map(([kind,html])=>[KEY_LAYOUT[kind],html]));
  const data=await call({
   brief:p.brief,page_count:p.pageCount,files,assets_json:JSON.stringify(assetsJson),
   style_name:style.name,design_md:style.designMd,page_notes:style.pageNotes,theme_css:style.themeCss,
   style_examples:SHARED_EXAMPLES.filter(k=>style.examples[k]).map(k=>`<!-- ${k} -->\n${style.examples[k]}`).join('\n\n'),
   examples_json:JSON.stringify(examples)
  },cred);
  const out=data.outputs||{};
  if(data.status!=='succeeded'||!Array.isArray(out.pages))bad('整套 PPT 生成失败：'+(data.error?.message||data.status||'没有返回页面。'),502);
  // plan and review arrive as JSON strings from the workflow's parser nodes (objects in older versions).
  const json=v=>{if(typeof v!=='string')return v||null;try{return JSON.parse(v);}catch{return null;}};
  const plan=json(out.plan),review=json(out.review),planPages=plan?.pages||[];
  // The director's verdict per page; drafts are kept so a revised page can be compared with its first version.
  const verdictOf=i=>review?.pages?.find(v=>Number(v.n)===i+1)||review?.pages?.[i]||null;
  const drafts=Array.isArray(out.drafts)?out.drafts:[];

  const id='deck-'+randomUUID(),dir=join(directory,id),base='/api/history/'+id+'/';
  mkdirSync(dir,{recursive:true});
  const assets={};
  if(style.hero)assets.hero=dataUrl(style.hero);
  for(const image of images)assets[image.key]=dataUrl(image);
  const title=out.deck_title||style.name;
  const pages=out.pages.map((text,i)=>{
   const html=cleanPage(text),draft=cleanPage(drafts[i]),v=verdictOf(i);
   return {id:'p'+String(i+1).padStart(2,'0'),html,draft:draft&&draft!==html?draft:'',layout:planPages[i]?.layout||'',title:planPages[i]?.title||'',
    ...(v?{review:{score:Number(v.score)||null,verdict:v.verdict==='revise'?'revise':'keep',issues:String(v.issues||'')}}:{})};
  }).filter(page=>page.html);
  if(!pages.length)bad('整套 PPT 生成失败：没有返回页面。',502);
  const pageFiles=pages.map(page=>{
   const file=`${page.id}.html`;
   writeFileSync(join(dir,file),pageDocument({themeCss:style.themeCss,html:page.html,title:`${title} · ${page.id}`,assets,pageId:page.id}));
   const draft=page.draft?`${page.id}.draft.html`:'';
   if(draft)writeFileSync(join(dir,draft),pageDocument({themeCss:style.themeCss,html:page.draft,title:`${title} · ${page.id} · 初稿`,assets,pageId:page.id}));
   return {id:page.id,layout:page.layout,title:page.title,file,url:base+file,...(page.review?{review:page.review}:{}),...(draft?{draftUrl:base+draft}:{})};
  });
  writeFileSync(join(dir,'deck.html'),deckDocument({themeCss:style.themeCss,pages,title,assets}));
  writeFileSync(join(dir,'plan.json'),JSON.stringify({title,plan,review,assets:assetsJson},null,2));
  const scores=pageFiles.map(p=>p.review?.score).filter(Number.isFinite);
  const result={ok:true,type:'deck',workflowId:cred.workflowId,historyId:id,title,style:{name:style.name,label:style.label,historyId:p.style.historyId,direction:p.style.direction},
   pages:pageFiles,...(review?{review:{notes:String(review.deck_notes||''),revised:pageFiles.filter(p=>p.draftUrl).length,flagged:pageFiles.filter(p=>p.review?.verdict==='revise').length,average:scores.length?Math.round(scores.reduce((a,b)=>a+b,0)/scores.length*10)/10:null}}:{}),deckUrl:base+'deck.html',planUrl:base+'plan.json',elapsedMs:data.elapsed_time_ms,requestId:data.request_id,usage:data.usage,...(data.timing?{timing:data.timing}:{})};
  writeFileSync(join(dir,'meta.json'),JSON.stringify({...result,id,at:new Date().toISOString(),kind:'deck',projectId:getProjectId(),brief:p.brief.slice(0,200)},null,2));
  return result;
 };
}
