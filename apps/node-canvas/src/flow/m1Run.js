import {executionEdges, assertNodeEnabled} from './bypass.js';
import {runM1} from './alphaClient.js';
import {prepareM1Brief,creativeBrief} from './creative.js';
import {gatherReferenceInputs} from './illustrations.js';
import {prepareStyleInput} from './styles.js';
import {collectOutputIds} from './realRun.js';
import {getLang,t} from '../i18n.js';

const pending = new WeakMap();
export function runM1Live(rf,id) {
 assertNodeEnabled(rf, id);
  let jobs=pending.get(rf);
  if(!jobs){jobs=new Map();pending.set(rf,jobs);}
  if(jobs.has(id))return jobs.get(id);
  const job=execute(rf,id).finally(()=>jobs.delete(id));
  jobs.set(id,job);
  return job;
}

async function execute(rf,id) {
  const node=rf.getNodes().find(n=>n.id===id);
  if(node?.data.defId!=='M1')throw Error('M1 节点不存在。');
  rf.updateNodeData(id,{status:'running',output:null});
  try {
    const upstream=rf.getNodes().find(n=>n.id===executionEdges(rf.getNodes(), rf.getEdges()).find(e=>e.target===id&&e.targetHandle==='brief')?.source);
    const originalBrief=upstream?.data.defId==='prompt.creative'?creativeBrief(rf.getNodes(),rf.getEdges(),upstream):upstream?.data.params?.value;
    const brief=await prepareM1Brief(rf,id);
    const references=await gatherReferenceInputs(rf,id,brief);
    const style=await prepareStyleInput(rf,id,brief,6-references.images.length-references.illustrationIds.length-(references.source?1:0));
    const r=await runM1({brief,originalBrief,count:3,...references,style});
    if(!rf.getNodes().some(n=>n.id===id))return r;
    const value={real:true,module:'M1',plan:r.plan,titles:r.titles,candidates:r.candidates,usage:r.usage};
    const output={ok:true,node:id,def:'M1',status:'review',at:new Date().toISOString(),durationMs:r.elapsedMs,data:{portType:'image',value},notes:'alphamate workflow '+r.workflowId+' · '+Math.round((r.elapsedMs||0)/1000)+'s · '+t('statusTip.review')};
    const outIds=new Set(collectOutputIds(rf.getEdges(),rf.getNodes(),id));
    rf.setNodes(ns=>ns.map(n=>{
      if(n.id===id)return {...n,data:{...n.data,status:'review',output,params:{...n.data.params,selectedCand:undefined,value:JSON.stringify(value)}}};
      if(outIds.has(n.id))return {...n,data:{...n.data,status:'review',output:{...output,node:n.id,def:'io.output',data:{portType:'any',value},notes:getLang()==='en'?'Result from live M1 run (shown directly; intermediate modules did not run live this time).':'结果来自 M1 真实执行（直达显示；链路上的中间模块本次未真实运行）。'}}};
      return n;
    }));
    return r;
  } catch(error) {
    rf.updateNodeData(id,{status:'error',output:{ok:false,node:id,def:'M1',status:'error',at:new Date().toISOString(),data:null,notes:(getLang()==='en'?'Live run failed: ':'真实执行失败：')+error.message}});
    throw error;
  }
}
