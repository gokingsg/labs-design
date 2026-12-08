import {getDef} from '../../node-canvas/src/flow/registry.js';
import {LABS_TEMPLATES} from '../../node-canvas/src/labs-templates.js';
import {useEffect,useLayoutEffect,useRef,useState, type ReactNode} from 'react';
import {styles} from '../../../packages/render/catalog.mjs';
import {figmaStyles} from '../../../packages/render/figma-styles.mjs';
import {api,message,openExternal} from './api';
import {figmaReferences} from './figmaReferences';
import {Dialog,Empty,Header} from './ui';
import {ChoiceGroup,PreviewCard,SearchField,StudioButton,StudioTag} from './Studio';
import {projectTemplates as templates,templateSections} from './projectTemplates';
import {saveProject} from './Website';
import {useWorkspace} from './workspace';
import './VisualLibrary.css';

type Platform = 'web'|'app'|'mini'|'local';
type LibraryFilter = 'all'|Platform|'favorites';
type Style = {
  id:string; name:string; description:string; colors:string[]; platform:Platform; preview?:string;
  palette?:Record<string,string>; typography?:{
    h1:number; h2:number; body:number; family:string; titleFamily:string; bodyWeight:number;
    headingWeight:number; lineHeight:number; spacing:number[]; radii:number[]; buttonRadius:number;
  };
  layout?:string; layoutType?:string; rules?:string[]; figmaNode?:string; templateNode?:string; source?:string; credit?:string;
};

const figmaFile='https://www.figma.com/design/0yY7mMhzmsd9mpYKFLEwbg/Labs-Design';
const figmaLink=(node:string)=>figmaFile+'?node-id='+node.replace(':','-');
const labels:Record<Platform,string>={web:'网页 / 演示',app:'移动应用',mini:'小程序',local:'本机预设'};
const colorNames:Record<string,string>={
  primary:'主色',primaryText:'主按钮文字',secondary:'辅色',background:'背景',surface:'内容表面',
  surfaceMuted:'浅层背景',sidebar:'侧栏',text:'主文字',textSecondary:'次文字',border:'边框',
  success:'成功',warning:'提醒',danger:'错误'
};
const builtins = figmaStyles as Style[];
const priority=['apple-gallery-web','superhuman-indigo-web','elevenlabs-voice-web','figma-blocks-web','nike-athletic-web','spacex-mission-web','lamborghini-noir-web','tesla-showroom-web','linear-site-web','framer-site-web','raycast-site-web','stripe-site-web'];
const numbered = (id:string)=>priority.includes(id)?priority.indexOf(id):priority.length;
const allStyles:Style[] = [
  ...[...builtins].sort((a,b)=>numbered(a.id)-numbered(b.id)),
  ...(['editorial','green','amber'] as const).map(id=>({...styles[id],id,platform:'local' as const}))
];
const searchable=(query:string,...values:string[])=>query.trim().toLocaleLowerCase().split(/\s+/)
  .every(term=>values.join(' ').toLocaleLowerCase().includes(term));
const tabs: [LibraryFilter,string][] = [
  ['all','全部'],['web',labels.web],['app',labels.app],['mini',labels.mini],['favorites','收藏']
];

function FilterBar({children,query,onQuery,searchLabel}:{children:ReactNode;query:string;onQuery:(value:string)=>void;searchLabel:string}){
  return <div className="visual-toolbar">
    <div className="visual-filters">{children}</div>
    <SearchField label={searchLabel} value={query} onChange={onQuery}/>
  </div>;
}

function StyleCard({style,current,favorite,onOpen,onFavorite,busy}:{style:Style;current:boolean;favorite:boolean;onOpen:()=>void;onFavorite:()=>void;busy:boolean}){
  return <article className="visual-style-card">
    <PreviewCard name={style.name} description={style.description} label={'查看 '+style.name} src={style.preview}
      preview={!style.preview&&<StylePreview style={style} compact/>} selected={current} onClick={onOpen}/>
    <div className="visual-card-control">
      {current&&<StudioTag>当前项目</StudioTag>}
      <Favorite name={style.name} favorite={favorite} busy={busy} onClick={onFavorite}/>
    </div>
  </article>;
}

