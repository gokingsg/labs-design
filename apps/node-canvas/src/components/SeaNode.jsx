import { uiError } from '../messages.js';
import BypassButton from './BypassButton.jsx';
import PaletteBody from './PaletteBody.jsx';
import PresentationBody from './PresentationBody.jsx';
import VectorizeBody from './VectorizeBody.jsx';
import SlideStyleBody from './SlideStyleBody.jsx';
import {SLIDE_STYLE_ID,SLIDE_STYLE_AUTO_ID} from '../../shared/slide-style.js';
import {VECTORIZE_ID} from '../../shared/vectorize.js';
import {readOriginalPNG} from '../flow/vectorize.js';
import SeparationBody from './SeparationBody.jsx';
import {SEPARATION_ID} from '../../shared/separation.js';
import RationaleBody from './RationaleBody.jsx';
import M1Body from './M1Body.jsx';
import FusionBody from './FusionBody.jsx';
import {FUSION_ID} from '../../shared/fusion.js';
import {useResultAutoSize} from '../flow/useResultAutoSize.js';
import { isRefinement, FINAL_POLISH_ID } from '../../shared/refinement.js';
import { useRef, useState } from 'react';
import { Handle, NodeResizer, Position, useReactFlow, useStore } from '@xyflow/react';
import { getDef, defTitle, defKindLabel, defSummary, defBoundary, portTypeLabel, portNameLabel, PORT_TYPES } from '../flow/registry.js';
import { fileToDataURL, normalizeFileUrl, ALPHA_API } from '../flow/alphaClient.js';
import { visibleCharacterAssets } from '../flow/illustrations.js';
import CreativeBody from './CreativeBody.jsx';
import StyleBody from './StyleBody.jsx';
import CharacterBody from './CharacterBody.jsx';
import { openLightbox } from '../flow/lightbox.js';
import { t, useLang, statusLabel, statusTip } from '../i18n.js';
import M2Body from './M2Body.jsx';
import AssetPicker from './AssetPicker.jsx';
import { embedded } from '../labs-bridge.js';

function Port({ port, dir, connectable }) {
  const lang = useLang();
  const label = portTypeLabel(port.type, lang);
  const name = portNameLabel(port, lang);
  const tips = [name + ' · ' + label];
  if (lang === 'zh') tips.push(port.name);
  if (port.optional) tips.push(t('node.optional'));
  if (port.multi) tips.push(t('node.multiTip'));
  return (
    <div className={'port-row ' + dir}>
      <Handle
        type={dir === 'in' ? 'target' : 'source'}
        position={dir === 'in' ? Position.Left : Position.Right}
        id={port.name}
        isConnectable={connectable}
        className="port-dot"
        style={{ background: (PORT_TYPES[port.type] || PORT_TYPES.any).color }}
        title={tips.join(' · ')}
      />
      <span className="port-label">{name}{port.optional ? ' ?' : ''}</span>
    </div>
  );
}

/* 输入类节点的内嵌文本编辑(io.brief / io.config):不用打开侧边栏 */
function TextBody({ id, def, data }) {
  const { updateNodeData } = useReactFlow();
  const value = (data.params && data.params.value) || '';
  return (
    <div className="node-body nodrag nowheel">
      <textarea
        className="node-textarea"
        rows={def.param.kind === 'textarea' && def.param.key === 'config' ? 4 : 3}
        placeholder={def.id === 'io.brief' ? t('brief.placeholder') : def.param.placeholder || ''}
        value={value}
        onChange={ev => updateNodeData(id, { params: { ...(data.params || {}), value: ev.target.value } })}
      />
    </div>
  );
}

