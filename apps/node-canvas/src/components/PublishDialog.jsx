import { uiError } from '../messages.js';
import { tr, useLang } from '../i18n.js';
import {useEffect,useMemo,useRef,useState} from 'react';
import {service} from '../flow/serviceClient.js';
import {embedded,labsNavigate} from '../labs-bridge.js';
import {selectedProject} from '../flow/projectSelection.js';
import {getDef, defTitle} from '../flow/registry.js';
import {compileAlphaPublish} from '../../shared/alpha-publish.js';

function LocalPublish({graph,selectedId,onClose}){
 const [customName,setName]=useState(null),[scope,setScope]=useState(selectedId?'selected':'all'),[existing,setExisting]=useState(''),[items,setItems]=useState([]),[error,setError]=useState(''),[busy,setBusy]=useState(false),[result,setResult]=useState(null);
 const name=customName??tr('My key visual workflow','我的主视觉功能');
 useEffect(()=>{let alive=true;service('/api/workflows').then(r=>{if(alive)setItems(r.items)}).catch(e=>{if(alive)setError(e.message)});return()=>{alive=false}},[]);
 async function publish(){setBusy(true);setError('');try{
  const g=scope==='selected'?{nodes:graph.nodes.filter(n=>n.id===selectedId),edges:[]}:graph;
  const draft=await service('/api/workflows',{id:existing||undefined,name,graph:g});
  const version=await service(`/api/workflows/${draft.id}/publish`,{});setExisting(draft.id);setResult({id:draft.id,...version});
 }catch(e){setError(e.message);}finally{setBusy(false);}}
 return <>
  <p className="studio-muted">{tr("Publish to Studio on this Mac. Supported functions include key visual generation, refinement, blending, separation, and PNG to SVG.", "发布到这台电脑上的 Studio。支持主视觉生成、精修、融合、分离、PNG 转 SVG 等图像功能。")}</p>
  <label>{tr("Function name", "功能名称")}<input value={name} maxLength={100} onChange={e=>setName(e.target.value)}/></label>
  <label>{tr("Publish to", "发布到")}<select value={existing} onChange={e=>setExisting(e.target.value)}><option value="">{tr("Create a new function", "创建新功能")}</option>{items.filter(w=>!w.id.startsWith('visual-')).map(w=><option value={w.id} key={w.id}>{w.name}{tr(" (new version)", "（新增版本）")}</option>)}</select></label>
  <label>{tr("Publish scope", "发布范围")}<select value={scope} onChange={e=>setScope(e.target.value)}>{selectedId&&<option value="selected">{tr("Selected module (missing inputs become form fields)", "选中的模块（缺少的输入自动变成表单）")}</option>}<option value="all">{tr("Entire canvas (runs in connection order)", "整个画布（按连线顺序执行）")}</option></select></label>
  <p className="studio-muted">{tr("Versions are saved separately. The workflow uses each node’s configured candidate index, defaulting to the first. To choose an image midway, publish generation and refinement separately.", "发布版本独立保存。整条链使用节点配置的候选序号，默认第一张；需要中途选图时，将生成与精修分别发布。")}</p>
  {error&&<p role="alert" className="studio-error" title={error}>{uiError(error)}</p>}
  {result?<div className="publish-success"><strong>{tr(`Version ${result.version} published`, `版本 ${result.version} 已发布`)}</strong><p>{embedded?'已出现在 Labs「应用库」的可用功能中。':tr("The function is now available in Studio.", "在简单页面的功能列表中即可使用。")}</p><code>POST /api/workflows/{result.id}/runs</code><pre>{JSON.stringify({version:result.version,inputs:Object.fromEntries(result.definition.fields.map(f=>[f.key,f.type==='text'?tr("Enter text", "填写内容"):{fileId:tr("Asset ID", "素材 ID"),workflowId:tr("Source workflow ID", "来源工作流 ID")}]))},null,2)}</pre><a className="btn primary" href="#studio" onClick={event=>{onClose();if(embedded){event.preventDefault();labsNavigate('apps');}}}>{embedded?'在应用库中打开':tr("Open Studio", "打开简单页面")}</a></div>:<button className="btn primary" disabled={busy} onClick={publish}>{busy?tr("Publishing…", "正在发布…"):tr("Publish to local Studio", "发布到本机 Studio")}</button>}
 </>;
}

