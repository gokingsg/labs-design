import {useEffect,useState} from 'react';
import {api,changeAccount,message,openExternal} from './api';
import {AccountIssue,Dialog,Header,humanDate} from './ui';
import type {Project,State} from './types';
import {ChoiceGroup,StudioButton,StudioTag} from './Studio';
import {projectTemplates,templateSections,type ProjectTemplate} from './projectTemplates';
import {saveProject} from './Website';
import {useWorkspace} from './workspace';

export function NewProject({initial}:{initial?:ProjectTemplate}){
  const {selectProject,go,refresh}=useWorkspace();
  const [template,setTemplate]=useState(initial);
  const [name,setName]=useState(initial?.name??'');
  const [brief,setBrief]=useState(initial?.brief??'');
  const [busy,setBusy]=useState(false);
  const [error,setError]=useState('');
  function choose(next?:ProjectTemplate){
    if(!name||name===template?.name)setName(next?.name??'');
    if(!brief||brief===template?.brief)setBrief(next?.brief??'');
    setTemplate(next);
  }
  async function create(){
    setBusy(true);setError('');
    try{
      const seed=template?{style:template.id,sections:templateSections(template,name,brief)}:{};
      const result=await api<Project>('/api/projects','POST',{name,brief,...seed});
      selectProject(result.id);await refresh();go(template?'website':'project');
    }catch(error){setError(message(error));}finally{setBusy(false);}
  }
  return <main className="studio-create" data-template="22:679">
    <header className="studio-toolbar"><h1>新建项目</h1><StudioButton onClick={()=>go('projects')}>取消</StudioButton></header>
    <form className="studio-create-form" onSubmit={event=>{event.preventDefault();void create();}}>
      <section><h2>创建方式</h2><ChoiceGroup label="创建方式" variant="segment" value={template?'template':'blank'}
        options={[[ 'blank','空白项目' ],[ 'template','使用模板' ]]} onChange={value=>choose(value==='template'?projectTemplates[0]:undefined)}/></section>
      {template&&<section><h2>项目模板</h2><div className="create-template-options">
        {projectTemplates.map(item=><button type="button" key={item.id} aria-pressed={template.id===item.id} onClick={()=>choose(item)}>
          <img src={'/styles/'+item.id+'.jpg'} alt=""/><span>{item.name}</span></button>)}</div>
        <p>{template.brief}</p></section>}
      <label>项目名称<input required maxLength={120} autoFocus value={name} onChange={event=>setName(event.target.value)} placeholder="为这个项目命名"/></label>
      <label>项目需求<textarea rows={5} maxLength={4000} value={brief} onChange={event=>setBrief(event.target.value)} placeholder="描述项目目标、面向的人，以及希望完成的设计。"/></label>
      {error&&<p role="alert" className="error-box">{error}</p>}
      <StudioButton type="submit" primary disabled={busy||!name.trim()}>{busy?'正在创建':'创建项目'}</StudioButton>
    </form>
  </main>;
}

