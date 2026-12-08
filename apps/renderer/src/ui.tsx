import {useEffect,useId,useRef, type ReactNode} from 'react'
import type {Page} from './types'
import {message,openExternal} from './api'
import {useWorkspace} from './workspace'

export const groups:{label:string;links:[Page,string,string][]}[] = [
  {label:'工作',links:[['calendar','工作日历','calendar'],['projects','我的项目','projects'],['tasks','任务记录','tasks']]},
  {label:'素材',links:[['inspiration','灵感与模板','inspiration'],['capture','网页捕获','capture'],['assets','项目素材','elements']]},
  {label:'风格',links:[['style','风格库','style']]},
  {label:'设计',links:[['canvas','专业工作台','canvas'],['apps','应用库','apps'],['website','网站工作台','website']]},
  {label:'文档',links:[['documents','项目文档','documents'],['export','交付与导出','export']]},
  {label:'',links:[['service','服务连接','service'],['settings','设置','settings']]}
];
const groupOf:Partial<Record<Page,Page>> = {'new-project':'projects',project:'projects',result:'tasks',account:'settings'};
export type Navigate = (page:Page)=>void;

export function Icon({name}:{name:string}) {
  return <span className="icon" aria-hidden="true"><img src={`/icons/${name}.svg`} alt=""/></span>;
}
export function Navigation({page,go}:{page:Page;go:Navigate}) {
  const active=groupOf[page]??page;
  return <nav aria-label="工作区导航">{groups.map(group=><section className="nav-group" key={group.label}>
    {group.label&&<div className="nav-label">{group.label}</div>}
    {group.links.map(([id,title,icon])=><button key={id} data-component="20:317" className={'nav-link '+(active===id?'active':'')} title={title}
      aria-current={active===id?(page===id?'page':'location'):undefined}
      onClick={()=>go(id)}><Icon name={icon}/>{title}</button>)}
  </section>)}</nav>
}
export function Header({title,summary,action}:{title:string;summary?:string;action?:ReactNode}) {
  return <header className="studio-toolbar page-heading"><div><h1>{title}</h1>{summary&&<p>{summary}</p>}</div>{action&&<div className="toolbar-actions">{action}</div>}</header>;
}
export function Dialog({title,close,children,wide=false}:{title:string;close:()=>void;children:ReactNode;wide?:boolean}) {
  const ref=useRef<HTMLDialogElement>(null);
  const titleId=useId();
  useEffect(()=>{const node=ref.current;if(node&&!node.open)node.showModal();return()=>{if(node?.open)node.close();};},[]);
  return <dialog ref={ref} className={wide?'wide':''} aria-labelledby={titleId} onCancel={event=>{event.preventDefault();close();}} onClick={event=>{
    if(event.target===event.currentTarget){const bounds=event.currentTarget.getBoundingClientRect();
      if(event.clientX<bounds.left||event.clientX>bounds.right||event.clientY<bounds.top||event.clientY>bounds.bottom)close();}
  }}><div className="dialog-heading"><h2 id={titleId}>{title}</h2><button type="button" className="quiet square" aria-label="关闭" onClick={close}>×</button></div>{children}</dialog>;
}
export function Empty({title,text,action}:{title:string;text:string;action?:ReactNode}) {
  return <div className="empty panel"><span className="empty-mark" aria-hidden="true"><img src="/icons/empty.svg" alt=""/></span><h3>{title}</h3><p>{text}</p>{action}</div>
}
export const assetUrl=(id:string)=>`/media/assets/${id}`;
export const captureImage=(id:string)=>`/media/captures/${id}`;
export function AccountIssue({issue}:{issue?:string}){
  const {notice}=useWorkspace();
  if(!issue)return null;
  const descriptions:Record<string,string>={
    accessDenied:'Alpha 拒绝了本次授权请求（HTTP 403）。可打开官网检查账号访问，再回来重试。',
    expired:'Alpha 会话已过期，请重新登录。',
    timeout:'Alpha 授权已超时，请重新登录。',
    sessionOnly:'本次登录仅在当前会话内有效。',
    restoreFailed:'未能恢复上次登录，请重新授权。',
    clearFailed:'未能清除本机保存的登录信息，请重试退出。'
  };
  return <div role="alert" className="error-box">{descriptions[issue]??'暂时无法连接 Alpha 授权服务，请稍后重试。'}
    {issue==='accessDenied'&&<p><a href="https://ai.insea.io/" target="_blank" rel="noopener noreferrer" onClick={event=>{
      if(window.labs){event.preventDefault();void openExternal(event.currentTarget.href).catch(error=>notice(message(error)));}
    }}>打开 Alpha 官网 ↗</a></p>}</div>;
}
export function humanDate(value:string){
  return new Intl.DateTimeFormat('zh-CN',{month:'long',day:'numeric',hour:'2-digit',minute:'2-digit'}).format(new Date(value));
}
