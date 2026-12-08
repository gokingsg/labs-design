import {ChoiceGroup,StudioTag} from './Studio';
import {WebsiteHistory} from './WebsiteHistory';
import {useState} from 'react';
import {api,message} from './api';
import {styles as styleCatalog} from '../../../packages/render/catalog.mjs';
import {chooseVariant,getModule,moduleNames} from '../../../packages/modules/catalog.mjs';
import type {ModuleSection} from '../../../packages/modules/catalog.mjs';
import {defaultSection,ModuleBrowser,VariantPicker,WebsiteArtboard} from './WebsiteCanvas';
import {WebsiteOptions} from './WebsiteOptions';
import {Dialog,Empty,Header,humanDate} from './ui';
import type {Export,Project} from './types';
import {useWorkspace} from './workspace';

export {moduleNames};
type WebsiteProject=Omit<Project,'sections'>&{sections:ModuleSection[]};
const styles=styleCatalog as Record<string,{name:string;colors:string[];description:string}>;
const section=(kind:string,title=moduleNames[kind],body=''):ModuleSection=>({...defaultSection(kind),title,body});
export const starter=(name:string,brief:string)=>[section('hero',name,brief),section('agenda'),section('signup')];
export function saveProject(project:WebsiteProject) {
  return api<WebsiteProject>('/api/projects/'+project.id,'PUT',project);
}
const preview=(project:Project, file='index.html')=>project.website?`/preview/${project.website.id}/${file}`:'';

