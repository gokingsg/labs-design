import { uiError } from '../messages.js';
import { tr } from '../i18n.js';
import {useEffect,useState} from 'react';
import {useReactFlow,useNodes,useEdges} from '@xyflow/react';
import {loadStyles,runStyleReference,styleBrief} from '../flow/styles.js';
import {ALPHA_API} from '../flow/alphaClient.js';
import {openLightbox} from '../flow/lightbox.js';
import {useLang} from '../i18n.js';
export default function StyleBody({id,data}){
 const rf=useReactFlow(),nodes=useNodes(),edges=useEdges(),en=useLang()==='en';const [catalog,setCatalog]=useState(null),[error,setError]=useState(''),[search,setSearch]=useState(''),[category,setCategory]=useState('');
 const p=data.params||{},result=p.styleResult,busy=data.status==='running';
 useEffect(()=>{loadStyles().then(setCatalog).catch(e=>setError(e.message))},[]);
 const patch=change=>{rf.updateNodeData(id,{params:{...p,...change,styleResult:null},status:'idle',output:null});setError('')};
 const selected=p.elementIds||[],scene=styleBrief(nodes,edges,{id,data});
 const filtered=(catalog?.assets||[]).filter(a=>(!category||a.category===category)&&(`${a.name} ${a.classification} ${a.view}`).toLowerCase().includes(search.toLowerCase()));
 async function run(){setError('');try{await runStyleReference(rf,id,{force:true})}catch(e){setError(e.message)}}
 return <div className="character-body nodrag nowheel style-body"><strong>Sea Illustration</strong><p className="character-hint">{en?'Realistic proportions · solid colors · eye-level composition':'真实比例 · 纯色色块 · 平视构图'} · {catalog?.assets.length||271} PNG</p>
 <details><summary>{en?'Style definition':'查看风格规范'}</summary><ul>{catalog?.rules.filter(r=>r.evidence!=='integration_recommendation').map(r=><li key={r.id}>{r.definition}</li>)}</ul></details>
 <fieldset disabled={busy}><label className="character-row">{en?'Elements':'元素参考'}<select aria-label={tr("Element selection method", "元素参考方式")} value={p.mode||'auto'} onChange={e=>patch({mode:e.target.value})}><option value="auto">{en?'AI selection':'AI 按需求检索'}</option><option value="manual">{en?'Manual selection':'手动选取'}</option><option value="rules">{en?'Style rules only':'仅风格规范'}</option></select></label>
 {p.mode!=='rules'&&<label className="character-row">{en?'Maximum elements':'最多参考元素'}<input aria-label={tr("Maximum reference elements", "最多参考元素")} type="number" min="1" max="6" value={p.limit||3} onChange={e=>patch({limit:Number(e.target.value)})}/></label>}
 <textarea rows={2} maxLength={4000} aria-label={tr("Additional style and scene details", "风格场景补充")} placeholder={en?'Connect prompt to brief, or describe the scene here':'将 prompt 接入 brief，或在此填写场景需求'} value={p.brief||''} onChange={e=>patch({brief:e.target.value})}/>
 {scene&&<p className="style-brief">{scene}</p>}
 {p.mode==='manual'&&<><select aria-label={tr("Element category", "元素分类")} value={category} onChange={e=>setCategory(e.target.value)}><option value="">{en?'All categories':'全部分类'}</option>{[...new Set(catalog?.assets.map(a=>a.category)||[])].map(c=><option key={c}>{c}</option>)}</select><input aria-label={tr("Search elements", "搜索元素")} placeholder={tr("Search by English element name", "搜索英文元素名")} value={search} onChange={e=>setSearch(e.target.value)}/><p>{en?'Selected':'已选'} {selected.length} / {p.limit||3}</p><div className="style-library-grid">{filtered.map(a=><button type="button" key={a.id} className={selected.includes(a.id)?'chosen':''} title={a.name+' · '+a.view} aria-pressed={selected.includes(a.id)} onClick={()=>{const ids=selected.includes(a.id)?selected.filter(v=>v!==a.id):[...selected,a.id];if(ids.length>(p.limit||3)){setError(tr("The reference element limit has been reached.", "已达到参考元素上限。"));return}patch({elementIds:ids})}}><img loading="lazy" src={ALPHA_API+a.url} alt=""/><span>{a.name} · {a.view}</span></button>)}</div></>}
 <button type="button" className="character-run" disabled={!catalog} onClick={run}>{busy?(en?'Selecting…':'正在检索…'):(en?'Prepare style references':'准备风格参考')}</button></fieldset>
 {error&&<p className="character-error" role="alert" title={error}>{uiError(error)}</p>}
 {result&&<><div className="character-results">{result.assets.map((a,i)=><button type="button" key={a.id} onClick={()=>openLightbox({images:result.assets.map(a=>({url:ALPHA_API+a.url,title:a.name+' · '+a.view})),index:i,note:result.reason})}><img src={ALPHA_API+a.url} alt={a.name}/><span>{a.name}</span></button>)}</div><p>{result.reason}</p>{result.missing&&<p className="character-hint">{result.missing}</p>}</>}
 <p className="character-hint">{en?'Connect style to M1 / M2 / Final Enhancement. Image references share 6 slots; characters have priority.':'style 接入 M1 / M2 / 终稿强化的 style。参考图共用6张名额，自动检索优先保留人物。'}</p></div>
}