export function ProjectOverview(){
  const {project,state,go,refresh,notice}=useWorkspace();
  const [editing,setEditing]=useState(false);
  const [draft,setDraft]=useState(project);
  const [busy,setBusy]=useState(false);
  const counts=[state.assets.filter(item=>item.projectId===project.id&&item.adopted).length,state.jobs.filter(item=>item.projectId===project.id).length,state.exports.filter(item=>item.projectId===project.id&&item.status==='ok').length];
  const jobs=state.jobs.filter(item=>item.projectId===project.id);
  const running=jobs.filter(item=>item.status==='running').length;
  const stage=project.website?'设计 v'+project.website.version:project.sections.length?project.sections.length+' 个区块':'待编排';
  const checks=project.website?.checks??[];
  const cover=project.website?`/preview/${project.website.id}/preview-desktop.png`:'';
  return <main className="page project-overview"><Header title={project.name} summary="项目总览" action={<StudioButton onClick={()=>{setDraft(project);setEditing(true);}}>编辑项目</StudioButton>}/>
    <section className="overview-hero" aria-label="项目概况">
      <div className="overview-cover">{cover?<img src={cover} alt="桌面设计预览"/>:
        <div className="overview-placeholder" aria-hidden="true"><i/><i/><i/><span>尚无渲染版本</span></div>}</div>
      <div className="overview-meta"><div className="overview-tags">
          <StudioTag>{stage}</StudioTag>
          {project.website&&<StudioTag tone={checks.every(check=>check.passed)?'ok':'warn'}>{checks.every(check=>check.passed)?'双宽检查通过':'检查待处理'}</StudioTag>}
          {running>0&&<StudioTag tone="accent">{running} 个任务运行中</StudioTag>}
          {project.mock&&<StudioTag>示例项目</StudioTag>}</div>
        <strong className="overview-title" aria-hidden="true">{project.name}</strong><p>{project.brief||'尚未填写项目需求。补充目标、面向的人和希望完成的设计，便于后续生成内容。'}</p>
        <p className="small">最近更新 {humanDate(project.updatedAt)}</p>
        <div className="overview-actions"><StudioButton primary onClick={()=>go('website')}>继续网站设计</StudioButton>
          <StudioButton onClick={()=>go('canvas')}>打开专业工作台</StudioButton><StudioButton onClick={()=>go('documents')}>项目文档</StudioButton></div></div>
    </section>
    <h2 className="section-title">项目内容</h2>
    <section className="overview-stats project-resource-list" aria-label="项目内容">{([
      ['assets','项目素材','elements',counts[0],'已采用的图片与结果','查看素材'],['tasks','任务记录','tasks',counts[1],running?running+' 个运行中':'试跑与应用运行','查看任务'],
      ['documents','项目文档','documents',project.notes?1:0,project.notes?'已保存设计说明':'尚未填写设计说明','打开项目文档'],['export','交付与导出','export',counts[2],'成功导出的网站包','查看交付']
    ] as const).map(([page,title,icon,count,summary,label])=><button className="overview-stat" key={page} aria-label={label} onClick={()=>go(page)}>
      <span className="stat-icon" aria-hidden="true"><img src={`/icons/${icon}.svg`} alt=""/></span>
      <span><strong>{title}</strong><small>{summary}</small></span><b>{count}</b></button>)}</section>
    {editing&&<Dialog title="编辑项目" close={()=>setEditing(false)}><form className="stack" onSubmit={async event=>{
      event.preventDefault();setBusy(true);
      try{await saveProject(draft);await refresh();setEditing(false);}catch(error){notice(message(error));}finally{setBusy(false);}
    }}><label>项目名称<input required value={draft.name} maxLength={120} onChange={event=>setDraft({...draft,name:event.target.value})}/></label>
      <label>项目需求<textarea rows={5} value={draft.brief} maxLength={4000} onChange={event=>setDraft({...draft,brief:event.target.value})}/></label><button className="primary" disabled={busy}>保存项目</button>
    </form></Dialog>}
  </main>;
}

