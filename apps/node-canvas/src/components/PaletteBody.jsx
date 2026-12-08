import { uiError } from '../messages.js';
import { tr } from '../i18n.js';
import {useState,useSyncExternalStore} from 'react';
import {useReactFlow,useStore} from '@xyflow/react';
import {fileToDataURL} from '../flow/alphaClient.js';
import {selectedProject,subscribeProject} from '../flow/projectSelection.js';
import {paletteImage,validPaletteResult,runPaletteLive,updatePaletteColor} from '../flow/palette.js';
import {useLang} from '../i18n.js';
function ColorEditor({color,index,busy,onChange,en}) {
  const [draft,setDraft]=useState(color.hex),[error,setError]=useState('');
  const change=patch=>{try{onChange(patch);setError('');}catch(e){setError(e.message);}};
  return <div style={{display:'grid',gridTemplateColumns:'36px 1fr 90px',gap:8,alignItems:'center',margin:'10px 0'}}>
    <input type="color" aria-label={(en?'Color ':'颜色 ')+(index+1)} value={color.hex} disabled={busy} style={{width:36,height:36,padding:0,border:0}} onChange={e=>{setDraft(e.target.value.toUpperCase());change({hex:e.target.value});}}/>
    <input aria-label={'HEX '+(index+1)} value={draft} disabled={busy} maxLength={7} onChange={e=>setDraft(e.target.value)} onBlur={()=>{try{onChange({hex:draft});setError('');}catch(e){setError(e.message);setDraft(color.hex);}}} onKeyDown={e=>{if(e.key==='Enter')e.currentTarget.blur();}} style={{minWidth:0,width:'100%'}}/>
    <select aria-label={(en?'Role ':'角色 ')+(index+1)} value={color.role} disabled={busy} onChange={e=>change({role:e.target.value})}><option value="primary">{en?'Primary':'主色'}</option><option value="secondary">{en?'Secondary':'辅助色'}</option></select>
    <small style={{gridColumn:'2 / -1'}}>{color.synthetic?(en?'Suggested tone (not observed)':'补充色阶（非原图观测色）'):(Math.round(color.weight*100)+'% '+(en?'sampled pixels':'采样像素'))}{error&&<span role="alert"> · {uiError(error)}</span>}</small>
  </div>;
}
export default function PaletteBody({id,data}) {
  const rf=useReactFlow(),nodes=useStore(s=>s.nodes),edges=useStore(s=>s.edges),en=useLang()==='en';
  const project=useSyncExternalStore(subscribeProject,selectedProject),[error,setError]=useState('');
  const node={id,data},image=paletteImage(nodes,edges,node),result=validPaletteResult(nodes,edges,node,project),saved=data.params?.paletteResult,busy=data.status==='running';
  async function upload(file) {
    if(!file)return;
    try{
      if(!['image/png','image/jpeg','image/webp'].includes(file.type))throw Error(tr("Choose a PNG, JPEG, or WebP image.", "请选择 PNG、JPEG 或 WebP 图片。"));
      if(file.size>20*1024*1024)throw Error(tr("Choose an image no larger than 20 MB.", "图片不得超过 20 MB。"));
      const url=await fileToDataURL(file,1024,.92,true);
      rf.setEdges(es=>es.filter(e=>!(e.target===id&&e.targetHandle==='image')));
      const current=rf.getNodes().find(n=>n.id===id);if(!current)return;
      rf.updateNodeData(id,{status:'idle',output:null,params:{...current.data.params,image:{url,kind:'data'}}});setError('');
    }catch(e){setError(e.message);}
  }
  return <div className="node-body nodrag nowheel">
    <p className="character-hint">{en?'Local extraction · no model credits. Five colors, with two primary and three secondary suggestions.':'本地提取，不消耗模型额度。固定五色，默认建议两种主色、三种辅助色。'}</p>
    <label className="fusion-picker"><span>{en?'Upload / replace image':'上传／替换图片'}</span>{image&&<img src={image.url} alt={en?'Palette source':'色板来源图片'}/>}<input aria-label={tr("Palette source image", "色板来源图片")} type="file" accept="image/png,image/jpeg,image/webp" disabled={busy} onChange={e=>{upload(e.target.files[0]);e.target.value='';}}/></label>
    <small>{en?'Connect an image port to use an upstream selection. Multi-image inputs use the first image.':'可连接上游图片端口；多图输入取首张，生成结果取当前选用候选。'}</small>
    <button className="btn primary" disabled={busy||!image} onClick={async()=>{setError('');try{await runPaletteLive(rf,id);}catch(e){setError(e.message);}}}>{busy?(en?'Extracting…':'正在取色…'):(en?'Extract five colors':'提取五色')}</button>
    {saved&&!result&&<p role="status">{en?'Image or project changed — extract again before use.':'图片或项目已变化，旧色板不可用于 PPT，请重新提取。'}</p>}
    {result&&<div>{result.colors.map((color,index)=><ColorEditor key={result.signature+':'+index+':'+color.hex+':'+color.role} color={color} index={index} en={en} busy={busy} onChange={patch=>updatePaletteColor(rf,id,index,patch)}/>)}<small>{en?'Roles are suggestions, not official brand guidelines.':'主辅角色仅为建议，不代表官方品牌规范。'}</small></div>}
    {error&&<p role="alert" className="node-error" title={error}>{uiError(error)}</p>}
  </div>;
}