export function WebsiteWorkbench() {
  const {state,project,refresh,go}=useWorkspace();
  const [draft,setDraft]=useState<WebsiteProject>(project);
  const [stage,setStage]=useState<'structure'|'content'|'design'>(project.website?'design':'structure');
  const [selectedId,setSelected]=useState(project.sections[0]?.id);
  const [library,setLibrary]=useState(false);
  const [report,setReport]=useState(false);
  const [versions,setVersions]=useState(false);
  const [plan,setPlan]=useState(false);
  const [mode,setMode]=useState<'desktop'|'mobile'>('desktop');
  const [issue,setIssue]=useState('');
  const [busy,setBusy]=useState(false);
  const [piOpen,setPiOpen]=useState(false);
  const [piText,setPiText]=useState('');
  const [piBusy,setPiBusy]=useState(false);
  const [suggestion,setSuggestion]=useState<{sections:ModuleSection[];model:string}>();
  const [past,setPast]=useState<ModuleSection[][]>([]);
  const [future,setFuture]=useState<ModuleSection[][]>([]);
  const item=draft.sections.find(row=>row.id===selectedId)??draft.sections[0];
  const module=item&&getModule(item.kind);
  const pending=JSON.stringify(draft.sections)!==JSON.stringify(project.sections)||draft.style!==project.style||draft.brief!==project.brief;
  const website=project.website;
  const assets=state.assets.filter(asset=>asset.projectId===project.id&&asset.adopted);
  const assetPaths=Object.fromEntries(assets.map(asset=>['asset:'+asset.id,'/media/assets/'+asset.id]));

  function setSections(rows:ModuleSection[],remember=true){
    if(remember){setPast([...past.slice(-39),draft.sections]);setFuture([]);}
    setDraft({...draft,sections:rows});
  }
  function add(kind:string,index=draft.sections.length){
    if(draft.sections.length===32){setIssue('单页最多容纳 32 个区块。');return;}
    if(!getModule(kind))return;
    const next=defaultSection(kind);
    const rows=[...draft.sections];
    rows.splice(index,0,next);
    setSections(rows);
    setSelected(next.id);
    setIssue('');
  }
  function update(change:Partial<ModuleSection>,remember=false){
    if(item)setSections(draft.sections.map(row=>row.id===item.id?{...row,...change}:row),remember);
  }
  function move(id:string,index:number){
    const from=draft.sections.findIndex(row=>row.id===id);
    if(from<0||index===from||index===from+1)return;
    const rows=[...draft.sections];
    const [row]=rows.splice(from,1);
    rows.splice(index>from?index-1:index,0,row);
    setSections(rows);setSelected(id);
  }
  function reorder(offset:number){
    if(!item)return;
    const index=draft.sections.findIndex(row=>row.id===item.id);
    if(index+offset<0||index+offset>=draft.sections.length)return;
    move(item.id,index+offset+(offset>0?1:0));
  }
  function undo(){
    if(!past.length)return;
    setDraft({...draft,sections:past.at(-1)!});
    setPast(past.slice(0,-1));
    setFuture([draft.sections,...future]);
  }
  function redo(){
    if(!future.length)return;
    setDraft({...draft,sections:future[0]});
    setPast([...past,draft.sections]);
    setFuture(future.slice(1));
  }
  async function save(target?:typeof stage) {
    setIssue('');setBusy(true);
    try{const saved=await saveProject(draft);setDraft(saved);await refresh();if(target)setStage(target);}
    catch(error){setIssue(message(error));}
    finally{setBusy(false);}
  }
  async function render(){
    setIssue('');setPlan(false);setBusy(true);
    try{
      await saveProject(draft);
      const rendered=await api<WebsiteProject>(`/api/projects/${draft.id}/render`,'POST');
      setDraft(rendered);setStage('design');await refresh();
    }catch(error){setIssue(message(error));await refresh().catch(()=>{});}
    finally{setBusy(false);}
  }
  async function suggest(){
    setIssue('');setPiBusy(true);
    try{
      const current=await saveProject(draft);
      setDraft(current);await refresh();
      const found=await api<{sections:ModuleSection[];model:string}>(`/api/projects/${draft.id}/suggest-content`,'POST',{instructions:piText});
      setSuggestion(found);
    }catch(error){setIssue(message(error));}
    finally{setPiBusy(false);}
  }
  const headings={structure:'白模编排',content:'内容编辑',design:'设计预览'};
  const summaries={structure:'将模块拖到主画布，调整顺序并选择布局变体。',content:'按模块的字段编辑内容。主画布同步呈现当前文案和媒体。',design:'审阅浏览器渲染结果与页面检查。桌面和移动端通过后可导出。'};
  return <main className="page website-workbench"><Header title={headings[stage]} summary={summaries[stage]} action={<div className="row">{pending&&<span className="badge">有本机草稿</span>}<button onClick={()=>setVersions(true)}>设计版本</button></div>}/>
    <div className="row spread website-stages"><ChoiceGroup label="网站阶段" variant="segment" value={stage}
      options={[[ 'structure','白模' ],[ 'content','内容' ],[ 'design','设计' ]]} onChange={next=>{setIssue('');setStage(next);}}/>
    {stage==='design'&&website&&<button onClick={()=>setMode(mode==='desktop'?'mobile':'desktop')}>查看 {mode==='desktop'?'375':'1440'} px</button>}
    <span className="muted">{website?`设计 v${website.version}`:draft.sections.length?`${draft.sections.length} 个区块`:''}</span></div>
    <div className="workbench">
      <section className="panel tinted block-list website-outline"><h2>页面区块</h2>
        {draft.sections.map((row,index)=><button className="website-outline-row quiet" aria-pressed={item?.id===row.id} key={row.id}
          onClick={()=>setSelected(row.id)}><strong>{row.title||moduleNames[row.kind]}</strong><small>{index+1}</small></button>)}
        {stage==='structure'&&<><button className="quiet insert" aria-expanded={library} onClick={()=>setLibrary(!library)}>{library?'关闭模块库':'＋ 插入模块'}</button>
          {library&&<ModuleBrowser add={add}/>}</>}
      </section>
      <section className="panel website-paper">
        {stage==='design'&&website&&!pending?<div className="website-proof-wrap"><h2>{project.name}</h2><p className="muted">{project.brief}</p>
          <div className={`website-proof ${mode}`}><img alt={`${mode==='desktop'?'1440':'375'} 像素渲染证据`} src={preview(project,`preview-${mode}.png`)}/></div>
          <button onClick={()=>setReport(true)}>查看互动预览</button>
        </div>:<WebsiteArtboard sections={draft.sections} mode={stage} selected={item?.id} style={styles[draft.style]} assets={assetPaths}
          select={setSelected} insert={add} move={move}>
          <Empty title="先搭建页面结构" text="从基础白模开始，或逐个插入区块。" action={<button className="primary" onClick={()=>{
            const rows=starter(project.name,project.brief);setSections(rows);setSelected(rows[0].id);
          }}>使用基础白模</button>}/>
        </WebsiteArtboard>}
        {stage==='design'&&(!website||pending)&&<p className="muted website-proof-wrap">请确认生成计划，完成当前草稿的双宽渲染与检查。</p>}
      </section>
      <section className="panel tinted workbench-inspector">
        {stage==='design'?<><h2>本机检查</h2><div className="stack">
          <span>桌面 1440 px　{website&&!pending?'已渲染':'待渲染'}</span><span>移动 375 px　{website&&!pending?'已渲染':'待渲染'}</span>
          <span>页面检查　{website&&!pending?`${website.checks.filter(check=>check.passed).length} 项通过`:'待检查'}</span>
          {website&&!pending&&<button onClick={()=>setReport(true)}>查看检查报告</button>}
        </div><button disabled={busy||!draft.sections.length} onClick={()=>setPlan(true)}>{website?'重新检查':'确认生成计划'}</button></>:
        stage==='content'&&item?<><WebsiteOptions section={item} assets={assets} update={update}/>
          <button className="quiet" onClick={()=>{setPiOpen(true);setIssue('');}}>用 Pi 建议内容</button></>:<>
          <h2>{item?(`${moduleNames[item.kind]}属性`):'白模属性'}</h2>
          <label>项目风格<select value={draft.style} onChange={event=>setDraft({...draft,style:event.target.value})}>
            {Object.entries(styles).map(([key,style])=><option value={key} key={key}>{style.name}</option>)}</select></label>
          <div className="website-style-preview" aria-label="当前风格色板">{styles[draft.style]?.colors.map(color=><i style={{background:color}} key={color}/>)}</div>
          {item&&module&&<><VariantPicker module={module} variant={chooseVariant(module,item.variant)} set={variant=>update({variant},true)}/>
            <p className="muted">调整区块</p><div className="row wrap">
              <button onClick={()=>reorder(-1)} disabled={draft.sections[0]?.id===item.id}>上移</button>
              <button onClick={()=>reorder(1)} disabled={draft.sections.at(-1)?.id===item.id}>下移</button>
              <button disabled={draft.sections.length>=32} onClick={()=>{const next={...item,id:crypto.randomUUID(),title:item.title+'副本'};
                const rows=[...draft.sections];rows.splice(rows.findIndex(row=>row.id===item.id)+1,0,next);
                setSections(rows);setSelected(next.id);}}>复制</button>
              <button className="quiet" onClick={()=>setSections(draft.sections.filter(row=>row.id!==item.id))}>移除</button>
            </div></>}
          <div className="row wrap"><button type="button" disabled={!past.length} onClick={undo}>撤销结构修改</button>
            <button type="button" disabled={!future.length} onClick={redo}>重做</button></div>
        </>}
      </section>
    </div>
    {issue&&!piOpen&&<p role="alert" className="error-box">{issue}</p>}
    <div className="actions"><div className="row"><button onClick={()=>go('capture')}>从参考导入</button>{pending&&<button disabled={busy} onClick={()=>void save()}>保存草稿</button>}</div>
      {stage==='structure'?<button className="primary" disabled={busy||!draft.sections.length} onClick={()=>void save('content')}>确认白模，填写内容</button>:stage==='content'?<button className="primary" disabled={busy||!draft.sections.length} onClick={()=>setPlan(true)}>确认网站生成计划</button>:
        <button className="primary" disabled={busy||!website||pending||website.checks.some(check=>!check.passed)} onClick={()=>go('export')}>前往交付与导出</button>}
    </div>
    {busy&&<p role="status" className="muted">正在保存或渲染，请稍候。</p>}
    {plan&&<Dialog title="确认网站生成计划" close={()=>setPlan(false)}>
      <p>{draft.name} · {draft.sections.length} 个区块 · {styles[draft.style]?.name}</p><p className="muted">用所选模块、内容和风格生成网站，并实测 1440 px 与 375 px 两个宽度。</p>
      <ul>{draft.sections.map(row=><li key={row.id}>{row.title||moduleNames[row.kind]}</li>)}</ul><div className="actions"><button onClick={()=>setPlan(false)}>返回修改</button><button className="primary" onClick={()=>void render()}>生成并检查</button></div>
    </Dialog>}
    {piOpen&&<Dialog title="用 Pi 建议内容" close={()=>{if(!piBusy){setPiOpen(false);setIssue('');setSuggestion(undefined);}}}>
      <p>Pi 会使用已配置的模型，根据项目简述和模块字段生成建议。你可以检查建议后采用。</p>
      <label>补充要求<textarea maxLength={2000} rows={3} value={piText} onChange={e=>setPiText(e.currentTarget.value)}/></label>
      {issue&&<p role="alert" className="error-box">{issue}</p>}
      {suggestion&&<><p>{suggestion.model||'Pi'} 已返回建议。</p><div className="website-suggestion">
        {suggestion.sections.map(section=><details key={section.id}><summary>{section.title}</summary>
          <pre>{JSON.stringify(section.options??{},null,2)}</pre></details>)}
      </div></>}
      <div className="actions"><button disabled={piBusy} onClick={()=>void suggest()}>{piBusy?'正在请求 Pi':'生成建议'}</button>
        {suggestion&&<button className="primary" onClick={()=>{setSections(suggestion.sections);setPiOpen(false);setSuggestion(undefined);}}>采用建议</button>}</div>
    </Dialog>}
    {versions&&<WebsiteHistory project={project} close={()=>setVersions(false)} restored={saved=>{
      setDraft(saved);setSelected(saved.sections[0]?.id);setStage('design');setIssue('');setVersions(false);void refresh();
    }}/>}
    {report&&website&&<Dialog title="页面检查报告" wide close={()=>setReport(false)}>
      <div className="two-col"><div><p>桌面 1440 px · 移动 375 px · {website.generatedBy}</p>
        {website.checks.map(check=><div className="detail-line" key={check.label}><span>{check.label}</span><strong>{check.passed?'通过':'受阻'}</strong></div>)}
      </div><iframe title="隔离的网站预览" className="sandbox-preview" src={preview(project)} sandbox="allow-scripts"/></div>
    </Dialog>}
  </main>;
}

