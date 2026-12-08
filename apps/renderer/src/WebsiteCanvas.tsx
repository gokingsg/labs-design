import {useEffect,useMemo,useRef,useState} from 'react';
import type {DragEvent,ReactNode} from 'react';
import {closestCenter,DndContext,KeyboardSensor,PointerSensor,useSensor,useSensors,type Modifier} from '@dnd-kit/core';
import {SortableContext,sortableKeyboardCoordinates,useSortable,verticalListSortingStrategy} from '@dnd-kit/sortable';
import {CSS} from '@dnd-kit/utilities';
import {AnimatePresence,motion,useReducedMotion} from 'motion/react';
import {categoryNames,chooseVariant,getModule,moduleDefinitions,moduleNames,moduleProperties} from '../../../packages/modules/catalog.mjs';
import type {ModuleDefinition,ModuleSection} from '../../../packages/modules/catalog.mjs';
import {ModuleView} from '../../../packages/modules/src/registry.mjs';
import {ModuleSchematic} from '../../../packages/modules/src/schematics.mjs';
import '../../../packages/modules/src/styles.css';
import './WebsiteCanvas.css';

const inserted='application/x-design-canvas-module';
const zoomLevels=[.45,.6,.75,.9,1,1.1,1.25];
export const variantLabels:Record<string,string>={
  centered:'居中陈列','split-media':'图文并排','route-led':'链接入口',signature:'品牌原式',
  'stacked-disclosures':'折叠式问答','linked-visual':'配图式问答','labeled-horizontal-bars':'横向条形图',
  'equal-weight':'等权陈列','featured-and-supporting':'主次卡片','filter-and-results':'筛选与结果',
  'multi-card-rail':'多卡片滑轨','lead-and-next-preview':'主卡片与预览','side-by-side':'并排比较',
  'switchable-detail':'切换详情','tabs-left':'左侧标签','tabs-top':'顶部标签',wave:'波纹横幅',
  'lead-story-and-links':'头条与链接','compact-updates':'紧凑更新','centered-action':'居中行动按钮',
  'split-action-band':'分栏行动横幅','metric-strip':'指标横条','dial-panels':'仪表面板',
  'reading-column':'阅读单列','statement-block':'陈述区块','statement-and-rows':'陈述与列表',
  'linked-columns':'关联双列','copy-then-media':'文字在前','media-then-copy':'媒体在前',
  'rail-and-detail':'滑轨与详情','brand-and-sitemap':'品牌与站点地图','subscription-and-sitemap':'订阅与站点地图',
  'introduction-and-fields':'简介与字段','fields-beside-media':'表单位于媒体旁','horizontal-strip':'横向条带',
  'logo-matrix':'标志矩阵','hero-base':'首屏基础','single-bar':'单层导航','utility-band':'辅助导航条',
  'plan-panels':'方案面板','usage-table':'用量表格','stage-sequence':'阶段序列','diagram-and-stages':'图解与阶段',
  'inline-notice':'行内提示','centered-announcement':'居中公告',inline:'行内排列',
  'top-tabs':'顶部标签','side-tabs':'侧边标签','single-quotation':'精选单条引语','quote-collection':'引语合集',
  'wide-player':'宽屏播放器','diagram-and-playback-entry':'图示与播放入口'
};

export function ModuleBrowser({add,disabled=false}:{add:(kind:string)=>void;disabled?:boolean}){
  const [query,setQuery]=useState('');
  const [category,setCategory]=useState('');
  const modules=useMemo(()=>Object.values(moduleDefinitions).filter(module=>(!category||category===module.category)&&
    (!query||[module.name,module.id].some(value=>value.toLowerCase().includes(query.toLowerCase().trim())))),[query,category]);
  const categories=[...new Set(Object.values(moduleDefinitions).map(module=>module.category))];
  return <div className="website-module-browser">
    <input aria-label="搜索模块" placeholder="搜索模块" type="search" value={query} onChange={e=>setQuery(e.currentTarget.value)}/>
    <select aria-label="模块分类" value={category} onChange={e=>setCategory(e.currentTarget.value)}>
      <option value="">全部分类</option>{categories.map(key=><option key={key} value={key}>{categoryNames[key]??key}</option>)}
    </select>
    <div className="website-module-list" role="list" aria-label="可用模块">
      {modules.map(module=><div key={module.id} role="listitem"><button type="button" className="website-module-card" disabled={disabled}
        draggable={!disabled} onDragStart={event=>{event.dataTransfer.setData(inserted,module.id);event.dataTransfer.effectAllowed='copy';}}
        onClick={()=>add(module.id)}>
        <ModuleSchematic id={module.id}/><strong>{module.name}</strong><small>{module.variants.length} 个变体</small>
      </button></div>)}
    </div>
    {modules.length===0&&<p className="muted">没有匹配的模块。</p>}
  </div>;
}

