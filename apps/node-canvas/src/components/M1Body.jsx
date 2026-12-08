import {useReactFlow} from '@xyflow/react';
import {runM1Live} from '../flow/m1Run.js';
import {useLang} from '../i18n.js';
import {IconZap} from './icons.jsx';

export default function M1Body({id,data}) {
  const rf=useReactFlow(),en=useLang()==='en',running=data.status==='running';
  return <div className="node-body m1-actions nodrag nowheel">
    <button type="button" className="btn alpha" disabled={running} onClick={async()=>{
      try{await runM1Live(rf,id);}catch{/* The node displays the execution error. */}
    }} title={en?'Generate candidates using this node’s connected brief, images and style.':'使用本节点连接的需求、参考图和风格生成候选图。'}>
      <IconZap size={13}/>{running?(en?'Generating…':'正在生成…'):(en?'Generate this node':'生成本节点')}
    </button>
  </div>;
}
