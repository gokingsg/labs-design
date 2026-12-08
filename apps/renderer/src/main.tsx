import {CaptureWorkspace} from './CaptureWorkspace';
import {useCallback,useEffect,useLayoutEffect,useRef,useState,type ReactNode} from 'react';
import {createRoot} from 'react-dom/client';
import {api,message} from './api';
import {Calendar} from './Calendar';
import {Assets,Result,Tasks} from './Workflow';
import {Delivery,WebsiteWorkbench} from './Website';
import {Docs,NewProject,ProjectOverview,Settings} from './Pages';
import {Inspiration,StyleLibrary} from './VisualLibrary';
import {Dialog,Empty,Navigation} from './ui';
import type {Page,State} from './types';
import {WorkspaceContext} from './workspace';
import './theme.css';
import {Projects} from './ProjectWorkspace';
import {projectTemplates,type ProjectTemplate} from './projectTemplates';
import './Studio.css';
import './system.css';

const pages=new Set<Page>(['canvas','apps','result','calendar','projects','new-project','project','tasks','website','inspiration','capture','assets','style','documents','export','service','settings','account']);
// T39：Labs 内置节点编辑器已移除，旧地址（#canvas/presentation、#canvas?workflow=…）统一进入专业工作台。
function readRoute(){
  const hash=location.hash.slice(1);
  return /^canvas(\/presentation|\?workflow=)/.test(hash)?'canvas':hash;
}