type Props={sections:ModuleSection[];mode:'structure'|'content'|'design';selected?:string;
  style:unknown;assets:Record<string,string>;select:(id:string)=>void; insert:(kind:string,index:number)=>void;
  move:(id:string,index:number)=>void;children?:ReactNode};

// 区块排序与进出场迁自 design-canvas WireframeCanvas：dnd-kit 负责拖拽与键盘排序，Motion 负责位移动画。
// 从模块库插入仍用原生拖放，载荷类型与源项目一致。
function SortableSection({id,enabled,reduced,scale,children}:{id:string;enabled:boolean;reduced:boolean;scale:number;
  children:(handle:ReturnType<typeof useSortable>)=>ReactNode}){
  const item=useSortable({id,disabled:!enabled,transition:reduced?null:{duration:220,easing:'ease-out'}});
  return <div ref={item.setNodeRef} data-sorting={item.isDragging||undefined}
    style={{position:'relative',transform:CSS.Translate.toString(item.transform&&{...item.transform,y:item.transform.y/scale}),transition:item.transition,zIndex:item.isDragging?3:undefined}}>
    <motion.div layout={reduced||item.active!==null?false:'position'}
      initial={reduced?false:{opacity:0,scale:.97}} animate={{opacity:1,scale:1}}
      exit={reduced?undefined:{opacity:0,scale:.97}} transition={{duration:reduced?0:.22}}>
      {children(item)}
    </motion.div>
  </div>;
}

