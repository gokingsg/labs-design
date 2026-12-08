import { uiError } from '../messages.js';
import { tr } from '../i18n.js';
import {useState,useSyncExternalStore} from 'react';
import {createPortal} from 'react-dom';
import {selectedProject,subscribeProject} from '../flow/projectSelection.js';
import {useReactFlow,useStore} from '@xyflow/react';
import {presentationInputs,presentationSignature,runPresentationLive} from '../flow/presentation.js';
import {assetUrl} from '../flow/serviceClient.js';
import {DECK_LIMITS} from '../../shared/deck.js';
import {useLang} from '../i18n.js';
import {PageFrame,FitStage,Swatches} from './SlideStyleBody.jsx';

function DeckPreview({result,start,en,onClose}){
 const [index,setIndex]=useState(start),[draft,setDraft]=useState(false),page=result.pages[index],review=page.review;
 const shown=draft&&page.draftUrl?{...page,id:page.id+'-draft',url:page.draftUrl}:page;
 const label=(p,i)=>`${i+1}${p.title?' · '+p.title:''}`;
 return createPortal(<div className="presentation-overlay slide-style-overlay" role="dialog" aria-modal="true" aria-label={en?'Deck preview':'整套预览'}>
  <header><strong>{result.title}</strong><span className="chip">{result.style?.name}</span>
   <nav className="deck-nav">{result.pages.map((p,i)=><button key={p.id} title={label(p,i)+(p.layout?`\n${p.layout}`:'')} className={'btn'+(i===index?' primary':'')+(p.draftUrl?' revised':'')} onClick={()=>{setIndex(i);setDraft(false);}}>{i+1}</button>)}</nav>
   {page.draftUrl&&<button className={'btn'+(draft?' primary':'')} onClick={()=>setDraft(!draft)}>{draft?(en?'Showing draft':'正在看初稿'):(en?'Compare draft':'对比初稿')}</button>}
   <a className="btn" href={assetUrl({url:result.deckUrl})} target="_blank" rel="noreferrer">{en?'Open deck':'打开整套 HTML'}</a>
   <a className="btn" href={assetUrl({url:result.deckUrl})+'?download=1'} download="deck.html">{en?'Download':'下载 HTML'}</a>
   <button className="btn" onClick={onClose}>{en?'Close':'关闭'}</button></header>
  <div className="slide-style-info"><p><b>{label(page,index)}</b>　{page.layout}{review?`　${en?'Review':'审查'} ${review.score??'–'}/10 · ${review.verdict==='revise'?(en?'revised':'已优化'):(en?'kept':'保留')}`:''}</p>
   {review?.issues&&<p className="clamp deck-issues" title={review.issues}>{review.issues}</p>}</div>
  <FitStage key={shown.id} page={{...shown,label:page.title}}/>
 </div>,document.body);
}

export default function PresentationBody({id,data}){
 const rf=useReactFlow(),nodes=useStore(s=>s.nodes),edges=useStore(s=>s.edges),en=useLang()==='en';
 const project=useSyncExternalStore(subscribeProject,selectedProject);
 const p=data.params||{},busy=data.status==='running',[error,setError]=useState(''),[preview,setPreview]=useState(null);
 const update=patch=>rf.updateNodeData(id,{params:{...rf.getNode(id).data.params,...patch},status:'idle',output:null});
 let inputs,inputError='';try{inputs=presentationInputs(nodes,edges,{id,data});}catch(e){inputError=e.message;}
 const result=p.presentationResult?.type==='deck'?p.presentationResult:null,valid=!!inputs&&result?.signature===presentationSignature(inputs,project);
 const wired=edges.some(e=>e.target===id&&e.targetHandle==='brief');
 return <div className="node-body presentation-body nodrag nowheel">
  <div className="presentation-inputs deck-style">
   {inputs?.style?<><small>{en?'Style':'风格'} · {inputs.style.name}</small><Swatches palette={inputs.style.palette}/></>
    :<small>{en?'Wire a PPT style node and select a style.':'请连接 PPT 样式节点并选用一个风格'}</small>}
  </div>
  <label>{en?'Slides':'总页数'}<input aria-label={tr("Slide count", "PPT 页数")} type="number" min={DECK_LIMITS.minPages} max={DECK_LIMITS.maxPages} disabled={busy} value={p.pageCount||10} onChange={e=>update({pageCount:Number(e.target.value)})}/></label>
  <textarea aria-label={tr("Presentation content", "PPT 演示内容")} className="node-textarea" rows={4} maxLength={DECK_LIMITS.brief} disabled={busy||wired} placeholder={en?'Topic, audience, outline, data and sources. Or wire a text input.':'主题、受众、逐页要点、数据及来源；也可连接文本输入'} value={wired?inputs?.brief||'':p.brief||''} onChange={e=>update({brief:e.target.value})}/>
  <div className="presentation-inputs"><small>Logo · {inputs?.logo?'1':(en?'optional':'可选')}　{en?'Images':'图片'} · {inputs?.attachments.length||0}/{DECK_LIMITS.attachments}</small>{inputs?.logo&&<img src={inputs.logo.url} alt="Logo"/>}{inputs?.attachments.map((a,i)=><img key={i} src={a.url} alt={tr("Image", "图片")+(i+1)}/>)}</div>
  {inputError&&<p role="alert" className="node-error" title={inputError}>{uiError(inputError)}</p>}
  <button className="btn primary" disabled={busy||!!inputError||!inputs?.brief?.trim()||!inputs?.style}
   title={en?'Picks a layout per slide from the 52 Sea template layouts and builds every slide in the upstream style. Output is HTML, not editable PPTX.':'按页数从 Sea 模版 52 个版式中逐页选版式，按上游风格生成每一页。输出为 HTML，不是可编辑 PPTX。'}
   onClick={async()=>{setError('');try{await runPresentationLive(rf,id);}catch(e){setError(e.message);}}}>
   {busy?(en?'Building the deck…':'正在生成整套…'):(en?'Generate full deck':'生成整套幻灯片')}</button>
  {result&&<section className={'presentation-result'+(!valid?' stale':'')}>
   <small>{valid?`${result.title} · ${result.pages.length} ${en?'slides':'页'}`:(en?'Inputs changed since this run.':'输入已变化，以下为上一次结果。')}</small>
   {result.review&&<small className="deck-review" title={result.review.notes}>{en?`Review: ${result.review.revised}/${result.pages.length} revised · avg ${result.review.average??'–'}/10`:`审查：优化 ${result.review.revised}/${result.pages.length} 页 · 初稿均分 ${result.review.average??'–'}`}</small>}
   <div className="slide-style-strip deck-strip">{result.pages.map((pg,i)=><button key={pg.id} className={pg.draftUrl?'revised':''} title={`${i+1} · ${pg.title}${pg.review?`\n${en?'Review':'审查'} ${pg.review.score}/10${pg.draftUrl?(en?' · revised':' · 已优化'):''}`:''}`} onClick={()=>setPreview(i)}><PageFrame page={{...pg,label:pg.title}} scale={1/18}/></button>)}</div>
   <div className="deck-actions"><button className="btn" onClick={()=>setPreview(0)}>{en?'Preview':'预览'}</button><a className="btn" href={assetUrl({url:result.deckUrl})+'?download=1'} download="deck.html">{en?'Download HTML':'下载整套 HTML'}</a></div>
  </section>}
  {error&&<p role="alert" className="node-error" title={error}>{uiError(error)}</p>}
  {preview!==null&&result&&<DeckPreview result={result} start={preview} en={en} onClose={()=>setPreview(null)}/>}
 </div>;
}
