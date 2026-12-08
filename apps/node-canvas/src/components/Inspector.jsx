/* Labs Design（T38）：按 Figma 专业画布构型改写的节点属性栏。
 * 保留源项目的参数编辑与结果展示；去掉原子能力清单、原始 JSON 输出等调试信息；
 * 新增「当前项目绑定」「输入/输出端口」以及与 Labs 项目素材的联动。原实现见源项目 Inspector.jsx。 */
import { useState } from 'react';
import { uiMessage } from '../messages.js';
import BypassButton from './BypassButton.jsx';
import { FINAL_POLISH_ID } from '../../shared/refinement.js';
import { getDef, defTitle, defKindLabel, defSummary, defBoundary, defParamLabel, portNameLabel, portTypeLabel, nodeExecutor } from '../flow/registry.js';
import { fileToDataURL } from '../flow/alphaClient.js';
import { readOriginalPNG } from '../flow/vectorize.js';
import { t, useLang, statusLabel, statusTip } from '../i18n.js';
import { embedded, saveToAssets } from '../labs-bridge.js';
import AssetPicker from './AssetPicker.jsx';

function Line({ label, children }) {
  return <div className="insp-line"><span>{label}</span><strong>{children}</strong></div>;
}

export default function Inspector({ node, onParamChange, onParamsPatch, onDelete, alphaProject }) {
  const lang = useLang();
  const [picking, setPicking] = useState(false);
  const [saving, setSaving] = useState('');
  if (!node) {
    return (
      <aside className="inspector" aria-label="节点属性">
        <p className="insp-eyebrow">节点属性</p>
        <p className="muted">选中画布上的节点，查看输入、参数与运行结果。</p>
      </aside>
    );
  }
  const def = getDef(node.data.defId);
  if (!def) return <aside className="inspector" />;
  const out = node.data.output;
  const isFinal = node.data.defId === FINAL_POLISH_ID;
  const executor = nodeExecutor(def.id);
  const live = executor === 'alpha';
  const ports = list => list.length ? list.map(p => portNameLabel(p, lang) + (p.optional ? '（可选）' : '')).join('、') : '无';
  const candidates = out?.data?.value?.real && Array.isArray(out.data.value.candidates) ? out.data.value.candidates : [];
  const fileParam = def.param && def.param.kind === 'file';

  async function keep(c, i) {
    setSaving(c.url);
    try { await saveToAssets(c.url, (out.data.value.titles || [])[i] || defTitle(def, lang) + ' 候选 ' + (i + 1)); }
    catch (error) { window.alert(error.message); }
    finally { setSaving(''); }
  }
  function useAsset(dataUrl, asset) {
    if (def.param.multi) {
      const cur = Array.isArray(node.data.params.images) ? node.data.params.images : [];
      onParamsPatch?.(node.id, { images: cur.concat(dataUrl).slice(0, 6), value: null });
    } else onParamsPatch?.(node.id, { value: dataUrl, fileName: asset.name });
    setPicking(false);
  }

  return (
    <aside className="inspector" aria-label="节点属性">
      <p className="insp-eyebrow">节点属性</p>
      <h2 className="insp-title">{defTitle(def, lang)}</h2>
      <div className="insp-lines">
        <Line label="类型">{({ input: '输入', output: '输出' })[defKindLabel(def, lang)] || defKindLabel(def, lang)}</Line>
        <Line label="执行方">{live ? 'Alpha Intelligence' : executor === 'local' ? '本机' : '尚未接入'}</Line>
        {live && <Line label="当前项目绑定">{alphaProject ? alphaProject.name + ' · ' + alphaProject.id : '未选择 Alpha 项目'}</Line>}
        <Line label="输入端口">{ports(def.ports.in)}</Line>
        <Line label="输出端口">{def.ports.out.length ? def.ports.out.map(p => portNameLabel(p, lang) + ' · ' + portTypeLabel(p.type, lang)).join('、') : '无'}</Line>
      </div>
      {defSummary(def, lang) && <p className="muted insp-summary">{defSummary(def, lang)}</p>}
      {defBoundary(def, lang) && <p className="boundary">{defBoundary(def, lang)}</p>}
      {node.data.unavailable && <p className="muted">{t('availability.reason')}</p>}
      {node.data.bypass && <p className="muted">{t('bypass.hint')}</p>}

      <div inert={node.data.bypass || node.data.unavailable || undefined}>
        {def.param && def.param.kind === 'textarea' && (
          <>
            <label className="param-label" htmlFor={'param-' + node.id}>{defParamLabel(def, lang)}</label>
            <textarea id={'param-' + node.id} rows={5}
              placeholder={def.id === 'io.brief' ? t('brief.placeholder') : def.param.placeholder || ''}
              value={node.data.params.value || ''}
              onChange={ev => onParamChange(node.id, ev.target.value)} />
          </>
        )}
        {fileParam && (
          <>
            <span className="param-label">{defParamLabel(def, lang)}</span>
            <div className="insp-file-actions">
              <label className="btn">本机文件
                <input type="file" hidden accept={def.param.accept || '*/*'} multiple={!!def.param.multi} onChange={async ev => {
                  const files = Array.from(ev.target.files || []);
                  ev.target.value = '';
                  if (!files.length) return;
                  if (!def.param.multi) {
                    const reader = new FileReader();
                    reader.onload = () => onParamChange(node.id, reader.result);
                    reader.readAsDataURL(files[0]);
                    return;
                  }
                  const cur = Array.isArray(node.data.params.images) ? node.data.params.images : [];
                  const added = [];
                  for (const f of files.slice(0, Math.max(0, 6 - cur.length))) added.push(await (f.type === 'image/png' ? readOriginalPNG(f, Infinity) : fileToDataURL(f)));
                  if (added.length) onParamsPatch?.(node.id, { images: cur.concat(added), value: null });
                }} />
              </label>
              {embedded && def.param.accept === 'image/*' && <button type="button" className="btn" onClick={() => setPicking(true)}>从项目素材选择</button>}
            </div>
            {!def.param.multi && String(node.data.params.value || '').startsWith('data:image') && <img className="param-preview" src={node.data.params.value} alt={t('node.preview')} />}
            {def.param.multi && Array.isArray(node.data.params.images) && node.data.params.images.length > 0 && (
              <div className="param-thumbs">
                {node.data.params.images.map((src, i) => (
                  <span key={i} className="lab-thumb">
                    <img src={src} alt={t('node.refImage') + ' ' + (i + 1)} />
                    <button type="button" className="thumb-del" title={t('node.remove')}
                      onClick={() => onParamsPatch?.(node.id, { images: node.data.params.images.filter((_, j) => j !== i) })}>×</button>
                  </span>
                ))}
              </div>
            )}
          </>
        )}

        {out && (
          <section className="insp-output">
            <h3>最近输出 <span className={'chip s-' + out.status} title={statusTip(out.status)}>{statusLabel(out.status)}</span></h3>
            {candidates.length > 0 && (
              <>
                {!isFinal && out.data.value.plan && <p className="plan">{out.data.value.plan}</p>}
                <div className="cand-grid">
                  {candidates.map((c, i) => (
                    <figure key={c.id || c.file || i}>
                      <img src={c.url} alt={(out.data.value.titles || [])[i] || t('node.candidate') + ' ' + (i + 1)} />
                      <figcaption>
                        <span>{(out.data.value.titles || [])[i] || t('node.candidate') + ' ' + (i + 1)}</span>
                        {embedded && <button type="button" className="btn small" disabled={saving === c.url} onClick={() => keep(c, i)}>{saving === c.url ? '正在存入' : '存入项目素材'}</button>}
                      </figcaption>
                    </figure>
                  ))}
                </div>
              </>
            )}
            {(out.status === 'error' || ['io.character', 'io.style', 'prompt.creative'].includes(def.id)) && out.notes && <p className={out.status === 'error' ? 'insp-error' : 'plan'}>{uiMessage(out.notes)}</p>}
          </section>
        )}
      </div>

      <div className="insp-actions">
        {!node.data.unavailable && <BypassButton id={node.id} data={node.data} />}
        <button className="btn quiet danger" onClick={() => onDelete(node.id)}>{t('btn.deleteNode')}</button>
      </div>
      {picking && <AssetPicker onClose={() => setPicking(false)} onPick={useAsset} />}
    </aside>
  );
}