export function Docs(){
  const {project,refresh,go,notice}=useWorkspace();
  const [notes,setNotes]=useState(project.notes);
  const [compare,setCompare]=useState(Boolean(project.website||project.sections.length));
  const [busy,setBusy]=useState(false);
  return <main className="studio-docs" data-template="22:785">
    <aside className="doc-index"><h1>项目文档</h1><div aria-current="page" className="doc-index-row"><strong>{project.name}</strong><small>设计说明{project.mock?' · 示例项目':''}</small></div></aside>
    <section className="doc-main"><header className="studio-toolbar"><div><strong>{project.name}</strong><small>设计说明</small></div><div className="row wrap">
      <StudioButton onClick={()=>setCompare(!compare)} aria-pressed={compare}>{compare?'关闭设计对照':'对照当前设计'}</StudioButton>
      <StudioButton primary disabled={busy||notes===project.notes} onClick={async()=>{
        setBusy(true);try{await saveProject({...project,notes});await refresh();notice('项目文档已保存。');}catch(error){notice(message(error));}finally{setBusy(false);}
      }}>保存文档</StudioButton></div></header>
      <div className={'doc-sheets'+(compare?' comparing':'')}><article className="doc-editor"><h2>{project.name}</h2>
        <h3>项目需求</h3><p>{project.brief||'尚未填写项目需求。'}</p>
        <label>文档正文<textarea rows={13} maxLength={18000} value={notes} onChange={event=>setNotes(event.target.value)} placeholder="记录设计目标、结构选择、素材来源与交付说明。"/></label>
        <button className="quiet home-link" onClick={()=>go('project')}>返回项目 →</button></article>
        {compare&&<aside className="doc-comparison"><h2>设计对照</h2>
          {project.website?<img alt="桌面设计版本" src={`/preview/${project.website.id}/preview-desktop.png`}/>:project.sections.length?
            project.sections.map(item=><section key={item.id}><h3>{item.title||item.kind}</h3>{item.body&&<p>{item.body}</p>}</section>):
            <p>当前项目暂无渲染版本。</p>}
          <StudioButton onClick={()=>go('website')}>打开网站工作台</StudioButton></aside>}</div>
    </section>
  </main>;
}

export function Settings({service=false,accountOnly=false}:{service?:boolean;accountOnly?:boolean}) {
  const {state,go,refresh,notice}=useWorkspace();
  const [tab,setTab]=useState(accountOnly?'account':service?'connection':'general');
  const [patch,setPatch]=useState(state.settings);
  const [busy,setBusy]=useState(false);
  const signed=state.account.status==='signedIn';
  const waiting=state.account.status==='waiting';
  const items=service?[['connection','服务连接'],['account','账号与授权'],['diagnostic','服务诊断']]:[['general','通用'],['browser','浏览器'],['data','数据'],['account','账号与授权']];
  const headings:Record<string,string>={connection:'服务连接',account:'账号与授权',diagnostic:'服务诊断',general:'工作区设置',browser:'浏览器设置',data:'数据设置'};
  async function save(){
    setBusy(true);
    try{await api('/api/settings','PUT',patch);await refresh();notice('设置已保存。');}catch(error){notice(message(error));}finally{setBusy(false);}
  }
  async function auth(action:'login'|'cancel'|'logout'){
    setBusy(true);
    try{await changeAccount(action);await refresh();}catch(error){notice(message(error));}finally{setBusy(false);}
  }
  return <main className="page"><Header title={headings[tab]} summary={service?'管理工作流接入、Alpha 授权与本机服务状态。':'管理当前设备上的工作区。'}/>
    <div className="page-narrow settings-body"><ChoiceGroup label="设置分类" options={items.map(([id,label])=>[id,label] as const)} value={tab} onChange={setTab} variant="segment"/>
    {tab==='connection'&&<CanvasProject/>}
    {tab==='account'&&<section className="panel settings-panel"><h2>Alpha 账号</h2><p>{signed?state.account.profile?.name:waiting?'等待在系统浏览器确认授权':'尚未登录'}</p>
      <p className="muted">{window.labs?'会话由系统加密存储。':'本机网页服务运行期间保持登录，重新启动服务后需再次授权。'}Alpha 工作流访问权限由该账号决定。</p>
      <AccountIssue issue={state.account.issue}/>
      <div className="row">{signed?<button onClick={()=>void auth('logout')} disabled={busy}>退出登录</button>:waiting?
        <button onClick={()=>void auth('cancel')}>取消登录</button>:<button className="primary" disabled={busy||state.account.status==='restoring'} onClick={()=>void auth('login')}>使用 Alpha 登录</button>}
        <button onClick={()=>go('calendar')}>打开工作日历</button></div></section>}
    {tab==='diagnostic'&&<section className="panel settings-panel"><div className="detail-line"><span>本机服务</span><strong>已连接 · {state.port}</strong></div>
      <div className="detail-line"><span>登录状态</span><strong>{signed?'已登录':'未登录'}</strong></div>
      <div className="detail-line"><span>最近一次失败</span><strong>{state.jobs.find(job=>job.status==='interrupted')?.error??'暂无'}</strong></div>
      <button onClick={()=>void api<{ok:boolean}>('/api/health').then(result=>notice(result.ok?'本机服务正常。':'本机服务尚未就绪。')).catch(error=>notice(message(error)))}>检查本机服务</button></section>}
    {tab==='browser'&&<section className="panel settings-panel stack"><h2>渲染与捕获浏览器</h2>
      <label>Chromium 可执行文件<input placeholder="留空使用 Playwright Chromium" value={patch.browserPath} onChange={event=>setPatch({...patch,browserPath:event.target.value})}/></label>
      <div className="row">{window.labs&&<button onClick={()=>void window.labs?.chooseBrowser().then(path=>{if(path)setPatch({...patch,browserPath:path});}).catch(error=>notice(message(error)))}>选择文件</button>}
        <button className="primary" disabled={busy} onClick={()=>void save()}>保存设置</button></div></section>}
    {tab==='data'&&<section className="panel settings-panel"><h2>本机数据目录</h2><p className="path">{state.dataRoot}</p>
      {window.labs?<button onClick={()=>void window.labs?.showData().then(error=>{if(error)notice(error);}).catch(error=>notice(message(error)))}>打开数据目录</button>:<button onClick={()=>void navigator.clipboard.writeText(state.dataRoot).then(()=>notice('目录路径已复制。')).catch(()=>notice('请选中上方路径并复制。'))}>复制目录路径</button>}</section>}
    {tab==='general'&&<section className="panel settings-panel"><h2>Labs Design</h2><p>内部设计工作台 · 0.2.0</p><p className="muted">界面语言：简体中文</p><button onClick={()=>void openExternal('https://www.figma.com/design/0yY7mMhzmsd9mpYKFLEwbg/Labs-Design?node-id=45-3174').catch(error=>notice(message(error)))}>查看原始设计 ↗</button></section>}
  </div></main>;
}

