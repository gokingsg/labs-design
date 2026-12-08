import { SUBMIT_STEPS, SUBMIT_STEPS_EN } from '../flow/alphamate.js';
import { t, useLang } from '../i18n.js';

export default function ExportDialog({ result, onClose }) {
  const lang = useLang();
  if (!result) return null;
  const json = JSON.stringify(result.schema, null, 2);
  const steps = lang === 'en' && SUBMIT_STEPS_EN ? SUBMIT_STEPS_EN : SUBMIT_STEPS;
  const download = () => {
    const a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([json], { type: 'application/json' }));
    a.download = 'schema_draft.json';
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  };
  return (
    <div className="dialog-backdrop" onClick={onClose}>
      <div className="dialog" onClick={ev => ev.stopPropagation()}>
        <h2>{t('export.title')}</h2>
        <p className="muted">{t('export.desc')}</p>
        {result.warnings.length > 0 && (
          <div className="dialog-warnings">
            <strong>{t('export.warning')}</strong>
            <ul>{result.warnings.map((w, i) => <li key={i}>{w}</li>)}</ul>
          </div>
        )}
        <pre className="dialog-json">{json}</pre>
        <h3>{t('export.steps')}</h3>
        <ol>{steps.map((s, i) => <li key={i}>{s}</li>)}</ol>
        <div className="dialog-actions">
          <button className="btn" onClick={onClose}>{t('btn.close')}</button>
          <button className="btn primary" onClick={download}>{t('export.download')}</button>
        </div>
      </div>
    </div>
  );
}
