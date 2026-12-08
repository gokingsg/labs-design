/* 历史记录对话框:每次 M1 真实生成的落盘存档(候选图 + 方案 + Brief) */
import { useEffect, useState } from 'react';
import { listHistory } from '../flow/alphaClient.js';
import {assetUrl} from '../flow/serviceClient.js';
import { openLightbox } from '../flow/lightbox.js';
import {canRestoreHistory,historyKind} from '../flow/historyRestore.js';
import {IconImport} from './icons.jsx';
import { t, useLang } from '../i18n.js';

function fmtTime(iso, lang) {
  try { return new Date(iso).toLocaleString(lang === 'en' ? 'en-US' : 'zh-CN', { month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit' }); }
  catch { return iso; }
}

const KIND_LABELS={m1:'M1',m2:'M2',fusion:'Fusion',separation:'Split',vectorize:'SVG',slideStyle:'PPT Style'};
export default function HistoryDialog({ open, onClose, onRestore }) {
  const lang = useLang();
  const [items, setItems] = useState(null);
  const [restoring,setRestoring]=useState(null);
  const [restoreError,setRestoreError]=useState('');
  async function restore(item){
    if(restoring)return;
    setRestoring(item.id);setRestoreError('');
    try{await onRestore(item);}catch(error){setRestoreError(error.message);}
    finally{setRestoring(null);}
  }

  useEffect(() => {
    if (!open) return;
    setItems(null);setRestoreError('');
    let alive=true;
    listHistory().then(items=>{if(alive)setItems(items);});
    return ()=>{alive=false;};
  }, [open]);

  if (!open) return null;

  return (
    <div className="dialog-backdrop" onClick={onClose}>
      <div className="dialog hist-dialog" onClick={ev => ev.stopPropagation()}>
        <h2>{t('hist.title')}</h2>
        <p className="muted small">{t('hist.desc')}</p>
        {onRestore&&<p className="muted small">{t('hist.restoreHint')}</p>}
        {restoreError&&<p className="node-error" role="alert">{t('hist.restoreFailed')} {restoreError}</p>}
        {items === null && <p className="muted">{t('hist.loading')}</p>}
        {items && items.length === 0 && <p className="muted">{t('hist.empty')}</p>}
        <div className="hist-list">
          {(items || []).map(item => (
            <section key={item.id} className="hist-item">
              <header className="hist-head">
                <span className={'chip hist-kind ' + (item.kind === 'm2' ? 'm2' : 'm1')}>{KIND_LABELS[historyKind(item)]||item.kind}</span>
                <span className="hist-time">{fmtTime(item.at, lang)}</span>
                {item.elapsedMs != null && <span className="chip">{Math.round(item.elapsedMs / 1000)}s</span>}
                {item.usage && item.usage.output_tokens != null && (
                  <span className="chip" title="input/output tokens">{Math.round((item.usage.input_tokens || 0) / 1000)}k→{Math.round(item.usage.output_tokens / 1000)}k tok</span>
                )}
                {item.refs && item.refs.length > 0 && <span className="chip">{item.refs.length} {t('hist.refs')}</span>}
                {onRestore&&<button type="button" className="btn hist-restore" disabled={!!restoring||!canRestoreHistory(item)} title={t('hist.restoreHint')} onClick={()=>restore(item)}><IconImport size={13}/>{restoring===item.id?t('hist.restoring'):t('hist.restore')}</button>}
              </header>
              <p className="hist-brief" title={item.brief}>{item.brief}</p>
              <div className="hist-cands">
                {item.kind==='slideStyle'?item.candidates.filter(c=>c.ok).map(c=><a key={c.id} className="btn" href={assetUrl(c.pages[0])} target="_blank" rel="noreferrer">{c.spec.name}</a>):(item.candidates || []).map((c, i) => (
                  <button
                    type="button" key={c.file || i} className="lab-cand" title={c.title || ''}
                    onClick={() => openLightbox({
                      images: item.candidates.map(x => ({ url: x.url, title: x.title })),
                      index: i, plan: item.plan || item.prompt, note: fmtTime(item.at, lang) + ' · ' + t('hist.archiveNote')
                    })}
                  >
                    <img src={c.url} alt={c.title || ''} loading="lazy" />
                    <span>{c.title || 'Candidate ' + (i + 1)}</span>
                  </button>
                ))}
              </div>
              {item.candidates?.filter(c=>c.svgUrl).map(c=><a key={c.id} className="btn" href={assetUrl({url:c.svgUrl})+'?download=1'} download="vectorized.svg">{lang==='en'?'Download SVG':'下载 SVG'}</a>)}
              {item.plan && <p className="hist-plan">{item.plan}</p>}
              {!item.plan && item.prompt && <p className="hist-plan" title="edit prompt">{item.prompt}</p>}
            </section>
          ))}
        </div>
        <div className="dialog-actions">
          <button className="btn" onClick={onClose}>{t('btn.close')}</button>
        </div>
      </div>
    </div>
  );
}
