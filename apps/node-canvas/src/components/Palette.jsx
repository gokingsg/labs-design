/* Labs Design（T38）：按 Figma 专业画布构型改为常驻节点库，分组与源项目注册表一致。
 * 原实现为图标轨 + 抽屉，见源项目 node-canvas/src/components/Palette.jsx。 */
import { useMemo, useState } from 'react';
import { palette, productTemplates, defTitle, defSummary, tplDesc } from '../flow/registry.js';
import { useLang } from '../i18n.js';

const GROUP_TITLES = { io: '输入与输出', m: '功能模块', lab: '真实执行' };

export default function Palette({ onAddNode, onAddTemplate, available }) {
  const lang = useLang();
  const [query, setQuery] = useState('');
  const groups = palette();
  const templates = productTemplates();
  const match = useMemo(() => {
    const q = query.trim().toLowerCase();
    return text => !q || String(text || '').toLowerCase().includes(q);
  }, [query]);

  return (
    <aside className="library" aria-label="节点库">
      <div className="library-head">
        <h2>节点库</h2>
        <input className="library-search" type="search" aria-label="搜索节点" placeholder="搜索节点…" value={query} onChange={ev => setQuery(ev.target.value)} />
      </div>
      <div className="library-body">
        {groups.map(group => {
          const items = group.items.filter(def => match(defTitle(def, lang)) || match(def.id));
          if (!items.length) return null;
          const ready = items.filter(def => available(def.id)), waiting = items.filter(def => !available(def.id));
          const item = def => (
            <button key={def.id} type="button" className="library-item" disabled={!available(def.id)}
              title={[defSummary(def, lang), !available(def.id) && '当前 Alpha 项目未接入该能力'].filter(Boolean).join('\n')}
              onClick={() => onAddNode(def.id)}>
              <span className="library-dot" style={{ background: def.color || '#9f9c95' }} />
              <span className="library-title">{defTitle(def, lang)}</span>
            </button>
          );
          return (
            <section className="library-group" key={group.id}>
              <h3>{GROUP_TITLES[group.id] || group.title}</h3>
              {ready.map(item)}
              {/* 未接入当前 Alpha 项目的能力收起，避免大段不可用条目。 */}
              {waiting.length > 0 && <details className="library-waiting" open={Boolean(query.trim())}>
                <summary>未接入 {waiting.length} 项</summary>{waiting.map(item)}</details>}
            </section>
          );
        })}
        {templates.some(tpl => match(defTitle(tpl, lang))) && (
          <section className="library-group">
            <h3>流程模板</h3>
            {templates.filter(tpl => match(defTitle(tpl, lang))).map(tpl => {
              const disabled = !tpl.modules.every(available);
              return (
                <button key={tpl.id} type="button" className="library-item" disabled={disabled}
                  title={[tplDesc(tpl, lang), disabled && '模板中的部分能力当前不可用'].filter(Boolean).join('\n')}
                  onClick={() => onAddTemplate(tpl.id)}>
                  <span className="library-dot template" />
                  <span className="library-title">{defTitle(tpl, lang)}</span>
                </button>
              );
            })}
          </section>
        )}
      </div>
    </aside>
  );
}
