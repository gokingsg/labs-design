import { uiError } from '../messages.js';
import { tr } from '../i18n.js';
import {useEffect,useRef,useState,useSyncExternalStore} from 'react';
import {createPortal} from 'react-dom';
import {useReactFlow,useStore} from '@xyflow/react';
import {selectedProject,subscribeProject} from '../flow/projectSelection.js';
import {assetUrl} from '../flow/serviceClient.js';
import {slideStyleInputs,slideStyleSignature,runSlideStyleLive,selectSlideStyle} from '../flow/slideStyle.js';
import {SLIDE_STYLE_LIMITS} from '../../shared/slide-style.js';
import {useLang} from '../i18n.js';

// Cross-origin subframes are blocked in some shells, so pages are fetched and shown via srcdoc.
const pageCache=new Map();
const loadPage=url=>{if(!pageCache.has(url))pageCache.set(url,fetch(url).then(r=>{if(!r.ok)throw Error();return r.text();}).catch(e=>{pageCache.delete(url);throw e;}));return pageCache.get(url);};

// Pages are untrusted model HTML: empty sandbox (unique origin, no scripts) plus the page's own CSP.
export function PageFrame({page,scale}){
 const url=assetUrl(page),[html,setHtml]=useState(null);
 useEffect(()=>{let live=true;setHtml(null);loadPage(url).then(t=>live&&setHtml(t),()=>live&&setHtml(''));return()=>{live=false};},[url]);
 return <div className="slide-thumb" style={{width:960*scale,height:540*scale}}>
  {html?<iframe title={page.label} srcDoc={html} sandbox="" style={{transform:`scale(${scale})`}}/>:<span className="slide-thumb-state">{html===''?'!':''}</span>}
 </div>;
}

export const Swatches=({palette})=><div className="slide-style-swatches">{palette.map((c,i)=><span key={i} title={`${c.role} ${c.hex}\n${c.usage}`} style={{background:c.hex}}/>)}</div>;

// The full-size page scales down to whatever room the overlay leaves.
export function FitStage({page}){
 const ref=useRef(null),[scale,setScale]=useState(0.5);
 useEffect(()=>{const el=ref.current;if(!el)return;const fit=()=>setScale(Math.min(1,(el.clientWidth-48)/960,(el.clientHeight-48)/540));fit();const ro=new ResizeObserver(fit);ro.observe(el);return()=>ro.disconnect();},[]);
 return <div className="slide-style-stage" ref={ref}><PageFrame page={page} scale={Math.max(0.2,scale)}/></div>;
}

// Details live in the overlay so the node itself stays short.
function Preview({candidate,start,selected,busy,en,onSelect,onClose}){
 const [index,setIndex]=useState(start),page=candidate.pages[index],{spec}=candidate,type=spec.typography;
 return createPortal(<div className="presentation-overlay slide-style-overlay" role="dialog" aria-modal="true" aria-label={en?'Key page preview':'关键页预览'}>
  <header><strong>{spec.name}</strong><span className="chip" title={candidate.source||''}>{candidate.label}</span>
   <nav>{candidate.pages.map((p,i)=><button key={p.id} className={'btn'+(i===index?' primary':'')} onClick={()=>setIndex(i)}>{p.label}</button>)}</nav>
   <button className="btn primary" disabled={busy||selected} onClick={onSelect}>{selected?(en?'Selected':'已选用'):(en?'Use this style':'选用')}</button>
   <a className="btn" href={assetUrl(page)+'?download=1'} download={page.file}>{en?'Download HTML':'下载 HTML'}</a>
   {candidate.designMdUrl&&<a className="btn" href={assetUrl({url:candidate.designMdUrl})} target="_blank" rel="noreferrer">DESIGN.md</a>}
   <button className="btn" onClick={onClose}>{en?'Close':'关闭'}</button></header>
  <div className="slide-style-info">
   <Swatches palette={spec.palette}/>
   <p><b>{candidate.movement||spec.name}</b>　{type.heading.family} / {type.body.family}{type.heading.note?`（${type.heading.note}）`:''}</p>
   {candidate.philosophy&&<p className="clamp" title={candidate.philosophy}>{candidate.philosophy}</p>}
   {candidate.notes&&<p className="clamp" title={candidate.notes}>{candidate.notes}</p>}
  </div>
  <FitStage page={page}/>
 </div>,document.body);
}

