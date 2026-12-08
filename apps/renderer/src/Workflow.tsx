import {useState} from 'react';
import {api,message} from './api';
import {assetUrl,Empty,Header,humanDate} from './ui';
import {ChoiceGroup,PreviewCard,SearchField,StudioButton} from './Studio';
import type {Image,Job} from './types';
import {useWorkspace} from './workspace';

function uploadAsset(projectId:string,file:File){
  return api<Image>('/api/assets','POST',file,{'Content-Type':file.type,'X-File-Name':encodeURIComponent(file.name),'X-Project-Id':projectId});
}

const jobStatus={running:'运行中', done:'已完成', interrupted:'运行中断'};

export function Tasks() {
  const {state,project,go,setJobId}=useWorkspace();
  const [filter,setFilter]=useState<'all'|Job['status']>('all');
  const rows=state.jobs.filter(item=>item.projectId===project.id&&(filter==='all'||item.status===filter));
  return <main className="page"><Header title="任务记录" summary="查看本项目的服务运行进度、结果与中断原因。"/>
    <ChoiceGroup label="任务状态" value={filter} onChange={setFilter} options={[[ 'all','全部' ],[ 'running','运行中' ],[ 'done','已完成' ],[ 'interrupted','运行中断' ]]}/>
    {rows.length>0?<div className="list panel tight">{rows.map(item=><button className="list-row" key={item.id} onClick={()=>{setJobId(item.id);go('result');}}>
      <span><strong>{item.name}</strong><span className="muted">{humanDate(item.createdAt)}{item.source==='canvas'?'　·　专业工作台':''}</span></span><span>{jobStatus[item.status]}　→</span>
    </button>)}</div>:<Empty title="暂无任务" text="在专业工作台点节点上的「生成本节点」，运行会登记在这里，完成后可采用结果。" action={<button onClick={()=>go('canvas')}>打开专业工作台</button>}/>}
  </main>;
}

export function Result() {
  const {state,jobId,go,notice,refresh}=useWorkspace();
  const job=state.jobs.find(item=>item.id===jobId);
  const [candidateId,setCandidate]=useState('');
  const result=state.assets.find(item=>item.id===(job?.candidates?.some(candidate=>candidate.id===candidateId)?candidateId:job?.result));
  const sources=Object.values(job?.inputs??{}).flatMap(id=>state.assets.filter(item=>item.id===id));
  if(!job)return <main className="page"><Empty title="任务不可用" text="从任务记录选择需要查看的任务。" action={<button onClick={()=>go('tasks')}>返回任务记录</button>}/></main>;
  return <main className="page"><Header title={job.status==='running'?'应用运行进度':job.status==='done'?'运行结果':'恢复中断任务'} summary={`${job.name} · ${jobStatus[job.status]}${job.source==='canvas'?' · 来自专业工作台':''}`} action={<div className="row">{job.source==='canvas'&&<button onClick={()=>go('canvas')}>返回专业工作台</button>}<button onClick={()=>go('tasks')}>返回任务记录</button></div>}/>
    <div className="two-col"><section className="panel"><h2>节点进度</h2>
      {job.nodes.map(node=><div className="detail-line" key={node.id}><span>{node.title}</span><strong>{job.completed.includes(node.id)?'已完成':node.id===job.currentNode&&job.status==='running'?'运行中':'待运行'}</strong></div>)}
      {job.error&&<p role="alert" className="error-box">{job.error}</p>}
      {job.requestId&&<p className="muted small">Alpha 请求编号：{job.requestId}</p>}
      {job.status==='interrupted'&&<p className="muted">请确认原任务状态后，在专业工作台重新运行该节点。</p>}
    </section><section className="panel tinted"><h2>结果与来源</h2>
      {result&&<>
        {Boolean(job.candidates&&job.candidates.length>1)&&<div className="row wrap" aria-label="结果候选">
          {job.candidates?.map(candidate=><button key={candidate.id} aria-pressed={candidate.id===result.id}
            className={candidate.id===result.id?'primary':''} onClick={()=>setCandidate(candidate.id)}>{candidate.title}</button>)}</div>}
        <img className="result-preview" src={assetUrl(result.id)} alt={result.name}/>
        <div className="row wrap">
          <button className="primary" disabled={result.adopted} onClick={()=>void api('/api/assets/'+result.id+'/adopt','POST').then(refresh).then(()=>notice('已保存到项目素材。')).catch(error=>notice(message(error)))}>{result.adopted?'已采用':'采用结果'}</button>
          <button onClick={()=>go('assets')}>查看项目素材</button>
          {result.vector&&<><a className="button" href={'/download/vector/'+result.id+'/svg'}>下载 SVG</a>
            <a className="button" href={'/download/vector/'+result.id+'/report'}>下载质量报告</a></>}
        </div></>}
      {Array.isArray(job.result)?<div className="result-colors">{job.result.map(color=><div className="detail-line" key={color.hex}><span className="color-label"><i style={{background:color.hex}}/>{color.hex}</span><strong>{color.synthetic?'补充色':color.role==='primary'?'主色':'辅助色'}</strong></div>)}</div>:
        !result&&<p className="muted">{job.status==='running'?'等待服务返回输出。':job.result??'暂无可用输出。'}</p>}
      {sources.length>0&&<ul className="muted">{sources.map((item,index)=><li key={item.id+index}>{item.name}</li>)}</ul>}
    </section></div>
  </main>;
}

