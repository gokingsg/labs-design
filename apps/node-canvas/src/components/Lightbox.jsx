/* 大图灯箱:查看 KV 候选,← → 翻页,Esc 关闭 */
import { useEffect, useState } from 'react';
import { embedded, saveToAssets } from '../labs-bridge.js';
import { useLightbox, closeLightbox, stepLightbox } from '../flow/lightbox.js';
import { t, useLang } from '../i18n.js';

export default function Lightbox() {
  useLang(); /* 语言切换时重渲染 */
  const state = useLightbox();
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    if (!state) return;
    const onKey = ev => {
      if (ev.key === 'Escape') closeLightbox();
      if (ev.key === 'ArrowLeft') stepLightbox(-1);
      if (ev.key === 'ArrowRight') stepLightbox(1);
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [state]);

  if (!state) return null;
  const { images, index, plan, note } = state;
  const cur = images[index] || {};

  return (
    <div className="lightbox-backdrop" onClick={closeLightbox}>
      <div className="lightbox" onClick={ev => ev.stopPropagation()}>
        <div className="lightbox-head">
          <strong>{cur.title || 'Candidate ' + (index + 1)}</strong>
          <span className="lightbox-count">{index + 1} / {images.length}</span>
          <button className="lightbox-close" onClick={closeLightbox} title="Esc">×</button>
        </div>
        <div className="lightbox-body">
          {images.length > 1 && <button className="lightbox-nav prev" onClick={() => stepLightbox(-1)} title="←">‹</button>}
          <img src={cur.url} alt={cur.title || ''} />
          {images.length > 1 && <button className="lightbox-nav next" onClick={() => stepLightbox(1)} title="→">›</button>}
        </div>
        {plan && <p className="lightbox-plan">{plan}</p>}
        <div className="lightbox-foot">
          {note && <span className="muted small">{note}</span>}
          {embedded && <button type="button" className="btn primary" disabled={saving} onClick={async () => {
            setSaving(true);
            try { await saveToAssets(cur.url, cur.title || '画板结果'); } catch (error) { window.alert(error.message); } finally { setSaving(false); }
          }}>{saving ? '正在存入' : '存入项目素材'}</button>}
          <a className="btn" href={cur.url} target="_blank" rel="noreferrer">{t('lb.open')}</a>
        </div>
      </div>
    </div>
  );
}
