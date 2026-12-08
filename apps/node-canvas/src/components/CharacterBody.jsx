import { uiError } from '../messages.js';
import { tr } from '../i18n.js';
import { useEffect, useState } from 'react';
import { useReactFlow } from '@xyflow/react';
import { ALPHA_API } from '../flow/alphaClient.js';
import { loadIllustrations, runCharacterReference } from '../flow/illustrations.js';
import { makeNode, nextId } from '../flow/nodeFactory.js';
import { openLightbox } from '../flow/lightbox.js';
import { useLang } from '../i18n.js';

export default function CharacterBody({id,data}) {
  const rf=useReactFlow(),en=useLang()==='en';
  const [catalog,setCatalog]=useState(null),[error,setError]=useState('');
  const p=data.params||{},selected=p.characterIds||[],busy=data.status==='running',result=p.referenceResult;
  useEffect(()=>{let alive=true;loadIllustrations().then(c=>{if(alive)setCatalog(c)}).catch(e=>{if(alive)setError(e.message)});return()=>{alive=false}},[]);
  function patch(change){rf.updateNodeData(id,{params:{...p,...change,referenceResult:null},status:'idle',output:null});setError('')}
  function toggle(cid){const chosen=selected.includes(cid)?selected.filter(c=>c!==cid):[...selected,cid];if(p.selectionMode!=='random'&&chosen.length>6){setError(en?'Select up to 6 people.':'最多选择 6 位人物。');return}patch({characterIds:p.selectionMode==='single'?[cid]:chosen})}
  async function run(){setError('');try{await runCharacterReference(rf,id,{force:true})}catch(e){setError(e.message)}}
  function connect(){
    const from=rf.getNodes().find(n=>n.id===id);if(!from)return;
    const existing=rf.getEdges().find(e=>e.source===id&&rf.getNodes().some(n=>n.id===e.target&&n.data.defId==='io.image'));
    if(existing){rf.setNodes(ns=>ns.map(n=>({...n,selected:n.id===existing.target})));return}
    const node=makeNode('io.image',{x:from.position.x+450,y:from.position.y});
    rf.setNodes(ns=>ns.concat(node));rf.setEdges(es=>es.concat({id:nextId('e'),source:id,sourceHandle:'image',target:node.id,targetHandle:'image'}));
  }
  const actions=[...new Set((catalog?.assets||[]).filter(a=>a.kind==='pose').map(a=>a.action))];
  return <div className="character-body nodrag nowheel">
    <fieldset disabled={busy}>
      <div className="character-mode" role="group" aria-label={en?'Selection mode':'选人方式'}>{[['single',tr("Single", "单选")],['multiple',tr("Multiple", "多选")],['random',tr("Random", "随机")]].map(([mode,label])=><button type="button" key={mode} aria-pressed={p.selectionMode===mode} onClick={()=>patch({selectionMode:mode,characterIds:mode==='single'?selected.slice(0,1):mode==='random'?[]:selected})}>{label}</button>)}</div>
      <div className="character-grid">{catalog?.characters.map(c=><button type="button" key={c.id} className={selected.includes(c.id)?'chosen':''} aria-label={c.name} aria-pressed={selected.includes(c.id)} title={c.avatarNote||c.name} onClick={()=>toggle(c.id)}><img src={ALPHA_API+c.avatarUrl} alt=""/><span>{c.name}</span></button>)}</div>
      {!catalog&&!error&&<p>{en?'Loading characters…':'正在读取人物…'}</p>}
      {p.selectionMode==='random'?<label className="character-row">{en?'Random count':'随机人数'}<input aria-label={en?'Random count':'随机人数'} type="number" min="1" max={Math.min(6,selected.length||16)} value={p.randomCount||1} onChange={e=>patch({randomCount:Number(e.target.value)})}/><small>{en?(selected.length?'From selected people':'From all people'):(selected.length?'从已选人物中抽取':'未圈选时从全部人物抽取')}</small></label>:<p className="character-hint">{en?`${selected.length} selected · up to 6`:`已选 ${selected.length} 位 · 最多 6 位`}</p>}
      <label className="character-row">{en?'Reference':'参考方式'}<select aria-label={en?'Reference mode':'参考方式'} value={p.referenceMode||'sheet'} onChange={e=>patch({referenceMode:e.target.value})}><option value="sheet">{en?'Character template (recommended)':'人物模板（推荐）'}</option><option value="auto">{en?'AI chooses pose':'AI 选择动作角度'}</option><option value="manual">{en?'Choose pose manually':'手动指定动作角度'}</option></select></label>
      {p.referenceMode==='manual'&&<div className="character-row"><select aria-label={en?'Action':'动作'} value={p.action||'Stand'} onChange={e=>patch({action:e.target.value})}>{actions.map(a=><option key={a}>{a}</option>)}</select><select aria-label={en?'View':'角度'} value={p.view||'Front'} onChange={e=>patch({view:e.target.value})}><option value="Front">{en?'Front':'正面'}</option><option value="Side30">{en?'Oblique 30°':'斜侧面 30°'}</option><option value="Side90">{en?'Profile 90°':'侧面 90°'}</option></select></div>}
      <textarea aria-label={en?'Character scene':'人物场景'} rows={2} maxLength={4000} placeholder={en?'e.g. Robert seated in profile, Anna holding a phone. Leave blank to use the connected brief.':'例如：Robert 侧身坐着，Anna 拿手机。留空时使用连入的需求。'} value={p.brief||''} onChange={e=>patch({brief:e.target.value})}/>
      {(p.referenceMode||'sheet')==='sheet'&&<p className="character-hint">{en?'One original sheet per person. M2 uses it for appearance and creates poses from your brief.':'每位人物传入一张原始模板，M2 参考人物形象，按需求创作动作和场景。'}</p>}
      {p.referenceMode==='auto'&&<p className="character-hint">{en?'Selected poses are combined into one reference image for the next node.':'选中的人物姿态会合并为一张参考图，传给下一个节点。'}</p>}
      <button type="button" className="character-run" disabled={!catalog} onClick={run}>{busy?(en?'Choosing…':'正在选择…'):(en?'Prepare references':'准备参考')}</button>
    </fieldset>
    {error&&<p className="character-error" role="alert" title={error}>{uiError(error)}</p>}
    {result&&<><div className="character-results">{result.assets.map((a,i)=><button key={a.id} title={a.name+' · '+a.action+' · '+a.view} onClick={()=>openLightbox({images:result.assets.map(v=>({url:ALPHA_API+v.url,title:v.name+' · '+v.action+' · '+v.view})),index:i,note:result.reason})}><img src={ALPHA_API+a.url} alt={a.name}/><span>{a.name}<br/>{a.kind==='pose-composite'?(en?'Combined reference':'合并参考图'):a.view==='All'?(en?'Character template':'人物模板'):a.view}</span></button>)}</div><p className="character-hint">{result.reason}</p></>}
    <button type="button" className="character-connect" onClick={connect}>{en?'Connect a reference node →':'接入参考图节点 →'}</button>
    <p className="character-hint">{en?'Connect prompt to brief, then image to M2 to create with these characters.':'prompt 接入 brief，image 接入 M2，即可结合人物形象创作。'}</p>
  </div>;
}
