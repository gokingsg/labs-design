import {useState} from 'react';
import {PreviewCard,SearchField,StudioButton,StudioTag} from './Studio';
import {Icon,humanDate} from './ui';
import {projectTemplates,type ProjectTemplate} from './projectTemplates';
import {useWorkspace} from './workspace';
import './ProjectWorkspace.css';

export function Projects({create}:{create:(template?:ProjectTemplate)=>void}){
  const {state,selectProject,go}=useWorkspace();
  const [query,setQuery]=useState('');
  const [sort,setSort]=useState('recent');
  const projects=state.projects.filter(item=>(item.name+' '+item.brief).toLocaleLowerCase().includes(query.trim().toLocaleLowerCase()))
    .sort((a,b)=>sort==='name'?a.name.localeCompare(b.name,'zh-CN'):b.updatedAt.localeCompare(a.updatedAt));
  return <main className="page project-workspace">
    <header className="studio-toolbar"><h1>项目与工作区</h1><StudioButton primary onClick={()=>create()}>新建项目</StudioButton></header>
    <section className="home-projects" aria-labelledby="projects-title">
      <header className="workspace-section-title"><div className="home-project-heading"><h2 id="projects-title">我的项目</h2><small aria-label={state.projects.length+' 个项目'}>{state.projects.length}</small></div>
        <div className="home-tools"><SearchField label="搜索项目" value={query} onChange={setQuery}/>
          <select aria-label="项目排序" value={sort} onChange={e=>setSort(e.target.value)}><option value="recent">最近更新</option><option value="name">按名称</option></select></div></header>
      <div className="project-table"><div className="project-columns" aria-hidden="true"><span>项目名称</span><span>设计进度</span><span>最近更新</span><span/></div>
        {projects.map(item=><button className="home-project-row quiet" key={item.id} onClick={()=>{selectProject(item.id);go('project');}} aria-label={'打开项目 '+item.name}>
          <span className="project-cell">{item.website?<img className="project-thumb" src={'/preview/'+item.website.id+'/preview-desktop.png'} alt=""/>:<span className="project-folder"><Icon name="projects"/></span>}
            <span><strong>{item.name}</strong><small>{item.mock?'示例项目':item.brief||'本机项目'}</small></span></span>
          <span className="project-stage"><StudioTag>{item.website?'设计 v'+item.website.version:item.sections.length?item.sections.length+' 个区块':'待编排'}</StudioTag></span>
          <time dateTime={item.updatedAt}>{humanDate(item.updatedAt)}</time><span className="row-arrow" aria-hidden="true">→</span>
        </button>)}
        {!projects.length&&<p className="home-no-results">{query?'没有匹配的项目。':'创建项目后会显示在这里。'} {query&&<button className="quiet home-link" onClick={()=>setQuery('')}>清除搜索</button>}</p>}
      </div>
    </section>
    <section className="home-templates" aria-labelledby="templates-title">
      <header className="workspace-section-title"><h2 id="templates-title">从模板开始</h2><button className="quiet home-link" onClick={()=>go('style')}>浏览风格库 →</button></header>
      <div className="studio-gallery">{projectTemplates.map(template=><PreviewCard key={template.id} name={template.name}
        label={'使用'+template.name+'模板'} src={'/styles/'+template.id+'.jpg'} description={template.brief} onClick={()=>create(template)}/>)}</div>
    </section>
  </main>;
}
