/* Labs Design（T38）：从当前 Labs 项目的素材里选一张图，作为节点输入。 */
import { useEffect, useState } from 'react';
import { projectAssets, assetDataURL, assetUrl, labsNavigate } from '../labs-bridge.js';

export default function AssetPicker({ onPick, onClose }) {
  const [assets, setAssets] = useState(null);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState('');
  useEffect(() => { projectAssets().then(setAssets).catch(e => setError(e.message)); }, []);
  useEffect(() => {
    const onKey = ev => { if (ev.key === 'Escape') onClose(); };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [onClose]);
  async function choose(asset) {
    setBusy(asset.id);
    try { onPick(await assetDataURL(asset.id), asset); }
    catch (e) { setError(e.message); setBusy(''); }
  }
  return (
    <div className="dialog-backdrop" onClick={onClose}>
      <div className="dialog asset-picker" role="dialog" aria-modal="true" aria-label="从项目素材选择" onClick={ev => ev.stopPropagation()}>
        <div className="dialog-head"><h2>从项目素材选择</h2><button type="button" className="dialog-close" aria-label="关闭" onClick={onClose}>×</button></div>
        {error && <p className="insp-error">{error}</p>}
        {assets === null ? <p className="muted">正在读取项目素材…</p> : assets.length === 0 ?
          <div className="picker-empty"><p className="muted">当前项目还没有素材。可以在「项目素材」导入图片，或在任务结果中采用输出。</p>
            <button type="button" className="btn" onClick={() => labsNavigate('assets')}>打开项目素材</button></div> :
          <div className="picker-grid">{assets.map(asset => (
            <button type="button" key={asset.id} disabled={Boolean(busy)} onClick={() => choose(asset)}>
              <img src={assetUrl(asset.id)} alt="" /><span>{busy === asset.id ? '正在载入…' : asset.name}</span>
            </button>))}</div>}
      </div>
    </div>
  );
}