/* 输入类节点的内嵌上传区(io.image 多图 / io.file 单文件):点击或拖拽上传,图片显示缩略图 */
const MAX_NODE_IMAGES = 6;
function UploadBody({ id, def, data }) {
  const { updateNodeData } = useReactFlow();
  const nodes=useStore(s=>s.nodes),edges=useStore(s=>s.edges);
  const inherited=visibleCharacterAssets(nodes,edges,id);
  const fileRef = useRef(null);
  const [over, setOver] = useState(false);
  const [picking, setPicking] = useState(false);
  const params = data.params || {};
  const isImage = def.param.accept === 'image/*';
  const multi = !!def.param.multi;
  /* 兼容旧存档:单图存在 params.value;多图存在 params.images */
  const legacy = typeof params.value === 'string' && params.value.startsWith('data:') ? [params.value] : [];
  const images = Array.isArray(params.images) ? params.images : legacy;
  const fileName = params.fileName;
  const hasValue = multi ? images.length > 0 : !!params.value;
  const hasImage = !multi && isImage && typeof params.value === 'string' && params.value.startsWith('data:image');

  async function pick(fileList) {
    const files = Array.from(fileList || []);
    if (!files.length) return;
    if (!multi) {
      const dataUrl = await fileToDataURL(files[0]);
      updateNodeData(id, { params: { ...params, value: dataUrl, fileName: files[0].name } });
      return;
    }
    const room = MAX_NODE_IMAGES - images.length;
    const added = [];
    for (const f of files.slice(0, Math.max(0, room))) {
      if (isImage && !f.type.startsWith('image/')) continue;
      added.push(await (f.type==='image/png'?readOriginalPNG(f,Infinity):fileToDataURL(f)));
    }
    if (added.length) {
      updateNodeData(id, { params: { ...params, images: images.concat(added), value: null } });
    }
  }

  return (
    <div className="node-body nodrag nowheel">
      {inherited.length>0&&<div className="character-inherited"><span>人物参考 · {inherited.length}</span><div>{inherited.map(a=><img key={a.id} src={ALPHA_API+a.url} alt={a.name} title={a.name+' · '+a.action+' · '+a.view}/>)}</div></div>}
      <div
        className={'node-drop' + (over ? ' over' : '') + (hasImage ? ' has-image' : '')}
        onDragOver={ev => { ev.preventDefault(); setOver(true); }}
        onDragLeave={() => setOver(false)}
        onDrop={ev => { ev.preventDefault(); setOver(false); pick(ev.dataTransfer.files); }}
        onClick={() => fileRef.current && fileRef.current.click()}
        title={t('node.dropOrClick')}
      >
        {hasImage
          ? <img className="node-thumb" src={params.value} alt={fileName || t('node.refImage')} />
          : <span className="node-drop-hint">
              {multi
                ? (images.length
                    ? '+ ' + t('node.addMore') + ' (' + images.length + '/' + MAX_NODE_IMAGES + ')'
                    : t('node.uploadImageMulti'))
                : (hasValue ? (fileName || t('node.fileChosen')) : (isImage ? t('node.uploadImage') : t('node.uploadFile')))}
            </span>}
        <input
          ref={fileRef} type="file" accept={def.param.accept || '*/*'} multiple={multi} hidden
          onChange={ev => { pick(ev.target.files); ev.target.value = ''; }}
        />
      </div>
      {embedded && isImage && <button type="button" className="node-pick" onClick={ev => { ev.stopPropagation(); setPicking(true); }}>从项目素材选择</button>}
      {picking && <AssetPicker onClose={() => setPicking(false)} onPick={(dataUrl, asset) => {
        setPicking(false);
        if (multi) updateNodeData(id, { params: { ...params, images: images.concat(dataUrl).slice(0, MAX_NODE_IMAGES), value: null } });
        else updateNodeData(id, { params: { ...params, value: dataUrl, fileName: asset.name } });
      }} />}
      {multi && images.length > 0 && (
        <div className="node-thumbs">
          {images.map((src, i) => (
            <span key={i} className="node-thumb-item">
              <img src={src} alt={t('node.refImage') + ' ' + (i + 1)} />
              <button
                type="button" className="thumb-del" title={t('node.remove')}
                onClick={ev => { ev.stopPropagation(); updateNodeData(id, { params: { ...params, images: images.filter((_, j) => j !== i) } }); }}
              >×</button>
            </span>
          ))}
        </div>
      )}
      {hasImage && <div className="node-file-name" title={fileName || ''}>{fileName || t('node.refImage')}</div>}
    </div>
  );
}