function Favorite({name,favorite,busy,onClick}:{name:string;favorite:boolean;busy:boolean;onClick:()=>void}){
  return <button type="button" className="visual-favorite quiet" aria-label={(favorite?'取消收藏 ':'收藏 ')+name}
    aria-pressed={favorite} disabled={busy} title={favorite?'取消收藏':'收藏'} onClick={onClick}>
    <svg width="15" height="15" viewBox="0 0 16 16" fill="none" aria-hidden="true"><path d="m8 1.4 2 4 4.4.65-3.2 3.12.75 4.42L8 11.49l-3.95 2.1.75-4.42L1.6 6.05 6 5.4 8 1.4Z" stroke="currentColor" strokeWidth="1.1" strokeLinejoin="round" fill={favorite?'currentColor':'none'}/></svg>
  </button>;
}

function StylePreview({style,compact=false}:{style:Style;compact?:boolean}){
  return <span className={'visual-preview'+(compact?' compact':'')}>
    {style.preview?<img src={style.preview} alt={compact?'':style.name+'的原始预览'} loading={compact?'lazy':'eager'}/>
      :<span className="visual-legacy" role="img" aria-label={compact?undefined:style.name+'色板'} aria-hidden={compact||undefined}>
        {style.colors.map(color=><span key={color} style={{backgroundColor:color}}/>)}
      </span>}
  </span>;
}

function localSpec(style:Style){
  return ['# '+style.name,'',style.description,'','## 本机预设色板',...style.colors.map(color=>'- '+color)].join('\n');
}

// 让标签在深色和浅色样张上都清晰，色块仍采用原始变量。
function swatchInk(hex:string){
  const [r,g,b]=[1,3,5].map(offset=>{
    const value=parseInt(hex.slice(offset,offset+2),16)/255;
    return value<=0.04045?value/12.92:((value+0.055)/1.055)**2.4;
  });
  return 0.2126*r+0.7152*g+0.0722*b>0.179?'#000':'#fff';
}

function StyleSamples({style,spec}:{style:Style;spec:string}){
  const p=style.palette, type=style.typography;
  const colors=Object.entries(p??Object.fromEntries(style.colors.map((c,i)=>['色值 '+(i+1),c])));
  const sampleColors=p?['primary','secondary','sidebar','background'].map(k=>[k,p[k]]):colors;
  const layout=spec.match(/布局骨架\*\*：([^（\n]+)/)?.[1];
  const surface=spec.match(/表面质感\*\*：([^（\n]+)/)?.[1];
  const heading=spec.match(/标题性格为「([^」]+)/)?.[1];
  const fonts=[...spec.matchAll(/fontFamily: "([^"]+)"/g)].map(match=>match[1]);
  return <section className="style-rule-sheet" data-template="28:864">
    <div className="rule-properties">{layout&&<StudioTag>布局　{layout}</StudioTag>}{surface&&<StudioTag>表面　{surface}</StudioTag>}
      {heading&&<StudioTag>标题　{heading}</StudioTag>}{type&&<StudioTag>按钮 / 卡片　{type.buttonRadius}px / {type.radii.at(-1)}px</StudioTag>}</div>
    <h2>视觉样张</h2><div className="rule-samples">
      <div className="sample-stack">{sampleColors.map(([name,color])=><span key={name} style={{background:color,color:swatchInk(color)}} title={colorNames[name]}>{name}</span>)}</div>
      {type&&p&&<><div className="sample-type">{['标题','正文','次级文字'].map((name,i)=><div key={name}><small>{name}</small>
        <b style={{fontFamily:fonts[[0,2,3][i]],fontSize:[32,26,20][i],fontWeight:i?type.bodyWeight:type.headingWeight}}>Aa</b></div>)}</div>
        <div className="sample-example">
          <div className="sample-actions"><span className="sample-action" style={{background:p.primary,color:p.primaryText,borderRadius:type.buttonRadius}}>查看详情</span>
            <span>次要操作</span></div>
          <strong style={{fontFamily:fonts[0],fontWeight:type.headingWeight}}>清晰克制的中文产品界面标题</strong>
          <span style={{fontFamily:fonts[2],lineHeight:type.lineHeight}}>正文行高取自源文件。</span></div>
        <div className="sample-controls"><div className="sample-input">搜索内容…</div><div className="row"><StudioTag>草稿</StudioTag><StudioTag>已就绪</StudioTag></div>
          <small>辅助说明与信息提示</small></div></>}
    </div>
    <h2>色彩角色 · 对应风格变量</h2><div className="role-swatches">{colors.map(([key,color])=><div key={key} style={{background:color,color:swatchInk(color)}}>
      <strong title={colorNames[key]}>{key}</strong><code>{color}</code></div>)}</div>
    <div className="rule-text"><h2>使用规则</h2><p>{style.layout??style.description}</p>
      {style.rules&&<ul>{style.rules.map(rule=><li key={rule}>{rule}</li>)}</ul>}</div>
  </section>;
}