function App(){
  const [state,setState]=useState<State>();
  const [error,setError]=useState('');
  const [toast,notice]=useState('');
  const [route,setRoute]=useState(readRoute);
  const [path,search]=route.split('?');
  const page=pages.has(path as Page)?path as Page:'projects';
  const params=new URLSearchParams(search);
  // T37/T38：专业工作台与应用库都由原 node-canvas（画板 #canvas、Studio #studio）承载，同一个同源 iframe 按页面切换。
  const sourceView=page==='canvas'?'canvas':page==='apps'?'studio':null;
  const sourceCanvas=sourceView!==null;
  const [frameSeen,setFrameSeen]=useState<'canvas'|'studio'|null>(null);
  useEffect(()=>{if(sourceView)setFrameSeen(seen=>seen??sourceView);},[sourceView]);
  const frame=useRef<HTMLIFrameElement>(null);
  const frameReady=useRef(false);
  const pendingTemplate=useRef('');
  useEffect(()=>{
    const view=frame.current?.contentWindow;
    if(!view||!sourceView)return;
    try{
      const hash=view.location.hash;
      if(sourceView==='canvas'&&hash!=='#canvas')view.location.hash='canvas';
      if(sourceView==='studio'&&!hash.startsWith('#studio'))view.location.hash='studio/home';
    }catch{/* 尚未加载 */}
  },[sourceView,frameSeen]);
  const [projectId,select]=useState(localStorage.getItem('labs-project')??'');
  // 切换 Labs 项目会换一个 iframe（按项目保存画板），等新画板就绪后再发送模板。
  useEffect(()=>{frameReady.current=false;},[projectId]);
  const [jobId,setJobId]=useState('');
  const [notifications,setNotifications]=useState(false);
  const [localCalendar,setLocal]=useState(localStorage.getItem('labs-local-calendar')==='1');

  const refresh=useCallback(async()=>{
    const result=await api<State>('/api/state');
    setState(result);
    setError('');
    return result;
  },[]);
  useEffect(()=>{
    let live=true;
    const run=()=>void refresh().catch(error=>{if(live)setError(message(error));});
    run();
    const timer=window.setInterval(run,1500);
    const hash=()=>{
      const next=readRoute();
      if(next!==location.hash.slice(1))history.replaceState(history.state,'','#'+next);
      setRoute(next);
    };
    hash();
    window.addEventListener('hashchange',hash);
    return ()=>{live=false;window.clearInterval(timer);window.removeEventListener('hashchange',hash);};
  },[refresh]);
  useEffect(()=>{if(!toast)return;const timer=window.setTimeout(()=>notice(''),4500);return ()=>window.clearTimeout(timer);},[toast]);

  useLayoutEffect(()=>{window.scrollTo(0,0);},[page]);

  function navigate(next:string){
    if(location.hash!=='#'+next)location.hash=next;
    setRoute(next);
  }
  function addCanvasTemplate(id:string){
    pendingTemplate.current=id;
    navigate('canvas');
    if(frameReady.current&&frame.current?.contentWindow){frame.current.contentWindow.postMessage({type:'labs:addTemplate',id},location.origin);pendingTemplate.current='';}
  }
  useEffect(()=>{
    const onMessage=(event:MessageEvent)=>{
      if(event.origin!==location.origin||event.source!==frame.current?.contentWindow)return;
      const data=event.data as {type?:string;page?:string;text?:string};
      if(data.type==='labs:ready'){
        frameReady.current=true;
        if(pendingTemplate.current){frame.current?.contentWindow?.postMessage({type:'labs:addTemplate',id:pendingTemplate.current},location.origin);pendingTemplate.current='';}
      }
      if(data.type==='labs:navigate'&&data.page&&pages.has(data.page.split('?')[0] as Page))navigate(data.page);
      if(data.type==='labs:notice'&&data.text){notice(data.text);void refresh().catch(()=>{});}
    };
    window.addEventListener('message',onMessage);
    return ()=>window.removeEventListener('message',onMessage);
  });
  const go=(next:Page)=>{
    if(next!==page)navigate(next);
  };
  function newProject(template?:ProjectTemplate){
    navigate('new-project'+(template?'?template='+encodeURIComponent(template.id):''));
  }
  const initialTemplate=projectTemplates.find(item=>item.id===params.get('template'));
  const selectProject=(id:string)=>{
    select(id);localStorage.setItem('labs-project',id);setJobId('');
  };
  const setLocalCalendar=(value:boolean)=>{
    setLocal(value);localStorage.setItem('labs-local-calendar',value?'1':'0');
  };
  const project=state?.projects.find(item=>item.id===projectId)??state?.projects[0];
  if(!state||!project)return <main className="startup"><strong>Labs Design</strong>{error?<Empty title="本机服务无法连接" text={error} action={<button onClick={()=>void refresh().catch(error=>setError(message(error)))}>重试</button>}/>:<p role="status">正在打开工作区</p>}</main>;
  const workspace={state,project,selectProject,page,go,addCanvasTemplate,refresh,notice,jobId,setJobId,localCalendar,setLocalCalendar};
  const key=project.id;
  // 专业工作台（canvas）与应用库（apps）由下方 iframe 承载。
  const active:Record<Page,ReactNode>={
    canvas:null,apps:null,
    calendar:<Calendar/>,projects:<Projects create={newProject}/>,
    'new-project':<NewProject key={initialTemplate?.id??'blank'} initial={initialTemplate}/>,project:<ProjectOverview key={key}/>,
    tasks:<Tasks key={key}/>,result:<Result/>,
    website:<WebsiteWorkbench key={key}/>,inspiration:<Inspiration key={key}/>,capture:<CaptureWorkspace key={key}/>,assets:<Assets key={key}/>,
    style:<StyleLibrary key={key}/>,documents:<Docs key={key}/>,export:<Delivery key={key}/>,service:<Settings key="service" service/>,
    settings:<Settings key="settings"/>,account:<Settings key="account" accountOnly/>
  };
  return <WorkspaceContext.Provider value={workspace}>
    <div className="shell">
      <aside className="sidebar"><button className="quiet brand" aria-label="Labs Design" onClick={()=>go('projects')}><img src="/icons/studio-mark.svg" alt=""/><span>Labs Design</span></button>
        <Navigation page={page} go={go}/><div className="account-footer"><button className="quiet" onClick={()=>go('account')}><span className="footer-face" aria-hidden="true">{(state.account.profile?.name??'我').slice(0,1)}</span><span>{state.account.profile?.name??'我的账号'}</span></button>
          <button className="quiet" aria-label="通知" onClick={()=>setNotifications(true)}><span className="footer-bell" aria-hidden="true"/><span>通知</span>{state.notices.some(item=>!item.read)&&<span className="dot"/>}</button></div>
      </aside>
      <div className="main-pane" data-page={page} data-source-canvas={sourceCanvas||undefined}>{!sourceCanvas&&active[page]}
        {frameSeen&&<iframe ref={frame} key={"node-canvas-"+project.id} className="node-canvas-frame" title={sourceView==='studio'?'应用库':'专业工作台'}
          src={`/node-canvas.html?project=${encodeURIComponent(project.id)}#${frameSeen==='studio'?'studio/home':'canvas'}`}
          hidden={!sourceCanvas}/>}</div>
    </div>
    {notifications&&<Dialog title="项目通知" close={()=>setNotifications(false)}>
      {state.notices.length?<div className="list">{state.notices.slice(0,20).map(item=><button className="list-row" key={item.id} onClick={()=>{if(pages.has(item.target as Page))go(item.target as Page);setNotifications(false);}}>
        <span>{item.text}</span>{!item.read&&<span className="dot"/>}
      </button>)}</div>:<p className="muted">暂无通知。</p>}
      <div className="actions"><button onClick={()=>setNotifications(false)}>关闭通知</button>
        {state.notices.some(item=>!item.read)&&<button className="primary" onClick={()=>void api('/api/notices/read','POST').then(refresh).catch(error=>notice(message(error)))}>全部标为已读</button>}</div>
    </Dialog>}
    {(toast||error)&&<div className="toast" role="status">{toast||error}<button className="quiet" aria-label="关闭提示" onClick={()=>{notice('');setError('');}}>×</button></div>}
  </WorkspaceContext.Provider>;
}

createRoot(document.getElementById('root')!).render(<App/>);