/* 真实执行结果预览条(M1 等模块节点):缩略图直接显示在节点上,点击开灯箱。
 * 多候选时支持「选用」:选中的候选才是流向下游(M2 底图等)的数据。 */
function ResultStrip({ id, data, output }) {
  const { updateNodeData } = useReactFlow();
  const value = output && output.data && output.data.value;
  const params = data.params || {};
  if (!value || !value.real || !Array.isArray(value.candidates) || !value.candidates.length) return null;
  const images = value.candidates.map((c, i) => ({ url: normalizeFileUrl(c.url), title: (value.titles || [])[i] || (t('node.candidate') + ' ' + (i + 1)) }));
  const multi = images.length > 1;
  const selected = Number.isInteger(params.selectedCand) ? params.selectedCand : null;
  return (
    <div className="node-body nodrag nowheel">
      <div className="node-cands">
        {images.map((img, i) => {
          const isSel = selected === i;
          return (
            <div key={i} className={'node-cand-wrap' + (isSel ? ' sel' : '') + (multi ? ' multi' : '')}>
              {multi && (
                <button
                  type="button"
                  className={'cand-select' + (isSel ? ' on' : '')}
                  title={isSel ? t('node.selectedBase') : t('node.useAsBase')}
                  onClick={ev => {
                    ev.stopPropagation();
                    updateNodeData(id, { params: { ...params, selectedCand: isSel ? undefined : i } });
                  }}
                >{isSel ? '✓' : t('node.useAsBaseShort')}</button>
              )}
              <button
                type="button" className="node-cand"
                title={img.title}
                onClick={() => openLightbox({ images, index: i, plan: value.plan, note: t('lab.realNote') })}
              >
                <img src={img.url} alt={img.title} />
                <span>{img.title}</span>
              </button>
            </div>
          );
        })}
      </div>
      <div className="node-cands-note">
        {selected != null
          ? '✓ ' + t('node.selectedBase') + ' · ' + (selected + 1)
          : images.length + ' · ' + t('node.liveCands')}
      </div>
    </div>
  );
}

/* 节点级错误提示(真实执行失败时直接可见) */
function ErrorLine({ output }) {
  if (!output || output.status !== 'error' || !output.notes) return null;
  return <div className="node-error nodrag" title={output.notes}>{uiError(output.notes)}</div>;
}

