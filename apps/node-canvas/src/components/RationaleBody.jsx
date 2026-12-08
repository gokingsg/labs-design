import { uiError } from '../messages.js';
import { tr } from '../i18n.js';
import {useEffect,useState,useSyncExternalStore} from 'react';
import {useReactFlow,useStore} from '@xyflow/react';
import {fileToDataURL,listHistory} from '../flow/alphaClient.js';
import {assetSource,service} from '../flow/serviceClient.js';
import {selectedProject,subscribeProject} from '../flow/projectSelection.js';
import {rationaleImage,rationaleSignature,runRationaleLive} from '../flow/rationale.js';
import {getDef,defTitle} from '../flow/registry.js';
import {resolveNodeOutputImage} from '../flow/realRun.js';
import {wouldCycle} from '../flow/engine.js';
import {nextId} from '../flow/nodeFactory.js';
import {useLang} from '../i18n.js';
export default function RationaleBody({id,data}){
 const rf=useReactFlow(),nodes=useStore(s=>s.nodes),edges=useStore(s=>s.edges),en=useLang()==='en';
 const project=useSyncExternalStore(subscribeProject,selectedProject),p=data.params||{},busy=data.status==='running';
 const [history,setHistory]=useState([]),[error,setError]=useState(''),[mode,setMode]=useState(''),[copied,setCopied]=useState(0);
 const image=rationaleImage(nodes,edges,{id,data}),signature=rationaleSignature(image,p.context||'',project);
 const result=p.rationaleResult,valid=result?.signature===signature;
 useEffect(()=>{if(!copied)return;const timer=setTimeout(()=>setCopied(0),1500);return()=>clearTimeout(timer);},[copied]);
 useEffect(()=>{setCopied(0);},[signature,result?.text,busy]);
 const parts=result?.text?.trim().split(/\n\s*\n/)||[],hasTitle=parts.length===4&&!parts[0].includes('\n')&&parts[0].split(/\s+/).length<=10;
 const edge=edges.find(e=>e.target===id&&e.targetHandle==='image');
 const choices=nodes.filter(n=>n.id!==id&&resolveNodeOutputImage(n)&&getDef(n.data.defId)?.ports.out.some(p=>p.type==='image')&&!wouldCycle(edges.map(e=>({from:e.source,to:e.target})),n.id,id));
 const update=patch=>{const n=rf.getNode(id);rf.updateNodeData(id,{params:{...n.data.params,...patch},status:'idle',output:null});setCopied(0);};
 const disconnect=()=>rf.setEdges(es=>es.filter(e=>!(e.target===id&&e.targetHandle==='image')));
 useEffect(()=>{let live=true;setHistory([]);listHistory().then(items=>{if(live)setHistory(items.flatMap(i=>i.candidates.map(c=>({...c,label:(i.brief||i.kind||'Image').slice(0,40)+' · '+(c.title||c.id)}))));});return()=>{live=false;};},[project]);
 useEffect(()=>{let live=true;setMode('');if(image)service('/api/rationale/context',{image:image.kind==='data'?image.url:image.source}).then(r=>{if(live)setMode(r.sourceMode);}).catch(()=>{if(live)setMode('unknown');});return()=>{live=false;};},[signature]);
 async function upload(file){if(!file)return;try{if(!['image/png','image/jpeg','image/webp'].includes(file.type))throw Error(tr("Choose a PNG, JPEG, or WebP image.", "请选择 PNG、JPEG 或 WebP"));const url=await fileToDataURL(file,2048,.92,true);disconnect();update({image:{url,kind:'data'}});setError('');}catch(e){setError(e.message);}}
 return <div className="node-body rationale-body nodrag nowheel">
 <p className="character-hint">{en?'A clear English explanation for non-designers.':'用易懂的英文介绍设计，让非专业读者也能理解。'}</p>
 <label className="fusion-picker"><span>{en?'Choose / upload image':'选择／上传图片'}</span>{image&&<img src={image.url} alt={en?'Selected image':'所选图片'}/>}<input aria-label={tr("Image for the design rationale", "设计说明图片")} type="file" accept="image/png,image/jpeg,image/webp" disabled={busy} onChange={e=>{upload(e.target.files[0]);e.target.value='';}}/></label>
 <select aria-label={tr("Image source on canvas", "画布图片来源")} disabled={busy} value={edge?.source||''} onChange={e=>{disconnect();if(e.target.value){const n=nodes.find(n=>n.id===e.target.value);rf.setEdges(es=>es.concat({id:nextId('e'),source:n.id,sourceHandle:getDef(n.data.defId).ports.out.find(p=>p.type==='image').name,target:id,targetHandle:'image'}));}update({});}}><option value="">{en?'Uploaded / historical image':'上传／历史图片'}</option>{edge&&!choices.some(n=>n.id===edge.source)&&<option value={edge.source}>{tr("Connected source (waiting to run)", "已连接上游（待运行）")}</option>}{choices.map(n=><option key={n.id} value={n.id}>{defTitle(getDef(n.data.defId),en?'en':'zh')} · {n.id.slice(-4)}</option>)}</select>
 <select aria-label={tr("Choose an image from history", "选择历史图片")} disabled={busy} value="" onChange={e=>{const c=history[Number(e.target.value)];if(c){disconnect();update({image:{url:c.url,kind:'asset',source:assetSource(c)}});}}}><option value="">{en?'Choose from history…':'从历史记录选图…'}</option>{history.map((c,i)=><option key={i} value={i}>{c.label}</option>)}</select>
 {image&&<small>{mode==='original_prompt'?(en?'Original prompt + current image':'首次提示词＋当前画面'):mode==='original_brief'?(en?'Original brief + current image':'原始需求＋当前画面（旧记录未保存首次提示词）'):mode==='image_only'?(en?'Current image only':'依据当前画面'):mode==='unknown'?tr("Source information is unavailable", "来源信息暂不可用"):tr("Reading image source…", "正在读取图片来源…")}</small>}
 <textarea className="node-textarea" rows={3} maxLength={2000} disabled={busy} aria-label={tr("Additional context", "补充背景")} placeholder={en?'Optional context, such as purpose or message':'补充背景（可选）：例如用途、希望传达的信息'} value={p.context||''} onChange={e=>update({context:e.target.value})}/>
 <button className="btn primary" disabled={busy||!image} onClick={async()=>{setError('');try{await runRationaleLive(rf,id);}catch(e){setError(e.message);}}}>{busy?(en?'Writing…':'正在生成…'):(en?'Generate English rationale':'生成英文设计说明')}</button>
 {result&&<><small>{valid?(en?'Short title · 100–150 words':'简明标题 · 正文 100–150 词'):(en?'Inputs changed — regenerate before use.':'图片、背景或项目已变化，请重新生成。')}</small><div className="rationale-result" style={{opacity:valid?1:.5}}>{hasTitle?<><strong className="rationale-title">{parts[0]}</strong>{parts.slice(1).join('\n\n')}</>:result.text}</div><button className="btn" disabled={!valid||busy} onClick={async()=>{try{await navigator.clipboard.writeText(result.text);setError('');setCopied(count=>count+1);}catch{setCopied(0);setError(en?'Select the text to copy it.':'请选中文字手动复制。');}}}>{copied?(en?'Copied':'已复制'):(en?'Copy English text':'复制英文说明')}</button></>}
 {error&&<p role="alert" className="node-error" title={error}>{uiError(error)}</p>}
 </div>;
}