export function WebsiteArtboard({sections,mode,selected,style,assets,select,insert,move,children}:Props){
  const [zoom,setZoom]=useState<number|null>(null);
  const [width,setWidth]=useState<'desktop'|'mobile'>('desktop');
  const [dropIndex,setDrop]=useState<number|null>(null);
  const [sortIndex,setSortIndex]=useState<number|null>(null);
  const viewport=useRef<HTMLDivElement>(null);
  const [available,setAvailable]=useState(640);
  const reduced=Boolean(useReducedMotion());
  const sensors=useSensors(useSensor(PointerSensor,{activationConstraint:{distance:7}}),
    useSensor(KeyboardSensor,{coordinateGetter:sortableKeyboardCoordinates}));
  useEffect(()=>{
    const pane=viewport.current;
    if(!pane)return;
    const observe=new ResizeObserver(entries=>setAvailable(Math.max(100,entries[0].contentRect.width)));
    observe.observe(pane);
    return ()=>observe.disconnect();
  },[]);
  useEffect(()=>{
    if(selected)viewport.current?.querySelector(`[data-section="${selected}"]`)?.scrollIntoView({block:'nearest'});
  },[selected,sections.length]);
  const artboardWidth=width==='desktop'?880:375;
  const fit=Math.min(1,available/artboardWidth);
  const scaleNow=zoom??fit;
  const editable=mode==='structure';
  // 拖拽锁定为纵向。碰撞检测用屏幕坐标；画板有 CSS zoom，显示位移在 SortableSection 内换算。
  const vertical:Modifier=({transform})=>({...transform,x:0});
  function scale(step:number){
    const start=zoomLevels.filter(level=>level<=scaleNow).length-1;
    setZoom(zoomLevels[Math.min(zoomLevels.length-1,Math.max(0,start+step))]);
  }
  function canDrop(event:DragEvent,index:number) {
    if(!editable||!event.dataTransfer.types.includes(inserted))return;
    event.preventDefault();
    event.stopPropagation();
    event.dataTransfer.dropEffect='copy';
    setDrop(index);
  }
  function commit(event:DragEvent,index:number){
    if(!editable||!event.dataTransfer.types.includes(inserted))return;
    event.preventDefault();
    event.stopPropagation();
    const insertId=event.dataTransfer.getData(inserted);
    setDrop(null);
    if(insertId)insert(insertId,index);
  }
  function slotIndex(event:DragEvent,index:number){
    const bounds=event.currentTarget.getBoundingClientRect();
    return event.clientY<bounds.top+bounds.height/2?index:index+1;
  }
  const marker=dropIndex??sortIndex;
  return <div className="website-artboard">
    <div className="website-artboard-toolbar" role="toolbar" aria-label="画布视图">
      <div className="row"><button type="button" aria-pressed={width==='desktop'} onClick={()=>{setWidth('desktop');setZoom(null);}}>桌面</button>
        <button type="button" aria-pressed={width==='mobile'} onClick={()=>{setWidth('mobile');setZoom(null);}}>移动</button></div>
      <div className="row"><button type="button" aria-label="缩小网站画布" onClick={()=>scale(-1)}>−</button>
        <button type="button" onClick={()=>setZoom(null)}>{zoom?Math.round(zoom*100)+'%':'适合窗口'}</button>
        <button type="button" aria-label="放大网站画布" onClick={()=>scale(1)}>＋</button></div>
    </div>
    <div className="website-artboard-viewport" ref={viewport} onDragLeave={event=>{if(!event.currentTarget.contains(event.relatedTarget as Node))setDrop(null);}}>
      <DndContext sensors={sensors} collisionDetection={closestCenter} modifiers={[vertical]}
        onDragOver={({active,over})=>{
          const from=sections.findIndex(row=>row.id===active.id);
          const index=sections.findIndex(row=>row.id===over?.id);
          setSortIndex(index<0||index===from?null:index+(index>from?1:0));
        }}
        onDragCancel={()=>setSortIndex(null)}
        onDragEnd={({active,over})=>{
          setSortIndex(null);
          const from=sections.findIndex(row=>row.id===active.id);
          const index=sections.findIndex(row=>row.id===over?.id);
          if(index>=0&&from>=0&&active.id!==over?.id)move(String(active.id),index>from?index+1:index);
        }}>
      <SortableContext items={sections.map(row=>row.id)} strategy={verticalListSortingStrategy}>
      <div className="website-artboard-sheet" style={{width:artboardWidth,zoom:scaleNow,...moduleProperties(style,mode==='structure')}}>
        {sections.length===0?children:<AnimatePresence initial={false}>{sections.map((section,index)=>{
          const module=getModule(section.kind);
          return <SortableSection key={section.id} id={section.id} enabled={editable} reduced={reduced} scale={scaleNow}>{item=>
          <div className="website-canvas-section" data-section={section.id} data-current={selected===section.id}
            data-before={marker===index} data-after={marker===sections.length&&index===sections.length-1}
            onDragOver={event=>canDrop(event,slotIndex(event,index))} onDrop={event=>commit(event,slotIndex(event,index))}>
            <button {...(editable?{...item.attributes,...item.listeners,ref:item.setActivatorNodeRef,'aria-roledescription':'可排序区块'}:{})}
              className="website-canvas-section-label" type="button" aria-label={`选择${section.title}`}
              aria-pressed={selected===section.id} onClick={()=>select(section.id)}>
              <span className="website-section-name">{editable&&<i aria-hidden="true" className="website-grip">⠿</i>}<strong>{section.title}</strong></span>
              <span>{module?variantLabels[chooseVariant(module,section.variant)]??chooseVariant(module,section.variant):''}</span>
            </button>
            <div className="website-canvas-module" inert={editable}
              onClick={event=>{if(event.target instanceof Element&&event.target.closest('a'))event.preventDefault();if(mode==='content')select(section.id);}}
              onSubmit={event=>event.preventDefault()}>
              <ModuleView section={section} mode={editable?'structure':'design'} resolveAsset={(key:string)=>assets[key]}/>
            </div>
          </div>}</SortableSection>;
        })}</AnimatePresence>}
        {editable&&<div className={`website-drop-target ${marker===sections.length?'is-over':''}`}
          onDragOver={event=>canDrop(event,sections.length)} onDrop={event=>commit(event,sections.length)}>
          将模块拖入画布
        </div>}
      </div>
      </SortableContext></DndContext>
    </div>
  </div>;
}

export function VariantPicker({module,variant,set}:{module:ModuleDefinition;variant:string;set:(variant:string)=>void}){
  return <label>模块变体<select aria-label="模块变体" value={variant} onChange={event=>set(event.currentTarget.value)}>
    {module.variants.map(name=><option key={name} value={name}>{variantLabels[name]??name}</option>)}
  </select></label>;
}

export function defaultSection(kind:string):ModuleSection {
  const module=getModule(kind);
  return {id:crypto.randomUUID(),kind,title:moduleNames[kind]??kind,body:'',...(module?{variant:chooseVariant(module)}:{})};
}
