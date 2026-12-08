import { uiError } from '../messages.js';
import { tr } from '../i18n.js';
import {useState} from 'react';
import {useReactFlow,useStore} from '@xyflow/react';
import {fileToDataURL} from '../flow/alphaClient.js';
import {separationImage,runSeparationLive} from '../flow/separation.js';
import {DEFAULT_FOREGROUND} from '../../shared/separation.js';
import {useLang} from '../i18n.js';
export default function SeparationBody({id,data}) {
  const rf=useReactFlow(),nodes=useStore(s=>s.nodes),edges=useStore(s=>s.edges),en=useLang()==='en';
  const [error,setError]=useState('');const busy=data.status==='running',params=data.params||{};
  const image=separationImage(nodes,edges,{id,data});
  const update=patch=>{const current=rf.getNode(id);if(current)rf.updateNodeData(id,{status:'idle',output:null,params:{...current.data.params,...patch,value:null}});};
  return <div className="node-body fusion-body nodrag nowheel">
    <p className="character-hint">{en?'Create a foreground image on solid white and a reconstructed background. Connect each output separately.':'生成纯白底前景图与补全背景图。两个输出端口可分别连接后续节点。'}</p>
    <label className="fusion-picker" aria-label={en?'Source image':'原图'}>
      {image?<img src={image.url} alt={en?'Source image':'原图'}/>:<span>{en?'Upload or connect an image':'上传图片或连接上游 image 端口'}</span>}
      <input type="file" accept="image/png,image/jpeg,image/webp" disabled={busy} onChange={async e=>{
        const file=e.target.files[0];e.target.value='';if(!file)return;setError('');
        try {if(!['image/png','image/jpeg','image/webp'].includes(file.type))throw Error(tr("Choose a PNG, JPEG, or WebP image.", "请选择 PNG、JPEG 或 WebP 图片。"));
          const url=await fileToDataURL(file,2048,0.92,true);rf.setEdges(es=>es.filter(e=>!(e.target===id&&e.targetHandle==='image')));update({image:url});
        }catch(e){setError(e.message);}
      }}/>
    </label>
    <label>{en?'Elements to keep in the foreground':'前景包含哪些元素'}
      <textarea className="node-textarea" rows={2} maxLength={1000} disabled={busy} value={params.subjects??DEFAULT_FOREGROUND} onChange={e=>update({subjects:e.target.value})}/>
    </label>
    <button className="btn primary" disabled={busy||!image} onClick={async()=>{setError('');try{await runSeparationLive(rf,id);}catch(e){setError(e.message);}}}>{busy?(en?'Separating…':'正在分离…'):(en?'Separate layers':'分离前景与背景')}</button>
    <p className="character-hint">{en?'One workflow generates two opaque images. Inspect people, lettering and filled areas.':'一次工作流生成两张普通图片。请复核人物、标题文字与背景补全区域。'}</p>
    {data.output?.data?.value?.candidates&&<div className="separation-results">{data.output.data.value.candidates.map((c,i)=><div key={c.role}>
      <strong>{en?(i===0?'Foreground · white background':'Background'):(i===0?'前景 · 纯白底':'背景 · 已补全')}</strong>
      <a href={c.url} download={c.role+'.png'} target="_blank" rel="noreferrer"><img src={c.url} alt={c.role}/><span>{en?'Open / save layer':'打开／保存图层'}</span></a>
    </div>)}</div>}
    {error&&<p role="alert" className="node-error" title={error}>{uiError(error)}</p>}
  </div>;
}
