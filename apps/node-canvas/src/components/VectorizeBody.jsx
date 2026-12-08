import { uiError } from '../messages.js';
import {useState} from 'react';
import {useReactFlow,useStore} from '@xyflow/react';
import {readOriginalPNG,vectorizeImage,vectorizeValue,clearVectorizeOutputs,runVectorizeLive} from '../flow/vectorize.js';
import {useLang} from '../i18n.js';
export default function VectorizeBody({id,data}) {
 const rf=useReactFlow(),nodes=useStore(s=>s.nodes),edges=useStore(s=>s.edges),en=useLang()==='en';
 const [error,setError]=useState('');const busy=data.status==='running',source=vectorizeImage(nodes,edges,{id,data});
 const value=vectorizeValue(data),result=value?.candidates?.[0];
 return <div className="node-body fusion-body nodrag nowheel">
  <p className="character-hint">{en?'Turn a flat PNG illustration into an editable SVG. Original image size is preserved.':'把 PNG 插画转换为可编辑 SVG，保留原图尺寸。'}</p>
  <label className="fusion-picker" aria-label={en?'Original PNG':'PNG 原图'}>
   {source?<img src={source.url} alt={en?'Original PNG':'PNG 原图'}/>:<span>{en?'Upload PNG or connect an image':'上传 PNG，或连接图片输入'}</span>}
   <input type="file" accept="image/png" disabled={busy} onChange={async e=>{
    const file=e.target.files[0];e.target.value='';if(!file)return;setError('');
    try{const image=await readOriginalPNG(file);rf.setEdges(es=>es.filter(e=>!(e.target===id&&e.targetHandle==='image')));const current=rf.getNode(id);if(current){rf.updateNodeData(id,{status:'idle',output:null,vectorRun:null,params:{...current.data.params,image,value:null}});clearVectorizeOutputs(rf,id);}}catch(e){setError(e.message);}
   }}/>
  </label>
  <button className="btn primary" disabled={busy||!source} onClick={async()=>{setError('');try{await runVectorizeLive(rf,id);}catch(e){setError(e.message);}}}>{busy?(en?'Converting…':'正在转换…'):(en?'Convert to SVG':'转换为 SVG')}</button>
  <p className="character-hint">{en?'Up to 4 megapixels · Sea AI Design project · Usually 1–2 minutes. Transparent images use a white background.':'最多 400 万像素 · Sea AI Design 项目 · 通常需要 1–2 分钟。透明图片暂合成白底。'}</p>
  {result&&<div className="vectorize-result">
   <img src={result.svgUrl} alt={en?'SVG result':'SVG 转换结果'} style={{width:'100%',borderRadius:8}}/>
   <div className="vectorize-actions"><a className="btn" href={result.svgUrl+'?download=1'} download="vectorized.svg">{en?'Download SVG':'下载 SVG'}</a><a className="btn" href={result.svgUrl} target="_blank" rel="noreferrer">{en?'Inspect full size':'放大查看'}</a></div>
   <p className="character-hint">{en?'Please inspect faces, fingers and lettering. This is an experimental conversion.':'请复核五官、手指和文字；当前为试验版转换。'} {value.report?.colors_used?`${value.report.colors_used} ${en?'colors':'色'}`:''}</p>
  </div>}
  {error&&<p className="node-error" role="alert" title={error}>{uiError(error)}</p>}
 </div>;
}
