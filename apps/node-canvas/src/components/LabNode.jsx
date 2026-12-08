import { uiError } from '../messages.js';
import BypassButton from './BypassButton.jsx';
import {useResultAutoSize} from '../flow/useResultAutoSize.js';
/* 测试 · KV 预览生成节点(v0.4)
 * 免连线的 M1 真实执行入口:Brief + 多图上传 + 生成预览,全部在节点内完成。
 * 结果同时写入 params.value(JSON 字符串),供下游节点(如 M8)在本地试跑时消费。 */
import { useRef, useState } from 'react';
import { Handle, NodeResizer, Position, useReactFlow } from '@xyflow/react';
import { runM1, fileToDataURL } from '../flow/alphaClient.js';
import { openLightbox } from '../flow/lightbox.js';
import { tr, t, useLang, statusLabel, statusTip } from '../i18n.js';

const MAX_IMAGES = 6;

export default function LabNode({ id, data, selected }) {
  const autoSize=useResultAutoSize(id,data);
  useLang(); /* 语言切换时重渲染 */
  const { updateNodeData } = useReactFlow();
  const fileRef = useRef(null);
  const [dragOver, setDragOver] = useState(false);
  const params = data.params || {};
  const brief = params.brief || '';
  const count = params.count || 3;
  const images = Array.isArray(params.images) ? params.images : [];
  const status = data.status || 'idle';
  const out = data.output;
  const result = out && out.data && out.data.value && out.data.value.real ? out.data.value : null;

  const patch = p => updateNodeData(id, { params: { ...params, ...p } });

  async function addImages(fileList) {
    const files = Array.from(fileList || []).filter(f => f.type.startsWith('image/'));
    if (!files.length) return;
    const room = MAX_IMAGES - images.length;
    const picked = files.slice(0, room);
    const added = [];
    for (const f of picked) added.push(await fileToDataURL(f));
    patch({ images: images.concat(added) });
  }

  async function generate() {
    if (data.unavailable || data.bypass || !brief.trim() || status === 'running') return;
    updateNodeData(id, { status: 'running', output: null });
    try {
      const r = await runM1({ brief: brief.trim(), images, count });
      const value = { real: true, module: 'M1', plan: r.plan, titles: r.titles, candidates: r.candidates, usage: r.usage };
      const output = {
        ok: true, node: id, def: 'io.m1lab', status: 'review', at: new Date().toISOString(),
        durationMs: r.elapsedMs,
        data: { portType: 'image', value },
        notes: 'alphamate · ' + Math.round((r.elapsedMs || 0) / 1000) + 's · ' + t('statusTip.review')
      };
      /* params.value 存一份可序列化结果,供本地试跑下游消费 */
      updateNodeData(id, { status: 'review', output, params: { ...params, value: JSON.stringify(value) } });
    } catch (err) {
      updateNodeData(id, {
        status: 'error',
        output: { ok: false, node: id, def: 'io.m1lab', status: 'error', at: new Date().toISOString(), data: null, notes: String(err && err.message || err) }
      });
    }
  }

  return (
    <div ref={autoSize.ref} aria-busy={status === 'running'} className={'sea-node lab-node' + (data.bypass ? ' is-bypassed' : '') + (data.unavailable ? ' is-unavailable' : '') + (selected ? ' selected' : '') + (status === 'running' ? ' is-running' : '')}>
      <NodeResizer onResizeStart={autoSize.onResizeStart} isVisible={!!selected} minWidth={320} minHeight={330} />
      <div className="node-head" style={{ borderTopColor: '#386a91' }}>
        <span className="node-title">{t('lab.title')}</span>
        {!data.bypass && !data.unavailable && <span className={'node-status s-' + status} title={statusTip(status, true)}>{statusLabel(status, true)}</span>}
        {data.unavailable
          ? <span className="node-status unavailable" title={t('availability.reason')}>{t('availability.label')}</span>
          : <BypassButton id={id} data={data} />}
      </div>
      <div className="node-kind">M1 · {t('node.alphaLive')}</div>

      <div className="node-content" inert={data.bypass || data.unavailable || undefined}>
      <div className="node-body nodrag nowheel">
        <textarea
          className="lab-brief"
          rows={3}
          placeholder={t('lab.briefPh')}
          value={brief}
          onChange={ev => patch({ brief: ev.target.value })}
        />

        <div
          className={'lab-drop' + (dragOver ? ' over' : '')}
          onDragOver={ev => { ev.preventDefault(); setDragOver(true); }}
          onDragLeave={() => setDragOver(false)}
          onDrop={ev => { ev.preventDefault(); setDragOver(false); addImages(ev.dataTransfer.files); }}
        >
          <button type="button" className="lab-upload-btn" onClick={() => fileRef.current && fileRef.current.click()}>
            + {t('lab.addRefs')} ({images.length}/{MAX_IMAGES})
          </button>
          {images.length === 0 && <span className="lab-drop-hint">{t('lab.dropHint')}</span>}
          <input
            ref={fileRef} type="file" accept="image/*" multiple hidden
            onChange={ev => { addImages(ev.target.files); ev.target.value = ''; }}
          />
          {images.length > 0 && (
            <div className="lab-thumbs">
              {images.map((src, i) => (
                <span key={i} className="lab-thumb">
                  <img src={src} alt={t('node.refImage') + ' ' + (i + 1)} />
                  <button
                    type="button" className="thumb-del" title={t('node.remove')}
                    onClick={() => patch({ images: images.filter((_, j) => j !== i) })}
                  >×</button>
                </span>
              ))}
            </div>
          )}
        </div>

        <div className="lab-actions">
          <select
            className="lab-count" value={count}
            onChange={ev => patch({ count: Number(ev.target.value) })}
          >
            {[1, 2, 3].map(n => <option key={n} value={n}>{n} {t('lab.directions')}</option>)}
          </select>
          <button
            type="button"
            className="btn alpha lab-run"
            disabled={!brief.trim() || status === 'running'}
            onClick={generate}
          >
            {status === 'running' ? t('lab.generating') : t('lab.generate')}
          </button>
        </div>

        {status === 'running' && <p className="lab-running-hint">{t('lab.runningHint')}</p>}

        {result && (
          <div className="lab-result">
            <div className="lab-cands">
              {result.candidates.map((c, i) => {
                const title = (result.titles || [])[i] || ('Candidate ' + (i + 1));
                return (
                  <button
                    type="button" key={c.id || c.file || i} className="lab-cand" title={title}
                    onClick={() => openLightbox({
                      images: result.candidates.map((x, j) => ({ url: x.url, title: (result.titles || [])[j] || ('Candidate ' + (j + 1)) })),
                      index: i, plan: result.plan, note: t('lab.realNote')
                    })}
                  >
                    <img src={c.url} alt={title} />
                    <span>{title}</span>
                  </button>
                );
              })}
            </div>
            {result.plan && <p className="lab-plan">{result.plan}</p>}
          </div>
        )}
        {out && out.status === 'error' && <p className="lab-error" title={out.notes}>{uiError(out.notes)}</p>}
      </div>

      </div>
      <div className="node-ports">
        <div className="ports-in" />
        <div className="ports-out">
          <div className="port-row out">
            <Handle isConnectable={!data.unavailable} type="source" position={Position.Right} id="candidates" className="port-dot" style={{ background: '#a44c3b' }} title="candidates : image" />
            <span className="port-label">{tr('Candidates', '候选图')}</span>
          </div>
        </div>
      </div>
    </div>
  );
}
