import { FINAL_POLISH_ID, FINAL_POLISH_PROMPT } from '../../shared/refinement.js';
/* M2 视觉精修 · 节点体(v0.6.1)
 * 让 M2 成为画布上的一等交互节点,而不是只靠顶栏按钮:
 * - 底图:实时显示从上游流入的图像(io.image 已上传图 / M1 或上游 M2 的选用结果)
 * - 指令:节点内直接输入;若 instruction 口连了文本节点则优先用连线值(在源头编辑)
 * - 执行:节点级「⚡ 精修」按钮,真实调用 alphamate workflow 27944
 * - 持续编辑:结果旁「➕ 继续精修」在下游插入接续本结果的 M2 并自动连线 */
import { useMemo } from 'react';
import { useReactFlow, useNodes, useEdges } from '@xyflow/react';
import { resolveUpstreamImage, resolveM2Instruction, runM2Live, continueRefine } from '../flow/realRun.js';
import { normalizeFileUrl, ALPHA_API } from '../flow/alphaClient.js';
import { openLightbox } from '../flow/lightbox.js';
import { t, useLang } from '../i18n.js';
import {styleSource,styleBrief} from '../flow/styles.js';
import { characterInputs } from '../flow/illustrations.js';

export default function M2Body({ id, data }) {
  const en=useLang()==='en';
  const rf = useReactFlow();
  const nodes = useNodes();
  const edges = useEdges();
  const params = data.params || {};
  const isFinal = data.defId === FINAL_POLISH_ID;
  const status = data.status || 'idle';
  const running = status === 'running';

  /* 上游底图:随画布状态实时解析(上游重跑/换选用,这里立即反映) */
  const base = useMemo(() => resolveUpstreamImage(nodes, edges, id), [nodes, edges, id]);
  const wired = useMemo(() => resolveM2Instruction(nodes, edges, id), [nodes, edges, id]);
  const instruction = isFinal ? FINAL_POLISH_PROMPT : wired ? '' : String(params.instruction || '');
  const characterSources=characterInputs(nodes,edges,id);
  const hasCharacters=characterSources.length>0&&!isFinal;
  const styleNode=styleSource(nodes,edges,id);
  const creative=!isFinal&&(hasCharacters||!!styleNode)&&params.referenceBehavior!=='refine';
  const inheritedBrief=[...characterSources.map(s=>s.brief),styleNode?styleBrief(nodes,edges,styleNode):''].filter(Boolean).join('\n\n');
  const characterAssets=characterSources.flatMap(s=>s.result?.assets||[]);

  const out = data.output;
  const result = out && out.ok && out.data && out.data.value && out.data.value.real ? out.data.value : null;

  async function run() {
    if (running) return;
    try {
      await runM2Live(rf, id); /* 结果/错误都直接体现在节点体与状态标签上 */
    } catch { /* 错误已写进节点 output(SeaNode ErrorLine 可见),不打断画布 */ }
  }

  function addNext() {
    continueRefine(rf, id); /* 下游插入接续本结果的 M2,自动连线 */
  }

  /* 前后对比灯箱:底图 + 精修结果 */
  function openCompare(index) {
    const images = []
      .concat(base ? [{ url: base.url, title: t('m2.base') }] : [])
      .concat((result?.candidates || []).map((c, i) => ({ url: normalizeFileUrl(c.url), title: c.title || (t('lab2.after') + ' ' + (i + 1)) })));
    if (!images.length) return;
    openLightbox({ images, index, plan: isFinal ? undefined : result?.prompt, note: t('lab.realNote') });
  }

  const canRun = (!!base||creative) && (!!wired || !!instruction.trim() || (creative&&!!inheritedBrief)) && !running;

  return (
    <div className="node-body nodrag nowheel m2-body">
      {!isFinal&&(hasCharacters||styleNode)&&<div className="character-context">
        <label>{en?'Reference purpose':'参考用途'}<select aria-label={en?'Reference behavior':'参考用途'} disabled={running} value={params.referenceBehavior||'create'} onChange={e=>rf.updateNodeData(id,{params:{...params,referenceBehavior:e.target.value}})}><option value="create">{en?'Create a new scene':'参考创作新画面'}</option><option value="refine">{en?'Edit the original image':'保留原图进行精修'}</option></select></label>
        {inheritedBrief&&<p><strong>{en?'Inherited brief':'已继承最初需求'}</strong><br/>{inheritedBrief}</p>}
        {creative&&<small>{en?'Preserves character identity and style; adapts pose, interaction and composition to the brief.':'保留人物形象和风格，根据需求重新设计姿态、互动、场景与构图。'}</small>}
      </div>}
      {styleNode&&<p className="character-hint">{isFinal?(en?'Enhance the original image using the connected style and element references.':'按连接的风格规范和元素参考强化原图细节，保留构图、人物与文字。'):(en?'Style: Sea Illustration · matching elements on run':'已连接 Sea 插画风格，运行时按风格节点设置准备元素。')}</p>}
      {/* 底图:从上一节点流入,实时可见 */}
      <div className="m2-base">
        <span className="m2-base-label">{creative?(en?'Creative references':'创作参考'):t('m2.base')}</span>
        {creative ? <div className="character-results">{characterAssets.length?characterAssets.map(a=><button type="button" key={a.id} title={a.name} onClick={()=>openLightbox({images:characterAssets.map(c=>({url:ALPHA_API+c.url,title:c.name})),index:characterAssets.indexOf(a)})}><img src={ALPHA_API+a.url} alt={a.name}/><span>{a.name}</span></button>):<span className="m2-base-hint">{en?'References will be prepared automatically when you run.':'运行时会自动准备所连接的参考素材。'}</span>}</div> : base ? (
          <button type="button" className="m2-base-thumb" title={base.title} onClick={() => openCompare(0)}>
            <img src={base.url} alt={base.title} />
          </button>
        ) : (
          <span className="m2-base-hint">{t('m2.noBase')}</span>
        )}
        {!creative&&base && <span className="m2-base-src" title={base.title}>{base.title}</span>}
      </div>

      {/* 指令:连线文本优先,否则节点内编辑 */}
      {isFinal ? null : wired ? (
        <div className="m2-wired" title={wired.text}>
          <span className="m2-wired-tag">{t('m2.useWired')}</span>
          <span className="m2-wired-text">{wired.text.slice(0, 80)}{(wired.text.length > 80 ? '…' : '')}</span>
        </div>
      ) : (
        <textarea
          className="lab-brief m2-instr"
          rows={2}
          placeholder={creative?(en?'Optional additions to the inherited brief':'可补充创作要求；留空时使用上方继承的需求'):t('lab2.instrPh')}
          value={instruction}
          onChange={ev => rf.updateNodeData(id, { params: { ...params, instruction: ev.target.value } })}
        />
      )}

      <div className="m2-actions">
        <button type="button" className="btn alpha m2-run" disabled={!canRun} onClick={run}>
          {running ? t('lab2.refining') : creative?(en?'Create with references':'根据参考创作'):t(isFinal ? 'final.run' : 'm2.run')}
        </button>
        {result && !running && !isFinal && (
          <button type="button" className="btn m2-continue" title={t('m2.continueTip')} onClick={addNext}>
            + {t('m2.continue')}
          </button>
        )}
      </div>

      {/* 结果:本节点的 before/after */}
      {result && (
        <div className="lab-result">
          <div className="lab-compare">
            {base && (
              <button type="button" className="lab-cand" title={t('m2.base')} onClick={() => openCompare(0)}>
                <img src={base.url} alt={t('m2.base')} />
                <span>{t('m2.base')}</span>
              </button>
            )}
            {(result.candidates || []).map((c, i) => (
              <button
                type="button" key={c.id || c.file || i} className="lab-cand"
                title={c.title || t('lab2.after')}
                onClick={() => openCompare(i + (base ? 1 : 0))}
              >
                <img src={normalizeFileUrl(c.url)} alt={c.title || t('lab2.after')} />
                <span>{c.title || t('lab2.after')}</span>
              </button>
            ))}
          </div>
          {!isFinal && result.prompt && <p className="lab-plan" title={t('lab2.prompt')}>{result.prompt}</p>}
        </div>
      )}
    </div>
  );
}
