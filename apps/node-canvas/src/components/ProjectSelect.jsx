import {useState,useSyncExternalStore} from 'react';
import {selectedProject,selectProject,subscribeProject,projectRevision,activeProjectRequests} from '../flow/projectSelection.js';
import {useLang} from '../i18n.js';

export default function ProjectSelect({busy,onChange,items,loadFailed}) {
 const en=useLang()==='en';
 useSyncExternalStore(subscribeProject,projectRevision);
 const [switchFailed,setSwitchFailed]=useState(false);
 const error=loadFailed?(en?'Cannot load Alpha projects.':'无法加载 Alpha 项目。')
  :switchFailed?(en?'Wait for the current run to finish before switching projects.':'请等当前任务完成后再切换项目。'):'';
 const current=selectedProject();
 return <label className="project-select" title={error||(en?'Choose a project for new runs':'选择新任务运行的 Alpha 项目')}>
  <span>{en?'Project':'项目'}</span>
  <select aria-label={en?'Run project':'运行项目'} value={current} disabled={busy||activeProjectRequests()>0||!items.length} onChange={e=>{
   try{selectProject(e.target.value);setSwitchFailed(false);onChange?.()}catch{setSwitchFailed(true)}
  }}>
   {!items.some(p=>p.id===current)&&<option value={current}>{current}{loadFailed?(en?' · Disconnected':' · 未连接'):''}</option>}
   {items.map(p=><option key={p.id} value={p.id} disabled={!(p.configured ?? p.ready)}>{p.name} · {p.id}{!(p.configured ?? p.ready)?(en?' · Not configured':' · 未配置'):''}</option>)}
  </select>{error&&<span className="project-error" role="alert">{error}</span>}
 </label>;
}