export default function SeaNode({ id, data, selected }) {
  const autoSize=useResultAutoSize(id,data);
  const lang = useLang();
  const def = getDef(data.defId);
  if (!def) return <div className="sea-node is-unavailable">{t('node.unknown')} {data.defId}</div>;
  const status = data.status || 'idle';
  const hasUpload = def.param && def.param.kind === 'file';
  const hasText = def.param && def.param.kind === 'textarea';
  const isM2 = isRefinement(def.id); /* M2 是带节点体的交互模块(底图/指令/单节点真实执行/继续精修) */
  const minW = ['design.palette','design.presentation',SLIDE_STYLE_ID,SLIDE_STYLE_AUTO_ID,'io.character','io.style','prompt.creative',FUSION_ID,SEPARATION_ID,VECTORIZE_ID,'design.rationale'].includes(def.id) ? 360 : isM2 ? 300 : hasText ? 248 : (def.param && def.param.multi) ? 248 : 208;
  const minH = def.id === FUSION_ID ? 720 : ['design.palette','design.presentation',SLIDE_STYLE_ID,SLIDE_STYLE_AUTO_ID,'io.character','io.style','prompt.creative',FUSION_ID,SEPARATION_ID,VECTORIZE_ID,'design.rationale'].includes(def.id) ? 320 : isM2 ? 300 : hasText ? 160 : hasUpload ? 150 : 84;
  return (
    <div ref={autoSize.ref} aria-busy={status === 'running'} className={'sea-node group-' + def.group + (data.bypass ? ' is-bypassed' : '') + (data.unavailable ? ' is-unavailable' : '') + (selected ? ' selected' : '') + (status === 'running' ? ' is-running' : '') + (hasText ? ' has-text' : '') + (['design.palette','design.presentation',SLIDE_STYLE_ID,SLIDE_STYLE_AUTO_ID,'io.character','io.style','prompt.creative',FUSION_ID,SEPARATION_ID,VECTORIZE_ID,'design.rationale'].includes(def.id) ? ' reference-module' : '') + (isM2 ? ' m2-module' : '') + (def.id === FINAL_POLISH_ID ? ' final-polish-module' : '') + (def.id === FUSION_ID ? ' fusion-module' : '')}>
      <NodeResizer onResizeStart={autoSize.onResizeStart} isVisible={!!selected} minWidth={minW} minHeight={minH} />
      <div className="node-head" style={{ borderTopColor: def.color || '#888' }}>
        <span className="node-title">{defTitle(def, lang)}</span>
        {!data.bypass && !data.unavailable && <span className={'node-status s-' + status} title={statusTip(status)}>{statusLabel(status)}</span>}
        {data.unavailable
          ? <span className="node-status unavailable" title={t('availability.reason')}>{t('availability.label')}</span>
          : <BypassButton id={id} data={data} />}
      </div>
      <div className="node-kind">{defKindLabel(def, lang)}</div>
      <div className="node-content" inert={data.bypass || data.unavailable || undefined}>
      {data.params?.restoredFrom&&<details className="history-restore-note nodrag nowheel"><summary>{lang==='en'?'Restored from history':'从历史恢复'} · {data.params.restoredFrom.id}</summary><p>{lang==='en'?'Saved result; no new generation. New runs use the currently selected project.':'已有历史结果，未重新生成；再次运行使用当前所选项目。'}</p>{data.params.restoreWarnings?.length>0&&<p>{lang==='en'?'Some original upstream settings were not archived. The saved result is intact; review the restored inputs before running again.':'部分原始上游设置未存档，已有结果完整保留；再次运行前请复核恢复的输入。'}</p>}</details>}
      {def.id==='M1'&&<M1Body id={id} data={data}/>}
      {def.id==='design.palette'&&<PaletteBody id={id} data={data}/>}
      {def.id==='design.presentation'&&<PresentationBody id={id} data={data}/>}
      {(def.id===SLIDE_STYLE_ID||def.id===SLIDE_STYLE_AUTO_ID)&&<SlideStyleBody id={id} data={data}/>}
      {def.id==='design.rationale'&&<RationaleBody id={id} data={data}/>}
      {def.id===VECTORIZE_ID&&<VectorizeBody id={id} data={data}/>}
      {def.id===SEPARATION_ID&&<SeparationBody id={id} data={data}/>}
      {def.id===FUSION_ID&&<FusionBody id={id} data={data}/>}
      {def.id==='prompt.creative'&&<CreativeBody id={id} data={data}/>}
      {def.id==='io.style'&&<StyleBody id={id} data={data}/>}
      {def.id==='io.character'&&<CharacterBody id={id} data={data}/>}
      {hasText && <TextBody id={id} def={def} data={data} />}
      {hasUpload && <UploadBody id={id} def={def} data={data} />}
      {isM2
        ? <M2Body id={id} data={data} />
        : def.id!=='design.rationale'&&def.id!==SEPARATION_ID&&def.id!==VECTORIZE_ID&&def.id!==SLIDE_STYLE_ID&&def.id!==SLIDE_STYLE_AUTO_ID&&<ResultStrip id={id} data={data} output={data.output} />}
      {def.id!=='prompt.creative'&&<ErrorLine output={data.output} />}
      </div>
      <div className="node-ports">
        <div className="ports-in">
          {def.ports.in.map(p => <Port key={p.name} port={p} dir="in" connectable={!data.unavailable} />)}
        </div>
        <div className="ports-out">
          {def.ports.out.map(p => <Port key={p.name} port={p} dir="out" connectable={!data.unavailable} />)}
        </div>
      </div>
    </div>
  );
}
