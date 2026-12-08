import { uiError } from '../messages.js';
import BypassButton from './BypassButton.jsx';
import {useResultAutoSize} from '../flow/useResultAutoSize.js';
/* 测试 · 视觉精修节点(v0.6,M2 真实执行)
 * 免连线:节点内上传底图 + 修改指令(局部修改 / 添加文字 / 删除指定元素),
 * 调用 alphamate workflow 27944 输出精修图,前后对比预览。
 * 结果同时写入 params.value(JSON 字符串),供下游节点(如 M8)在本地试跑时消费。 */
import { useRef, useState } from 'react';
import { Handle, NodeResizer, Position, useReactFlow } from '@xyflow/react';
import { runM2, fileToDataURL } from '../flow/alphaClient.js';
import { openLightbox } from '../flow/lightbox.js';
import { tr, t, useLang, statusLabel, statusTip } from '../i18n.js';

export default function RefineNode({ id, data, selected }) {
  const autoSize=useResultAutoSize(id,data);
  useLang(); /* 语言切换时重渲染 */
  const { updateNodeData } = useReactFlow();
  const fileRef = useRef(null);
  const [dragOver, setDragOver] = useState(false);
  const params = data.params || {};
  const instruction = params.instruction || '';
  const source = typeof params.source === 'string' && params.source.startsWith('data:') ? params.source : null;
  const status = data.status || 'idle';
  const out = data.output;
  const result = out && out.data && out.data.value && out.data.value.real ? out.data.value : null;

  const patch = p => updateNodeData(id, { params: { ...params, ...p } });

  async function pickSource(fileList) {
    const f = Array.from(fileList || []).find(x => x.type.startsWith('image/'));
    if (!f) return;
    patch({ source: await fileToDataURL(f) });
  }

  /* 快捷操作片:把对应操作的文字模板追加到指令里(中英文案随语言切换) */
  function appendSnippet(key) {
    const snip = t(key);
    const next = instruction.trim() ? instruction.trim().replace(/[;。\s]+$/, '') + ';' + snip : snip;
    patch({ instruction: next });
  }

  async function refine() {
    if (data.unavailable || data.bypass || !source || !instruction.trim() || status === 'running') return;
    updateNodeData(id, { status: 'running', output: null });
    try {
      const r = await runM2({ instruction: instruction.trim(), image: source });
      const value = {
        real: true, module: 'M2', prompt: r.prompt, plan: r.prompt,
        titles: r.titles, candidates: r.candidates, usage: r.usage
      };
      const output = {
        ok: true, node: id, def: 'io.m2lab', status: 'review', at: new Date().toISOString(),
        durationMs: r.elapsedMs,
        data: { portType: 'image', value },
        notes: 'alphamate workflow ' + (r.workflowId || 'M1+M2') + ' · ' + Math.round((r.elapsedMs || 0) / 1000) + 's · ' + t('statusTip.review')
      };
      /* params.value 存一份可序列化结果,供本地试跑下游消费 */
      updateNodeData(id, { status: 'review', output, params: { ...params, value: JSON.stringify(value) } });
    } catch (err) {
      updateNodeData(id, {
        status: 'error',
        output: { ok: false, node: id, def: 'io.m2lab', status: 'error', at: new Date().toISOString(), data: null, notes: String(err && err.message || err) }
      });
    }
  }

  /* 前后对比灯箱:底图 + 各精修结果 */
  function openCompare(index) {
    const images = [{ url: source, title: t('lab2.before') }]
      .concat((result.candidates || []).map((c, i) => ({ url: c.url, title: c.title || (t('lab2.after') + ' ' + (i + 1)) })));
    openLightbox({ images, index, plan: result.prompt, note: t('lab.realNote') });
  }

  return (
    <div ref={autoSize.ref} aria-busy={status === 'running'} className={'sea-node lab-node refine-node' + (data.bypass ? ' is-bypassed' : '') + (data.unavailable ? ' is-unavailable' : '') + (selected ? ' selected' : '') + (status === 'running' ? ' is-running' : '')}>
      <NodeResizer onResizeStart={autoSize.onResizeStart} isVisible={!!selected} minWidth={320} minHeight={330} />
      <div className="node-head" style={{ borderTopColor: '#386a91' }}>
        <span className="node-title">{t('lab2.title')}</span>
        {!data.bypass && !data.unavailable && <span className={'node-status s-' + status} title={statusTip(status, true)}>{statusLabel(status, true)}</span>}
        {data.unavailable
          ? <span className="node-status unavailable" title={t('availability.reason')}>{t('availability.label')}</span>
          : <BypassButton id={id} data={data} />}
      </div>
      <div className="node-kind">M2 · {t('node.alphaLive')}</div>

      <div className="node-content" inert={data.bypass || data.unavailable || undefined}>
      <div className="node-body nodrag nowheel">
        <div
          className={'lab-drop' + (dragOver ? ' over' : '')}
          onDragOver={ev => { ev.preventDefault(); setDragOver(true); }}
          onDragLeave={() => setDragOver(false)}
          onDrop={ev => { ev.preventDefault(); setDragOver(false); pickSource(ev.dataTransfer.files); }}
        >
          <button type="button" className="lab-upload-btn" onClick={() => fileRef.current && fileRef.current.click()}>
            + {t('lab2.upload')}
          </button>
          {!source && <span className="lab-drop-hint">{t('lab2.dropHint')}</span>}
          <input
            ref={fileRef} type="file" accept="image/*" hidden
            onChange={ev => { pickSource(ev.target.files); ev.target.value = ''; }}
          />
          {source && (
            <div className="lab-thumbs single">
              <span className="lab-thumb">
                <img src={source} alt={t('lab2.before')} />
                <button type="button" className="thumb-del" title={t('node.remove')} onClick={() => patch({ source: null })}>×</button>
              </span>
            </div>
          )}
        </div>

        <textarea
          className="lab-brief"
          rows={3}
          placeholder={t('lab2.instrPh')}
          value={instruction}
          onChange={ev => patch({ instruction: ev.target.value })}
        />

        <div className="lab-chips">
          <button type="button" className="lab-chip" onClick={() => appendSnippet('lab2.snipEdit')}>{t('lab2.chipEdit')}</button>
          <button type="button" className="lab-chip" onClick={() => appendSnippet('lab2.snipText')}>{t('lab2.chipText')}</button>
          <button type="button" className="lab-chip" onClick={() => appendSnippet('lab2.snipRemove')}>{t('lab2.chipRemove')}</button>
        </div>

        <div className="lab-actions">
          <button
            type="button"
            className="btn alpha lab-run"
            disabled={!source || !instruction.trim() || status === 'running'}
            onClick={refine}
          >
            {status === 'running' ? t('lab2.refining') : t('lab2.refine')}
          </button>
        </div>

        {status === 'running' && <p className="lab-running-hint">{t('lab2.runningHint')}</p>}

        {result && (
          <div className="lab-result">
            <div className="lab-compare">
              <button type="button" className="lab-cand" title={t('lab2.before')} onClick={() => openCompare(0)}>
                <img src={source} alt={t('lab2.before')} />
                <span>{t('lab2.before')}</span>
              </button>
              {result.candidates.map((c, i) => (
                <button
                  type="button" key={c.id || c.file || i} className="lab-cand"
                  title={c.title || t('lab2.after')}
                  onClick={() => openCompare(i + 1)}
                >
                  <img src={c.url} alt={c.title || t('lab2.after')} />
                  <span>{c.title || t('lab2.after')}</span>
                </button>
              ))}
            </div>
            {result.prompt && <p className="lab-plan" title={t('lab2.prompt')}>{result.prompt}</p>}
          </div>
        )}
        {out && out.status === 'error' && <p className="lab-error" title={out.notes}>{uiError(out.notes)}</p>}
      </div>

      </div>
      <div className="node-ports">
        <div className="ports-in" />
        <div className="ports-out">
          <div className="port-row out">
            <Handle isConnectable={!data.unavailable} type="source" position={Position.Right} id="image" className="port-dot" style={{ background: '#a44c3b' }} title="image : image" />
            <span className="port-label">{tr('Image', '图像')}</span>
          </div>
        </div>
      </div>
    </div>
  );
}