export function StyleLibrary(){
  const {state,project,go,refresh,notice}=useWorkspace();
  const [filter,setFilter]=useState<LibraryFilter>('all');
  const [query,setQuery]=useState('');
  const [detail,setDetail]=useState<Style|null>(null);
  const [busy,setBusy]=useState('');
  const previousCard=useRef<{label:string;offset:number}|null>(null);
  useLayoutEffect(()=>{
    if(detail){
      window.scrollTo(0,0);
    }else if(previousCard.current){
      const {label,offset}=previousCard.current;
      const card=document.querySelector<HTMLButtonElement>('.style-index button[aria-label="'+CSS.escape(label)+'"]');
      card?.focus({preventScroll:true});window.scrollTo(0,offset);
      previousCard.current=null;
    }
  },[detail]);
  function openStyle(style:Style){
    previousCard.current={label:'查看 '+style.name,offset:window.scrollY};
    setDetail(style);
  }
  async function favorite(style:Style){
    setBusy(style.id);
    try{await api('/api/styles/favorite','POST',{id:style.id});await refresh();}
    catch(error){notice(message(error));}
    finally{setBusy('');}
  }
  async function apply(style:Style){
    setBusy('apply');
    try{
      await saveProject({...project,style:style.id});
      await refresh();
      notice('「'+style.name+'」已应用到当前项目。');
      go('website');
    }catch(error){notice(message(error));}
    finally{setBusy('');}
  }
  if(detail)return <StyleDetail key={detail.id} style={detail} current={project.style===detail.id}
    favorite={state.favoriteStyles.includes(detail.id)} busy={Boolean(busy)} onFavorite={()=>void favorite(detail)}
    onApply={()=>void apply(detail)} onBack={()=>setDetail(null)}/>;

  const sections=(['web','app','mini','local'] as const).map(platform=>({
    platform,
    items:allStyles.filter(style=>style.platform===platform &&
      (filter==='all'||filter===platform||filter==='favorites'&&state.favoriteStyles.includes(style.id)) &&
      searchable(query,style.name,style.description,labels[platform]))
  })).filter(({items})=>items.length>0);

  return <main className="page visual-library style-index" data-template="22:450">
    <h1 className="sr-only">风格库</h1>
    <FilterBar query={query} onQuery={setQuery} searchLabel="搜索风格">
      <ChoiceGroup label="风格分类" value={filter} options={tabs} onChange={setFilter}/>
    </FilterBar>
    {sections.map(({platform,items})=><section className="visual-section" key={platform}>
      <h2>{labels[platform]}</h2>
      <div className="studio-gallery">{items.map(style=><StyleCard key={style.id} style={style} current={project.style===style.id}
        favorite={state.favoriteStyles.includes(style.id)} busy={busy===style.id} onOpen={()=>openStyle(style)} onFavorite={()=>void favorite(style)}/>)}</div>
    </section>)}
    {sections.length===0&&<Empty title={filter==='favorites'&&!query?'还没有收藏':'没有匹配的风格'} text={filter==='favorites'&&!query?'收藏的风格会出现在这里。':'可以尝试风格名称或平台。'}
      action={<button onClick={()=>{setFilter('all');setQuery('');}}>查看全部风格</button>}/>}
  </main>;
}