export function Assets() {
  const {state,project,refresh,go,notice,setJobId}=useWorkspace();
  const [selected,setSelected]=useState('');
  const assets=state.assets.filter(item=>item.projectId===project.id&&item.adopted);
  const current=assets.find(item=>item.id===selected);
  const [query,setQuery]=useState('');
  const matches=assets.filter(item=>(item.name+' '+item.source).toLocaleLowerCase().includes(query.trim().toLocaleLowerCase()));
  if(current)return <main className="studio-asset-detail">
    <header className="studio-toolbar"><div className="row"><StudioButton onClick={()=>setSelected('')}>‹ 全部素材</StudioButton><h1>{current.name}</h1></div></header>
    <figure className="asset-preview-stage"><img src={assetUrl(current.id)} alt={current.name}/></figure>
    <section className="asset-facts"><h2>素材来源</h2><p>{current.source}</p><div className="row wrap">
      {current.jobId&&<StudioButton onClick={()=>{setJobId(current.jobId??'');go('result');}}>查看来源任务 →</StudioButton>}
      {current.vector&&<><a className="button" href={'/download/vector/'+current.id+'/svg'}>下载 SVG</a><a className="button" href={'/download/vector/'+current.id+'/report'}>下载质量报告</a></>}
    </div></section>
  </main>;
  return <main className="studio-collection">
    <header className="studio-toolbar"><h1>项目素材</h1><label className="button primary file-button">导入图片
      <input aria-label="导入图片" type="file" accept="image/png,image/jpeg,image/webp" onChange={async event=>{
        const file=event.target.files?.[0];if(!file)return;event.target.value='';
        try{const image=await uploadAsset(project.id,file);await refresh();setSelected(image.id);}catch(error){notice(message(error));}
      }}/></label></header>
    <section><div className="asset-index-head"><h2>已选用的素材</h2><SearchField label="搜索素材" value={query} onChange={setQuery}/></div>
      {matches.length?<div className="studio-gallery">{matches.map(item=><PreviewCard key={item.id} name={item.name} description={item.source}
        src={assetUrl(item.id)} onClick={()=>setSelected(item.id)}/>)}</div>:
        <Empty title={query?'没有匹配的素材':'还没有项目素材'} text={query?'可以搜索素材名称或来源。':'导入本机图片，或在任务结果中采用输出。'}/>}
      <button className="quiet home-link" onClick={()=>go('project')}>返回项目总览 →</button>
    </section>
  </main>;
}
