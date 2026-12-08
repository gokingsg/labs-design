import { uiError } from '../messages.js';
import { tr } from '../i18n.js';
import {selectedProject} from '../flow/projectSelection.js';
import {normalizeDesignMode,matchesCreativeHistory} from '../../shared/creative.js';
import {fileToDataURL} from '../flow/alphaClient.js';
import {creativeReferences,creativeSignature} from '../flow/creativeReferences.js';
import {useState,useRef} from 'react';
import {useReactFlow,useNodes,useEdges} from '@xyflow/react';
import {creativeBrief,runCreative} from '../flow/creative.js';
import {useLang} from '../i18n.js';
export default function CreativeBody({id,data}) {
 const rf=useReactFlow(),nodes=useNodes(),edges=useEdges(),en=useLang()==='en';
 const fileInput=useRef(null);
 const [error,setError]=useState('');const p=data.params||{},busy=data.status==='running';
 let brief='',inputError='',refs=null,mode='general',valid=false;const result=p.creativeResult;
 try{mode=normalizeDesignMode(p.designMode);brief=creativeBrief(nodes,edges,{id,data});refs=creativeReferences(nodes,edges,{id,data});valid=result?.signature===creativeSignature(brief,p,refs)}catch(e){inputError=e.message}
 const wired=edges.some(e=>e.target===id&&e.targetHandle==='brief');
 const historyCount=(p.creativeHistory||[]).filter(h=>matchesCreativeHistory(h,{mode,projectId:selectedProject(),brief,references:refs?.key})).length;
 async function run(){setError('');const signature=creativeSignature(brief,p,refs);try{await runCreative(rf,id,{force:true})}catch(e){const current=rf.getNode(id);try{if(current&&creativeSignature(creativeBrief(rf.getNodes(),rf.getEdges(),current),current.data.params||{},creativeReferences(rf.getNodes(),rf.getEdges(),current))===signature)setError(e.message);}catch{}}}
 async function upload(files){
  setError('');try {
   const selected=Array.from(files||[]);if(selected.length+(refs?.previews.length||0)>6)throw Error(en?'Use up to 6 reference images.':'参考图合计最多 6 张。');
   if(selected.some(f=>!['image/png','image/jpeg','image/webp','image/gif'].includes(f.type)))throw Error(tr("Choose a PNG, JPEG, WebP, or GIF image.", "请选择 PNG、JPEG、WebP 或 GIF 图片。"));
   const images=await Promise.all(selected.map(f=>fileToDataURL(f)));
   const current=rf.getNodes().find(n=>n.id===id);if(!current)return;
   const next={...current.data.params,images:[...(current.data.params?.images||[]),...images],creativeResult:null};
   creativeReferences(rf.getNodes(),rf.getEdges(),{id,data:{...current.data,params:next}});
   rf.updateNodeData(id,{params:next,status:'idle',output:null});
  }catch(e){setError(e.message)}finally{if(fileInput.current)fileInput.current.value=''}
 }
 return <div className="character-body creative-body nodrag nowheel">
  <label>{en?'Design mode':'设计模式'} <select aria-label={en?'Creative design mode':'创意设计模式'} value={mode} onChange={e=>{setError('');const current=rf.getNode(id);if(current)rf.updateNodeData(id,{params:{...current.data.params,designMode:e.target.value,creativeResult:null},creativeRun:null,status:'idle',output:null});}}><option value="general">{en?'General':'通用'}</option><option value="logo">{en?'Logo':'Logo 设计'}</option></select></label>
   <p className="character-hint">{mode==='logo'?(en?'Prepare a logo-focused brief through the Alpha workflow. Output is a prompt, not a finished logo.':'由 Alpha 工作流整理 Logo 设计需求；输出提示词，不是成品 Logo。'):(en?'Clarify the creative intent and remove repetition. M1 develops the visual concepts.':'优化需求表达与创意意图，合并重复内容，具体画面交给 M1。')}</p>
  {wired?<p className="creative-source">{brief||uiError(inputError)||tr("Enter a brief on the connected node.", "请填写上游 Brief")}</p>:<textarea aria-label={tr("Original creative brief", "创意原始需求")} rows={4} maxLength={2800} disabled={busy} value={p.brief||''} placeholder={en?'Write a brief or connect a Brief node':'填写原始需求，或连接 Brief 文本节点'} onChange={e=>rf.updateNodeData(id,{params:{...p,brief:e.target.value,creativeResult:null},status:'idle',output:null})}/>}
  <p className="character-hint">{brief.length} / 2800 · {en?'Recent ideas remembered':'已记住最近创意'} {historyCount}</p>
  <div className="creative-refs">
   <strong>{en?'Reference images (optional)':'参考图片（可选）'}</strong>
   <p className="character-hint">{en?'Upload here or connect an image node to refs. Up to 6 images total.':'直接上传，或把图片节点连接到 refs，合计最多 6 张。'}</p>
   <input ref={fileInput} type="file" accept="image/png,image/jpeg,image/webp,image/gif" multiple hidden onChange={e=>upload(e.target.files)}/>
   <button className="btn" type="button" disabled={busy||(refs?.previews.length||0)>=6} onClick={()=>fileInput.current?.click()}>{en?'Add reference images':'添加参考图片'}</button>
   <div className="creative-ref-grid">{(p.images||[]).map((url,i)=><div key={i}><img src={url} alt={(en?'Reference ':'参考图 ')+(i+1)}/><button type="button" disabled={busy} aria-label={(en?'Remove reference ':'移除参考图 ')+(i+1)} onClick={()=>rf.updateNodeData(id,{params:{...p,images:p.images.filter((_,j)=>j!==i),creativeResult:null},status:'idle',output:null})}>×</button></div>)}{refs?.previews.filter(r=>!r.local).map((r,i)=><div key={'wired'+i}><img src={r.url} alt={en?'Connected reference':'已连接的参考图'}/></div>)}</div>
  </div>
  <button className="character-run" type="button" onClick={run} disabled={busy||!!inputError||!brief.trim()||brief.length>2800}>{busy?(en?'Exploring…':'正在探索…'):result?(en?'Try another insight':'换个切入点'):(en?'Refine prompt':'优化提示词')}</button>
  {(error||inputError)&&<p role="alert" className="character-error" title={error||inputError}>{uiError(error||inputError)}</p>}
  {valid&&<><strong>{en?'Refined prompt for M1':'优化后交给 M1 的提示词'}</strong><p className="creative-result">{result.m1_prompt}</p></>}
  {result&&!valid&&<p className="character-hint">{en?'Brief, images or design mode changed; explore again.':'需求、参考图或设计模式已变化，请重新探索。'}</p>}
  <p className="character-hint">{en?'Connect prompt to M1’s brief for creative text. Also wire images to M1’s refs if M1 should receive the original images.':'prompt 接到 M1 的 brief，传递创意文字。如需 M1 直接参考原图，也将图片节点接到 M1 的 refs。'}</p>
 </div>;
}