function StyleDetail({style,current,favorite,busy,onFavorite,onApply,onBack}:{
  style:Style; current:boolean; favorite:boolean; busy:boolean; onFavorite:()=>void; onApply:()=>void; onBack:()=>void;
}){
  const {notice,go}=useWorkspace();
  const [tab,setTab]=useState<'preview'|'rules'|'markdown'>('preview');
  const [source,setSource]=useState(style.figmaNode?'':localSpec(style));
  const [sourceError,setSourceError]=useState(false);
  const [attempt,retry]=useState(0);
  useEffect(()=>{
    if(!style.figmaNode)return;
    const controller=new AbortController();
    setSourceError(false);
    fetch('/styles/'+style.id+'.md',{signal:controller.signal}).then(async response=>{
      if(!response.ok)throw Error();
      const text=await response.text();
      if(!text.startsWith('---'))throw Error();
      if(!controller.signal.aborted)setSource(text);
    }).catch(()=>{if(!controller.signal.aborted)setSourceError(true);});
    return ()=>controller.abort();
  },[style,attempt]);
  const featured=style.palette?['primary','text','textSecondary','surface'].map(k=>style.palette![k]):style.colors;
  const show=(url:string)=>void openExternal(url).catch(error=>notice(message(error)));
  const copy=()=>void navigator.clipboard.writeText(source).then(()=>notice('已复制风格规范。')).catch(error=>notice(message(error)));
  return <main className="page visual-library visual-detail" data-template="22:581">
    <header className="studio-toolbar style-detail-bar">
      <div className="row"><StudioButton onClick={onBack}>‹ 全部风格</StudioButton><h1>{style.name}</h1></div>
      <ChoiceGroup label="查看风格" variant="segment" value={tab} onChange={value=>{setTab(value);window.scrollTo(0,0);}}
        options={[[ 'preview','示例页面' ],[ 'rules','风格规则' ],[ 'markdown','DESIGN.md' ]]}/>
      <div className="row"><StudioButton disabled={!source} onClick={copy}>复制给 Agent</StudioButton>
        <StudioButton primary disabled={busy} onClick={current?()=>go('website'):onApply}>{current?'打开网站工作台':'应用到当前项目'}</StudioButton></div>
    </header>
    {tab==='preview'&&<StylePreview style={style}/>}
    {tab==='rules'&&<StyleSamples style={style} spec={source}/>}
    {tab==='markdown'&&<section className="style-source-sheet" data-template="28:1035">{source?<pre tabIndex={0}>{source}</pre>:
      sourceError?<p role="alert">未能读取风格规范。 <StudioButton onClick={()=>retry(n=>n+1)}>重试</StudioButton></p>:<p role="status">正在读取风格规范。</p>}</section>}
    {tab==='preview'&&<section className="style-summary"><div><h2>风格规则</h2><p>{style.layout??style.description}</p></div>
      <div className="sample-colors">{featured.slice(0,4).map((color,i)=><span key={i}><i style={{backgroundColor:color}}/>{color}</span>)}</div></section>}
    <div className="visual-detail-footer">
      <div className="visual-attribution"><span>{style.credit??'本机风格预设'}</span><Favorite name={style.name} favorite={favorite} busy={busy} onClick={onFavorite}/><div className="row wrap">
        {style.figmaNode&&<button type="button" className="visual-link quiet" onClick={()=>show(figmaLink(style.figmaNode!))}>Figma 原件 ↗</button>}
        {style.templateNode&&<button type="button" className="visual-link quiet" onClick={()=>show(figmaLink(style.templateNode!))}>可编辑模板 ↗</button>}
        {style.source&&<button type="button" className="visual-link quiet" onClick={()=>show(style.source!)}>打开来源 ↗</button>}
      </div></div>
    </div>
  </main>;
}

// T38：工作流模板由专业工作台（原画板）的已接入节点组成，点选后在画板插入整条链。
const canvasTemplates=(LABS_TEMPLATES as {id:string;name:string;summary:string;nodes:{key:string;defId:string;x:number}[]}[]).map(item=>({
  id:item.id,name:item.name,summary:item.summary,
  steps:[...item.nodes].sort((a,b)=>a.x-b.x).filter((node,index,all)=>all.findIndex(other=>other.defId===node.defId)===index)
    .map(node=>((getDef(node.defId) as {title?:string}|undefined)?.title??node.defId).replace(/^(输入|输出|编辑|生成|终稿|PPT) · /,''))
}));
function TemplateChain({steps}:{steps:string[]}){
  return <span className="template-chain" aria-hidden="true">{steps.map((step,index)=><span key={index}><i>{step}</i>{index<steps.length-1&&<b>→</b>}</span>)}</span>;
}