export function Delivery(){
  const {state,project,go,refresh,notice}=useWorkspace();
  const [busy,setBusy]=useState(false);
  const [error,setError]=useState('');
  const ready=project.website&&project.website.widths.length===2&&project.website.checks.every(check=>check.passed);
  const records=state.exports.filter(item=>item.projectId===project.id);
  async function run(){
    setBusy(true);setError('');
    try{const record=await api<Export>(`/api/projects/${project.id}/export`,'POST');await refresh();
      const link=document.createElement('a');link.href='/download/'+record.id;link.click();notice('网站代码已打包。');
    }catch(error){setError(message(error));await refresh().catch(()=>{});}finally{setBusy(false);}
  }
  return <main className="page"><Header title="交付与导出" summary="导出已通过桌面与移动端检查的网站代码。"/>
    <div className="two-col"><section className="panel delivery-checks"><h2>网站代码 ZIP</h2>
      <div className="detail-line"><span>桌面 1440 px</span><strong><StudioTag tone={project.website?'ok':'warn'}>{project.website?'已渲染':'缺少渲染'}</StudioTag></strong></div>
      <div className="detail-line"><span>移动 375 px</span><strong><StudioTag tone={project.website?'ok':'warn'}>{project.website?'已渲染':'缺少渲染'}</StudioTag></strong></div>
      <div className="detail-line"><span>页面检查</span><strong><StudioTag tone={ready?'ok':'warn'}>{ready?'通过':'待处理'}</StudioTag></strong></div>
      {error&&<p role="alert" className="error-box">{error}</p>}
      <div className="row"><button onClick={()=>go('website')}>返回网站工作台</button><button className="primary" disabled={!ready||busy} onClick={()=>void run()}>{busy?'正在打包':'导出网站 ZIP'}</button></div>
    </section><section className="panel tinted"><h2>交付内容</h2><p className="muted">导出包可离线打开，包含以下内容。</p>
      <ul className="delivery-contents"><li>HTML 与 CSS 源码</li><li>桌面 1440 px 与移动 375 px 截图</li><li>设计版本号与生成方式</li><li>页面检查清单</li></ul>
      <p className="muted small">导出前必须完成两个宽度的渲染。未渲染时导出按钮保持禁用。</p></section></div>
    <h2 className="section-title">导出记录</h2>
    {records.length?<div className="list panel tight">{records.map(record=><div className="list-row" key={record.id}><div><strong>{record.name}</strong><span className="muted">{humanDate(record.at)}{record.error?` · ${record.error}`:''}</span></div>{record.status==='ok'?<a className="button" href={'/download/'+record.id}>下载 ZIP</a>:<span className="error-text">受阻</span>}</div>)}</div>:
      <Empty title="还没有导出记录" text="检查通过后导出网站 ZIP，记录会保留在这里并可再次下载。"/>}
  </main>;
}