function Tile({candidate,selected,busy,en,onSelect,onPreview}){
 const label=candidate.label||candidate.id;
 if(!candidate.ok)return <div className="slide-style-tile failed" title={candidate.error}><div className="slide-style-tile-empty">{en?'Failed':'未通过'}</div><small>{label}</small></div>;
 return <div className={'slide-style-tile'+(selected?' selected':'')}>
  <button className="slide-style-cover" title={en?'Inspect pages':'放大预览'} onClick={()=>onPreview(0)}><PageFrame page={candidate.pages[0]} scale={1/9}/></button>
  <small title={candidate.movement||''}>{label} · {candidate.spec.name}</small>
  <Swatches palette={candidate.spec.palette}/>
  <button className={'btn'+(selected?' primary':'')} disabled={busy||selected} onClick={onSelect}>{selected?(en?'Selected':'已选用'):(en?'Use':'选用')}</button>
 </div>;
}

export default function SlideStyleBody({id,data}){
 const rf=useReactFlow(),nodes=useStore(s=>s.nodes),edges=useStore(s=>s.edges),en=useLang()==='en';
 const project=useSyncExternalStore(subscribeProject,selectedProject);
 const p=data.params||{},busy=data.status==='running',[error,setError]=useState(''),[preview,setPreview]=useState(null);
 let inputs,inputError='';try{inputs=slideStyleInputs(nodes,edges,{id,data});}catch(e){inputError=e.message;}
 const result=p.slideStyleResult,valid=!!inputs&&result?.signature===slideStyleSignature(inputs,project);
 const wired=edges.some(e=>e.target===id&&e.targetHandle==='brief');
 const ready=inputs&&(inputs.brief||inputs.refs.length);
 const chosen=result?.candidates.find(c=>c.ok&&c.id===p.selectedDirection);
 const open=(candidate,page=0)=>setPreview({candidate,page});
 return <div className="node-body presentation-body slide-style-body nodrag nowheel">
  <textarea aria-label={tr("Style description", "风格描述")} className="node-textarea" rows={2} maxLength={SLIDE_STYLE_LIMITS.brief} disabled={busy||wired} value={wired?inputs?.brief||'':p.brief||''}
   placeholder={en?'Optional: mood, audience, things to avoid. Or wire a text input.':'可选：想要的感觉、使用场景、需要避免的元素；也可连接文本输入'}
   onChange={e=>rf.updateNodeData(id,{params:{...rf.getNode(id).data.params,brief:e.target.value}})}/>
  <div className="presentation-inputs"><small>{en?'References':'参考图'} · {inputs?.refs.length||0}/{SLIDE_STYLE_LIMITS.refs}　{en?'Palette':'色板'} · {inputs?.palette?(en?'connected':'已连接'):(en?'optional':'可选')}</small>
   {inputs?.refs.map((r,i)=><img key={i} src={r.url} alt={tr("Reference image", "参考图")+(i+1)}/>)}</div>
  {inputError&&<p role="alert" className="node-error" title={inputError}>{uiError(inputError)}</p>}
  <button className="btn primary" disabled={busy||!!inputError||!ready}
   title={en?'Draws 3 random styles from a library of 74 design systems and applies them to 6 key pages of the Sea template; only the cover uses a generated image. Output is HTML, not editable PPTX.':'从 74 个设计系统风格库随机抽 3 个，迁移到 Sea 模版的 6 个关键页；只有封面生图。输出为 HTML，不是可编辑 PPTX。'}
   onClick={async()=>{setError('');try{await runSlideStyleLive(rf,id);}catch(e){setError(e.message);}}}>
   {busy?(en?'Exploring 3 styles…':'正在生成 3 个风格…'):(en?'Explore styles':'生成样式方案')}</button>
  {result&&<section className={'presentation-result'+(!valid?' stale':'')}>
   {!valid&&<small>{en?'Inputs changed since this run.':'输入已变化，以下为上一次结果。'}</small>}
   {result.understanding&&<p className="character-hint slide-style-understanding" title={result.understanding}>{en?'Reading: ':'需求理解：'}{result.understanding}</p>}
   <div className="slide-style-tiles">{result.candidates.map(c=><Tile key={c.id} candidate={c} en={en} busy={busy||!valid} selected={c.id===p.selectedDirection}
    onSelect={()=>selectSlideStyle(rf,id,c.id)} onPreview={()=>open(c)}/>)}</div>
   {chosen&&<div className="slide-style-strip" title={en?'Pages of the selected style':'已选方向的 6 个关键页'}>
    {chosen.pages.map((pg,i)=><button key={pg.id} title={pg.label} onClick={()=>open(chosen,i)}><PageFrame page={pg} scale={1/18}/></button>)}</div>}
  </section>}
  {error&&<p role="alert" className="node-error" title={error}>{uiError(error)}</p>}
  {preview&&<Preview candidate={preview.candidate} start={preview.page} en={en} busy={busy||!valid} selected={preview.candidate.id===p.selectedDirection}
   onSelect={()=>selectSlideStyle(rf,id,preview.candidate.id)} onClose={()=>setPreview(null)}/>}
 </div>;
}
