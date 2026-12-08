import {useEffect,useState} from 'react';
import {api,message,openExternal} from './api';
import {Dialog,Empty,Header,humanDate} from './ui';
import type {Capture,Project,Section} from './types';
import {ChoiceGroup,StudioTag,StudioButton} from './Studio';
import {useWorkspace} from './workspace';
import './CaptureWorkspace.css';

type Size='pc'|'mobile';
type Stats=Record<'elements'|'texts'|'images'|'svgs'|'regions'|'skipped',number>;
type View={width:number;height:number;stats:Stats;assetCount:number;warnings:string[];fonts:string[]};
type RichCapture=Capture&{views?:Partial<Record<Size,View>>};
type Layers={layers:{name:string;depth:number;type:string;text?:string}[];fonts:string[];assets:{id:string;mime:string;bytes:number}[]};
const display:Record<Size,string>={pc:'桌面',mobile:'移动端'};
const labels:Record<string,string>={element:'容器',text:'文字',image:'图片',svg:'矢量',region:'截图区域'};

export function CaptureWorkspace(){
  const {state,project,refresh,go,notice}=useWorkspace();
  const records=(state.captures as RichCapture[]).filter(item=>item.projectId===project.id);
  const [id,setId]=useState('');
  const record=records.find(item=>item.id===id)??records[0];
  const [url,setUrl]=useState('');
  const [size,setSize]=useState<Size|'all'>('all');
  const [scripts,setScripts]=useState(true);
  const [active,setActive]=useState<Size>('pc');
  const [details,setDetails]=useState<Layers>();
  const [pane,setPane]=useState<'layers'|'assets'>('layers');
  const [busy,setBusy]=useState<'capture'|'export'|'structure'|'assets'|''>('');
  const [error,setError]=useState('');
  const [help,setHelp]=useState(false);
  const [exportId,setExportId]=useState('');
  const responsiveSize=record?.views?.[active]?active:record?.views?.pc?'pc':'mobile';
  const view=record?.views?.[responsiveSize];

  useEffect(()=>{
    if(!record?.id||!view)return;
    let active=true;
    setDetails(undefined);
    void api<Layers>(`/api/captures/${record.id}/layers?size=${responsiveSize}`).then(data=>{if(active)setDetails(data);})
      .catch(error=>{if(active)setError(message(error));});
    return ()=>{active=false;};
  },[record?.id,responsiveSize,Boolean(view)]);

  async function work(action:typeof busy,run:()=>Promise<void>){
    setBusy(action);setError('');
    try{await run();}catch(error){setError(message(error));}finally{setBusy('');}
  }
  function capture(){
    return work('capture',async()=>{
      const result=await api<RichCapture>('/api/captures','POST',{url:url.trim(),projectId:project.id,size,scripts});
      setId(result.id);
      setActive(result.views?.pc?'pc':'mobile');
      setExportId('');
      setPane('layers');
      await refresh();
    });
  }
  function exportLayers(){
    return work('export',async()=>{
      if(!record)return;
      const archive=await api<{id:string}>(`/api/captures/${record.id}/figma`,'POST');
      setExportId(archive.id);
      await refresh();
      setHelp(true);
    });
  }
  function importAssets(){
    return work('assets',async()=>{
      if(!record||!details)return;
      const keys=details.assets.filter(asset=>asset.mime==='image/png'||asset.mime==='image/jpeg').slice(0,64).map(asset=>asset.id);
      const result=await api<{imported:number;existing:number}>(`/api/captures/${record.id}/assets`,'POST',{keys});
      await refresh();
      notice(`已导入 ${result.imported} 项素材${result.existing?`，${result.existing} 项已存在`:''}。`);
    });
  }
  function appendStructure(){
    return work('structure',async()=>{
      if(!record)return;
      const source=record.headings.length?record.headings:[record.title];
      const seats=32-project.sections.length;
      if(seats<=0)throw new Error('当前页面已经有 32 个区块。');
      const sections:Section[]=source.slice(0,seats).map((title,i)=>({id:crypto.randomUUID(),kind:i===0?'hero':'introduction',title:title.slice(0,160),body:''}));
      await api<Project>('/api/projects/'+project.id,'PUT',{...project,sections:[...project.sections,...sections]});
      await refresh();go('website');
    });
  }
  return <main className="page capture-workspace">
    <Header title="网页捕获" summary="保存桌面和移动端的网页，检查图层与素材，再导出到 Figma 或将结构带入网站画布。"/>
    <form className="panel capture-entry" onSubmit={event=>{event.preventDefault();void capture();}}>
      <label>网页地址<input type="url" placeholder="https://example.com" autoComplete="url" required value={url} onChange={event=>setUrl(event.target.value)}/></label>
      <label>捕获尺寸<select value={size} onChange={event=>setSize(event.target.value as typeof size)}>
        <option value="all">桌面和移动端</option><option value="pc">仅桌面</option><option value="mobile">仅移动端</option>
      </select></label>
      <StudioButton type="submit" primary disabled={Boolean(busy)}>{busy==='capture'?'正在捕获':'开始捕获'}</StudioButton>
      <label className="capture-scripts"><input type="checkbox" checked={scripts} onChange={event=>setScripts(event.target.checked)}/>执行网页脚本，捕获动态内容</label>
    </form>
    {busy==='capture'&&<p role="status" className="capture-status">正在渲染网页、提取图层并保存素材。</p>}
    {error&&<p className="error-box" role="alert">{error}</p>}
    {!record?<Empty title="还没有捕获记录" text="输入公开网页地址开始捕获。"/>:<>
      <section className="capture-toolline row spread">
        <label>捕获记录<select value={record.id} onChange={event=>{setId(event.target.value);setExportId('');setError('');}}>
          {records.map(item=><option key={item.id} value={item.id}>{item.title} · {humanDate(item.at)}</option>)}
        </select></label>
        {view&&<ChoiceGroup label="预览尺寸" variant="segment" value={responsiveSize} onChange={setActive}
          options={(['pc','mobile'] as const).filter(key=>record.views?.[key]).map(key=>[key,display[key]] as const)}/>}
        <button onClick={()=>void openExternal(record.url).catch(error=>notice(message(error)))}>打开原稿 ↗</button>
      </section>
      <div className="capture-frame two-col">
        <section className="panel capture-image-panel"><h2>{view?`${display[responsiveSize]} · ${view.width} × ${view.height}`:'网页预览'}</h2>
          <div className="capture-image-scroll"><img className={view&&responsiveSize==='mobile'?'is-mobile':''} src={`/media/captures/${record.id}?size=${responsiveSize}`} alt={record.title}/></div>
        </section>
        <section className="panel capture-layers-panel">
          {view?<><div className="row spread"><h2>捕获内容</h2><StudioTag>{view.assetCount} 项素材</StudioTag></div>
            <div className="capture-tabs"><ChoiceGroup label="捕获内容" value={pane} onChange={setPane} options={[[ 'layers','可编辑图层' ],[ 'assets','归档素材' ]]}/></div>
            {pane==='layers'?<>
              <div className="capture-stats"><span>{view.stats.elements} 个容器</span><span>{view.stats.texts} 段文字</span><span>{view.stats.images} 张图片</span><span>{view.stats.svgs} 个矢量</span></div>
              <ul className="capture-layer-list">{details?.layers.map((layer,index)=><li key={index} title={layer.text??layer.name} style={{paddingInlineStart:8+layer.depth*9}}>
                <span>{layer.name}</span><small>{labels[layer.type]??layer.type}</small></li>)}</ul>
              {!!view.fonts.length&&<p className="muted small">字体 · {view.fonts.join('、')}</p>}
              {!!view.warnings.length&&<p className="muted small">{view.warnings.join(' ')}</p>}
            </>:<>
              <div className="capture-assets">{details?.assets.slice(0,36).map((asset,index)=><figure key={asset.id}>
                <img loading="lazy" alt={`网页素材 ${index+1}`} src={`/media/capture-assets/${record.id}/${asset.id}`}/><figcaption>{Math.max(1,Math.round(asset.bytes/1024))} KB</figcaption>
              </figure>)}</div>
              {!details?.assets.length&&<p className="muted">当前画板没有可归档的图片。</p>}
              {!!details?.assets.some(asset=>asset.mime==='image/png'||asset.mime==='image/jpeg')&&<button disabled={Boolean(busy)} onClick={()=>void importAssets()}>添加为项目素材</button>}
            </>}
          </>:<><h2>历史截图</h2><p className="muted">重新捕获即可保存可编辑图层与素材。</p></>}
          <p className="muted small">{record.notes}</p>
        </section>
      </div>
      <div className="actions">
        <button disabled={Boolean(busy)} onClick={()=>void appendStructure()}>把网页结构加入网站画布</button>
        <button disabled={Boolean(busy)||!view} className="primary" onClick={()=>void exportLayers()}>{busy==='export'?'正在打包':'导出可编辑 Figma 图层'}</button>
      </div>
    </>}
    {help&&exportId&&<Dialog title="Figma 图层包已生成" close={()=>setHelp(false)}>
      <ol className="capture-import-steps">
        <li>下载并解压图层包。</li>
        <li>在 Figma 桌面端选择「插件 → 开发 → 从 manifest 导入插件」，打开 <code>figma-importer/manifest.json</code>。</li>
        <li>在目标设计文件运行导入插件，选择包内的 <code>figma-import.json</code>。</li>
      </ol>
      <div className="actions"><button onClick={()=>setHelp(false)}>关闭</button><a className="button primary" href={'/download/'+exportId}>下载图层包 ZIP</a></div>
    </Dialog>}
  </main>;
}
