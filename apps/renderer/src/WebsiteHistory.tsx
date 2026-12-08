import {useEffect,useState} from 'react';
import {api,message} from './api';
import {Dialog,humanDate} from './ui';
import type {Project,Website} from './types';

type Version=Website&{name:string;sectionCount:number;restorable:boolean;createdAt?:string};

export function WebsiteHistory({project,close,restored}:{project:Project;close:()=>void;restored:(project:Project)=>void}){
  const endpoint='/api/projects/'+project.id+'/website-versions';
  const [records,setRecords]=useState<Version[]>();
  const [expected]=useState(project.updatedAt);
  const [selected,setSelected]=useState('');
  const [confirmation,setConfirmation]=useState(false);
  const [busy,setBusy]=useState(false);
  const [error,setError]=useState('');
  const version=records?.find(record=>record.id===selected)??records?.[0];

  useEffect(()=>{
    let alive=true;
    void api<Version[]>(endpoint).then(items=>{if(alive)setRecords(items);})
      .catch(reason=>{if(alive)setError(message(reason));});
    return ()=>{alive=false;};
  },[endpoint]);

  async function restore(){
    if(!version||busy)return;
    if(!confirmation){setConfirmation(true);return;}
    setBusy(true);setError('');
    try{restored(await api<Project>(`${endpoint}/${version.id}/restore`,'POST',{expectedUpdatedAt:expected}));}
    catch(reason){setError(message(reason));setBusy(false);}
  }

  return <Dialog title="网站设计版本" close={close} wide>
    {!records&&!error&&<p role="status">正在读取设计记录。</p>}
    {records?.length===0&&<p className="muted">首次完成双宽渲染后，设计版本会出现在这里。</p>}
    {version&&<div className="two-col">
      <div className="list" aria-label="设计历史">{records?.map(record=><button className={'list-row '+(record.id===version.id?'current':'')} key={record.id}
        onClick={()=>{setSelected(record.id);setConfirmation(false);}}>
        <span><strong>设计 v{record.version}</strong><span className="muted">{record.sectionCount} 个区块{record.createdAt?' · '+humanDate(record.createdAt):''}</span></span>
        <span>{project.website?.id===record.id?'当前版本':'查看'}</span>
      </button>)}</div>
      <div><img className="result-preview" alt={`${version.name}设计 v${version.version}`} src={`/preview/${version.id}/preview-desktop.png`}/>
        <p>{version.name} · {version.checks.filter(check=>check.passed).length} 项检查通过</p>
        {confirmation&&<p className="error-box">恢复会用该版本的结构、内容和风格替换当前网站草稿。已保存的历史版本仍可查看。</p>}
        {version.restorable&&version.id!==project.website?.id&&<button className="primary" disabled={busy} onClick={()=>void restore()}>{confirmation?'确认恢复':'恢复为当前设计'}</button>}
      </div>
    </div>}
    {error&&<p className="error-box" role="alert">{error}</p>}
  </Dialog>;
}