function AlphaPublish({graph,selectedId}){
 const lang=useLang();
 const [projectId]=useState(selectedProject),[project,setProject]=useState(null),[projectError,setProjectError]=useState('');
 const [customName,setName]=useState(null);
 const deck=graph.nodes.some(n=>n.defId==='design.presentation');
 const name=customName??(deck?tr('My online presentation workspace','我的 PPT 在线工作台'):tr('My online function','我的在线功能'));
 const [scope,setScope]=useState(selectedId?'connected':'all'),[requirements,setRequirements]=useState('');
 const [busy,setBusy]=useState(false),[error,setError]=useState(''),[result,setResult]=useState(null),[copied,setCopied]=useState(false);
 const taskRef=useRef(null),taskDetailsRef=useRef(null);
 useEffect(()=>{let alive=true;service('/api/projects').then(r=>{
  const current=r.items.find(p=>p.id===projectId);if(!current)throw Error(tr("The selected Alpha project could not be found.", "找不到当前 Alpha 项目。"));if(alive)setProject(current);
 }).catch(e=>{if(alive)setProjectError(e.message)});return()=>{alive=false}},[projectId]);
 const analysis=useMemo(()=>{
  if(!project)return null;
  try{return {manifest:compileAlphaPublish({graph,name,scope,selectedId,requirements,project})};}
  catch(e){return {error:e.message};}
 },[graph,name,scope,selectedId,requirements,project]);
 useEffect(()=>{setResult(null);setCopied(false);setError('');},[name,scope,requirements]);
 const manifest=result?.kit.manifest||analysis?.manifest;
 const jsonPayload=useMemo(()=>result?JSON.stringify(result.kit):'',[result]);
 const payloadSize=useMemo(()=>{
  const bytes=new Blob([jsonPayload]).size;
  return bytes<1048576?`${Math.ceil(bytes/1024)} KB`:`${(bytes/1048576).toFixed(1)} MB`;
 },[jsonPayload]);
 async function prepare(){
  setBusy(true);setError('');setCopied(false);
  try{
   const chosen=analysis.manifest;
   const cleanGraph={nodes:chosen.nodes.map(({id,defId,params})=>({id,defId,params})),edges:chosen.edges};
   const prepared=await service('/api/alpha-publish/prepare',{graph:cleanGraph,name,scope:'all',requirements});
   if(prepared.kit.manifest.project.id!==projectId)throw Error(tr("The selected project changed. Reopen this dialog.", "运行项目已变化，请重新打开发布窗口。"));
   setResult(prepared);
  }
  catch(e){setError(e.status===404?tr("Alpha handoff requires a newer version of the app.", "当前后台尚未支持 Alpha 交接，请使用新版应用。"):e.message);}
  finally{setBusy(false);}
 }
 async function copyTask(){
  try{
   if(window.seaAlphaPublish?.copyTask)await window.seaAlphaPublish.copyTask(result.launchText);
   else await navigator.clipboard.writeText(result.launchText);
   setCopied(true);setError('');
  }
  catch{if(taskDetailsRef.current)taskDetailsRef.current.open=true;taskRef.current?.focus();taskRef.current?.select();setError(tr("Automatic copying is unavailable. Copy the selected instructions below.", "自动复制不可用，请复制下方已选中的简短说明。"));}
 }
 function downloadKit(){
  const blob=new Blob([jsonPayload],{type:'application/json;charset=utf-8'}),url=URL.createObjectURL(blob),a=document.createElement('a');
  a.href=url;a.download=result.filename;a.click();setTimeout(()=>URL.revokeObjectURL(url),30000);
 }
 return <>
  <p className="studio-muted">{tr("Use the canvas nodes, connections, and settings to prepare the workflow links for the Alpha project’s built-in agent.", "自动读取节点、连线和参数，把对应的 Alpha 链接交给项目内置 Agent，搭建在线前端。")}</p>
  <div className="publish-project">{tr("Alpha project", "Alpha 项目")}{' '}<strong>{project?`${project.name} · ${project.id}`:projectId}</strong></div>
  {!result&&<fieldset disabled={busy} className="publish-fields">
   <label>{tr("Function name", "功能名称")}<input aria-label={tr("Online function name", "在线功能名称")} value={name} maxLength={100} onChange={e=>setName(e.target.value)}/></label>
   <label>{tr("Handoff scope", "交接范围")}<select aria-label={tr("Alpha handoff scope", "Alpha 交接范围")} value={scope} onChange={e=>setScope(e.target.value)}>
    {selectedId&&<option value="connected">{tr("Current chain (includes all connected nodes)", "当前功能链（自动包含所有关联节点）")}</option>}
    <option value="all">{tr("Entire canvas", "整个画布")}</option>
   </select></label>
   <label>{tr("Page requirements (optional)", "页面要求（可选）")}<textarea aria-label={tr("Page requirements", "页面要求")} rows={2} maxLength={4000} value={requirements} placeholder={tr("Example: use Studio’s paper-like style and prioritize desktop.", "例如：沿用 Studio 的纸感风格，优先支持桌面。")} onChange={e=>setRequirements(e.target.value)}/></label>
   <p className="studio-muted publish-instruction">{tr("The handoff includes workflow links, connections, and run settings. It excludes briefs, images, results, and resource contents.", "仅交接功能框架：保留节点链接、连线与运行设置，不携带需求正文、图片、生成结果或资源正文。")}</p>
  </fieldset>}
  {result&&<div className="publish-ready-name"><strong>{manifest.name}</strong><button className="btn" onClick={()=>{setResult(null);setCopied(false);setError('')}}>{tr("Edit settings", "修改设置")}</button></div>}
  {manifest&&<div className="alpha-publish-summary">
   <strong>{tr(
    `${manifest.nodes.length} nodes · ${manifest.edges.length} connections · ${manifest.workflows.length} workflows`,
    `${manifest.nodes.length} 个节点 · ${manifest.edges.length} 条连线 · ${manifest.workflows.length} 个工作流`
   )}</strong>
   <div className="publish-node-list">{manifest.nodes.map(n=><span key={n.id}>{defTitle(getDef(n.defId),lang) || n.title}</span>)}</div>
   <ul className="publish-alpha-links">{manifest.workflows.map(w=><li key={w.role}><span>{defTitle(getDef(manifest.nodes.find(n=>n.workflow?.id===w.id)?.defId),lang) || w.title}</span><a href={w.url} target="_blank" rel="noreferrer">{w.url}</a></li>)}</ul>
   {!!manifest.selections.length&&<p className="publish-selection-note">{tr("The user will select a style before starting full-deck generation.", "会保留用户选用风格后，再点击生成整套的步骤。")}</p>}
  </div>}
  {(projectError||analysis?.error||error)&&<p role="alert" className="studio-error" title={projectError||analysis?.error||error}>{uiError(projectError||analysis?.error||error)}</p>}
  {!result?<><p className="studio-muted publish-instruction">{tr("Download the framework JSON, then upload it and paste the short instructions in Alpha.", "生成后下载框架 JSON，再到 Alpha 上传文件并粘贴简短说明。")}</p><button className="btn primary" disabled={busy||!analysis?.manifest} onClick={prepare}>{busy?tr("Preparing canvas…", "正在整理画布…"):tr("Prepare Alpha build task", "生成 Alpha 搭建任务")}</button></>:<div className="publish-success alpha-publish-result">
   <strong>{tr(`Framework JSON ready · ${payloadSize}`, `框架 JSON 已准备好 · ${payloadSize}`)}</strong>
   <p>{tr("Download the framework, then copy the instructions and open Alpha. Upload the JSON, paste the instructions, and send.", "先下载框架文件，再复制说明并打开 Alpha。上传 JSON、粘贴说明后发送即可。")}</p>
   <div className="publish-actions">
    <button className="btn primary" onClick={downloadKit}>{tr("Download framework JSON", "下载框架 JSON")}</button>
    <a className="btn" href={result.assistantUrl} target="_blank" rel="noreferrer" onClick={()=>{void copyTask()}}>{tr("Copy instructions and open Alpha Agent", "复制说明并打开 Alpha Agent")}</a>
    <button className="btn" onClick={copyTask}>{copied?tr("Instructions copied", "已复制简短说明"):tr("Copy short instructions", "复制简短说明")}</button>
   </div>
   <details ref={taskDetailsRef} className="publish-task-details"><summary>{tr("View or copy the short instructions", "查看或手动复制简短说明")}</summary><textarea ref={taskRef} className="publish-task" aria-label={tr("Alpha build instructions", "Alpha 搭建说明")} rows={6} readOnly value={result.launchText}/></details>
   <p className="studio-muted">{tr("The canvas handoff is ready. Check the publishing status and site URL in Alpha Agent.", "这里完成的是画布交接。网站是否上线，以 Alpha Agent 返回的发布状态和访问地址为准。")}</p>
  </div>}
 </>;
}

