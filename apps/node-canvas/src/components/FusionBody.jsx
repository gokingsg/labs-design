import { uiError } from '../messages.js';
import {useState} from 'react';
import {useReactFlow,useStore} from '@xyflow/react';
import {fusionImage,runFusionLive} from '../flow/fusion.js';
import {fileToDataURL} from '../flow/alphaClient.js';
import {resolveNodeOutputImage,continueRefine} from '../flow/realRun.js';
import {getDef,defTitle} from '../flow/registry.js';
import {wouldCycle} from '../flow/engine.js';
import {nextId} from '../flow/nodeFactory.js';
import {useLang} from '../i18n.js';

export default function FusionBody({id,data}) {
  const rf=useReactFlow(),nodes=useStore(s=>s.nodes),edges=useStore(s=>s.edges);
  const [error,setError]=useState('');const lang=useLang(),en=lang==='en';
  const busy=data.status==='running',params=data.params||{},node={id,data};
  const graph=edges.map(e=>({from:e.source,to:e.target}));
  const choices=nodes.filter(n=>n.id!==id&&!wouldCycle(graph,n.id,id)).flatMap(n=>(getDef(n.data.defId)?.ports.out||[]).filter(p=>p.type==='image'&&resolveNodeOutputImage(n,p.name)).map(p=>({node:n,port:p,key:n.id+'::'+p.name})));
  const update=patch=>{const current=rf.getNode(id);if(current)rf.updateNodeData(id,{params:{...current.data.params,value:null,...patch},status:'idle',output:null});};
  const disconnect=role=>rf.setEdges(es=>es.filter(e=>!(e.target===id&&e.targetHandle===role)));
  async function pick(role,file) {
    if(!file)return;setError('');
    if(!['image/png','image/jpeg','image/webp'].includes(file.type)){setError(en?'Choose PNG, JPEG or WebP.':'请选择 PNG、JPEG 或 WebP 图片。');return;}
    try {const url=await fileToDataURL(file,2048,0.92,true);disconnect(role);update({[role]:url});}
    catch(e){setError(e.message);}
  }
  return <div className="node-body fusion-body nodrag nowheel">
    <p className="character-hint">{en?'Choose a background and a foreground subject to blend into one image.':'分别选择背景与前景，融合为一张新图像。'}</p>
    <div className="fusion-inputs">
      {['background','foreground'].map(role=>{
        const label=role==='background'?(en?'Background':'背景图'):(en?'Foreground':'前景图');
        const edge=edges.find(e=>e.target===id&&e.targetHandle===role),img=fusionImage(nodes,edges,node,role);
        return <div className="fusion-input" key={role}>
          <strong>{label}</strong>
          <label className="fusion-picker" aria-label={label}>
            {img?<img src={img.url} alt={label}/>:<span>{en?'Choose image':'点击选图'}</span>}
            <input type="file" accept="image/png,image/jpeg,image/webp" disabled={busy} onChange={e=>{pick(role,e.target.files[0]);e.target.value='';}}/>
          </label>
          <select aria-label={en?label+' source':label+'来源'} disabled={busy} value={edge?edge.source+'::'+edge.sourceHandle:''} onChange={e=>{
            disconnect(role);
            if(e.target.value){const choice=choices.find(c=>c.key===e.target.value);if(choice)rf.setEdges(es=>es.concat({id:nextId('e'),source:choice.node.id,sourceHandle:choice.port.name,target:id,targetHandle:role,type:'default'}));}
            update({});
          }}>
            <option value="">{en?'Uploaded image':'本地上传图片'}</option>
            {edge&&!choices.some(c=>c.key===edge.source+'::'+edge.sourceHandle)&&<option value={edge.source+'::'+edge.sourceHandle}>{en?'Connected source (pending)':'已连接上游（待运行）'}</option>}
            {choices.map(c=><option key={c.key} value={c.key}>{defTitle(getDef(c.node.data.defId),lang)} · {c.node.id.slice(-4)} · {en?c.port.name:(c.port.label||c.port.name)}</option>)}
          </select>
          {img&&<button className="btn" disabled={busy} onClick={()=>{disconnect(role);update({[role]:null});}}>{en?'Clear':'清除'}</button>}
        </div>;
      })}
    </div>
    <textarea className="node-textarea" aria-label={en?'Blending instructions':'融合要求'} rows={3} maxLength={2000} disabled={busy} value={params.instruction||''} placeholder={en?'Optional: place the person on the right, match the soft light…':'融合要求（可选）：如将人物放在右侧，统一柔和光照…'} onChange={e=>update({instruction:e.target.value})}/>
    <button className="btn primary" disabled={busy||!['background','foreground'].every(role=>fusionImage(nodes,edges,node,role))} onClick={async()=>{setError('');try{await runFusionLive(rf,id);}catch(e){setError(e.message);}}}>{busy?(en?'Blending…':'正在融合…'):(en?'Blend images':'融合生成')}</button>
    {data.output?.data?.value?.real&&<button className="btn" onClick={()=>continueRefine(rf,id)}>{en?'Continue refining':'继续精修'}</button>}
    {error&&<p role="alert" className="node-error" title={error}>{uiError(error)}</p>}
  </div>;
}