export function Inspiration(){
  const {project,go,addCanvasTemplate,notice,refresh}=useWorkspace();
  const [filter,setFilter]=useState<'references'|'templates'|'workflows'>('references');
  const [query,setQuery]=useState('');
  const [template,setTemplate]=useState<typeof templates[number]|null>(null);
  const [selected,setSelected]=useState<typeof figmaReferences[number]|null>(null);
  const [busy,setBusy]=useState(false);
  const sources=figmaReferences.filter(site=>searchable(query,site.name,site.description,...site.details));
  const options=templates.filter(option=>searchable(query,option.name,option.brief));
  const workflows=canvasTemplates.filter(item=>searchable(query,item.name,item.summary,...item.steps));
  const selectedStyle=template&&allStyles.find(style=>style.id===template.id);
  const show=(url:string)=>void openExternal(url).catch(error=>notice(message(error)));

  async function addToProject(){
    if(!template||!selectedStyle)return;
    setBusy(true);
    try{
      await saveProject({...project,style:selectedStyle.id,sections:[...project.sections,...templateSections(template,project.name,template.brief)]});
      await refresh();
      go('website');
    }catch(error){notice(message(error));}
    finally{setBusy(false);}
  }
  return <main className="page visual-library">
    <Header title="灵感与模板"/>
    <FilterBar query={query} onQuery={setQuery} searchLabel="搜索参考或模板">
      <ChoiceGroup label="资料分类" value={filter} onChange={setFilter} options={[[ 'references','参考网站' ],[ 'templates','项目模板' ],[ 'workflows','工作流模板' ]]}/>
    </FilterBar>
    {filter==='references'&&<div className="visual-reference-grid">
      {sources.map(site=><article key={site.figmaNode} className="visual-reference-card">
        <div className="visual-reference-caption"><strong>{site.name}</strong><small>{new URL(site.url).hostname.replace(/^www\./,'')}</small></div>
        <p>{site.description}</p>
        <div className="row between"><button className="visual-link quiet" onClick={()=>setSelected(site)}>查看参考要点</button>
          <button className="quiet" aria-label={'打开 '+site.name+' 来源'} onClick={()=>show(site.url)}>↗</button></div>
      </article>)}
    </div>}
    {filter==='templates'&&<div className="studio-gallery">{options.map(option=><PreviewCard key={option.id} name={option.name}
      description={option.brief} src={'/styles/'+option.id+'.jpg'} onClick={()=>setTemplate(option)}/>)}</div>}
    {filter==='workflows'&&<div className="studio-gallery">{workflows.map(item=><PreviewCard key={item.id} name={item.name}
      label={'在专业工作台插入'+item.name} description={item.summary||item.steps.join(' → ')}
      preview={<TemplateChain steps={item.steps}/>} onClick={()=>addCanvasTemplate(item.id)}/>)}</div>}
    {(filter==='references'?!sources.length:filter==='templates'?!options.length:!workflows.length)&&<Empty title="没有匹配的资料" text="换一个关键词即可浏览其他参考。"
      action={<button onClick={()=>setQuery('')}>清除搜索</button>}/>}
    {selected&&<Dialog title={selected.name} close={()=>setSelected(null)}>
      <p>{selected.description}</p><ul>{selected.details.map(item=><li key={item}>{item}</li>)}</ul>
      <div className="actions"><button type="button" onClick={()=>show(figmaLink(selected.figmaNode))}>Figma 参考 ↗</button>
        <button type="button" className="primary" onClick={()=>show(selected.url)}>打开网站 ↗</button></div>
    </Dialog>}
    {template&&<Dialog title={template.name} close={()=>setTemplate(null)}>
      {selectedStyle&&<StylePreview style={selectedStyle}/>}<p>{template.brief}</p>
      <div className="actions"><button type="button" onClick={()=>setTemplate(null)}>返回</button>
        <button type="button" className="primary" disabled={busy} onClick={()=>void addToProject()}>添加到当前项目结构</button></div>
    </Dialog>}
  </main>;
}