export default function PublishDialog({graph,selectedId,onClose}){
 useLang();
 // Keep the opened graph stable while backend health checks re-render the canvas.
 const [snapshot]=useState(graph),[selected]=useState(selectedId);
 const [destination,setDestination]=useState(()=>graph.nodes.some(n=>['prompt.creative','design.slideStyle','design.slideStyleAuto','design.presentation','design.palette'].includes(n.defId))?'alpha':'local');
 return <div className="dialog-backdrop"><section className={`publish-panel${destination==='alpha'?' publish-panel-alpha':''}`} role="dialog" aria-modal="true" aria-label={tr("Publish a frontend function", "发布前端功能")}>
  <button className="publish-close" aria-label={tr("Close", "关闭")} onClick={onClose}>×</button>
  <p className="studio-eyebrow">{tr('WORKFLOW → FUNCTION','工作流 → 功能')}</p><h2>{tr("Publish as a frontend function", "发布为前端功能")}</h2>
  <div className="publish-destinations" aria-label={tr("Publishing destination", "发布方式")}>
   <button aria-pressed={destination==='alpha'} onClick={()=>setDestination('alpha')}>{tr("Alpha online frontend", "Alpha 在线前端")}</button>
   <button aria-pressed={destination==='local'} onClick={()=>setDestination('local')}>{tr("Local Studio", "本机 Studio")}</button>
  </div>
  {destination==='alpha'?<AlphaPublish graph={snapshot} selectedId={selected}/>:<LocalPublish graph={snapshot} selectedId={selected} onClose={onClose}/>}
 </section></div>;
}