// T38：专业工作台（原画板）使用的 Alpha 项目。画板与应用库同源，选择写入原画板读取的同一存储键。
function CanvasProject(){
  const {notice}=useWorkspace();
  const [items,setItems]=useState<{id:string;name:string;configured:boolean;ready:boolean}[]|null>(null);
  const [failed,setFailed]=useState('');
  const [current,setCurrent]=useState(()=>localStorage.getItem('sea-flow-alpha-project')??'4076');
  useEffect(()=>{
    fetch('/node-canvas/api/projects').then(response=>response.json()).then(result=>{
      if(!Array.isArray(result.items))throw new Error(result.error??'画板后台没有返回项目。');
      setItems(result.items);
    }).catch(error=>setFailed(message(error)));
  },[]);
  return <section className="panel settings-panel stack"><h2>专业工作台 · Alpha 项目</h2>
    <p className="muted">节点的真实生成使用所选 Alpha 项目下的工作流和凭证。切换后，新运行使用新项目，已打开的画板刷新后生效。</p>
    {failed?<p role="alert" className="error-box">{failed}</p>:!items?<p className="muted">正在读取画板后台…</p>:
      <label>Alpha 项目<select value={current} onChange={event=>{
        const value=event.target.value;setCurrent(value);localStorage.setItem('sea-flow-alpha-project',value);
        notice('专业工作台将使用 '+(items.find(item=>item.id===value)?.name??value)+'。');
      }}>{items.map(item=><option key={item.id} value={item.id}>{item.name} · {item.id}{item.ready?'':item.configured?'（部分能力未配置）':'（未配置凭证）'}</option>)}</select></label>}
  </section>;
}
