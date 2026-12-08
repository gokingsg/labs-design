import {executionEdges, assertNodeEnabled} from './bypass.js';
import {SEPARATION_ID, separationPortValue} from '../../shared/separation.js';
import {candidateSource} from './assetReferences.js';
export {candidateSource} from './assetReferences.js';
import { FINAL_POLISH_ID, FINAL_POLISH_PROMPT } from '../../shared/refinement.js';
/* 真实执行公共层(v0.6.1):画布节点级真实执行的共享逻辑
 * - 上游图像解析:候选「选用」优先,否则第一张;参考图节点直接取已上传图
 * - M2 单节点真实执行(runM2Live):节点内可发起,结果同步到下游输出节点
 * - continueRefine:在下游插入接续当前结果的 M2 并自动连线(持续编辑链)
 * 被三类调用方共用:App 顶栏按钮、M2 节点体(M2Body)、后续更多节点级真实执行 */
import { runM2, normalizeFileUrl } from './alphaClient.js';
import { ALPHA_API } from './alphaClient.js';
import { visibleCharacterAssets, characterInputs, prepareCharacterInputs } from './illustrations.js';
import { makeNode, nextId } from './nodeFactory.js';
import {styleSource,styleBrief,prepareStyleInput} from './styles.js';
import { t, getLang } from '../i18n.js';

/* 沿连线 BFS 找下游 io.output 节点 id(真实执行结果直达同步;中间模块未真实运行,诚实标注) */
export function collectOutputIds(edges, nodes, fromId) {
 edges = executionEdges(nodes, edges);
  const adj = {};
  edges.forEach(e => { (adj[e.source] = adj[e.source] || []).push(e.target); });
  const outIds = [];
  const queue = [fromId];
  const seen = new Set([fromId]);
  while (queue.length) {
    const cur = queue.shift();
    (adj[cur] || []).forEach(next => {
      if (seen.has(next)) return;
      seen.add(next);
      const nn = nodes.find(n => n.id === next);
      if (nn && nn.data.defId === 'io.output') outIds.push(next);
      queue.push(next);
    });
  }
  return outIds;
}

/* 从「产出了真实结果/已上传图」的节点取应流向下游的图像:
 * - io.image:已上传的第一张(dataURL)
 * - M1 / M2 / 测试节点的真实结果:按 params.selectedCand 选用的候选,否则第一张 */
export function resolveNodeOutputImage(node, sourceHandle) {
  if (!node || node.data.bypass || node.data.unavailable) return null;
  const p = node.data.params || {};
  if (node.data.defId === 'io.image') {
    if (Array.isArray(p.images) && p.images.length) return { url: p.images[0], kind: 'data', title: t('m2.srcImageNode') };
    if (typeof p.value === 'string' && p.value.startsWith('data:')) return { url: p.value, kind: 'data', title: t('m2.srcImageNode') };
    return null;
  }
  let v = node.data.output?.data?.value;
  if(!v&&p.value){try{v=JSON.parse(p.value);}catch{}}
  if (node.data.defId===SEPARATION_ID) {
    if (node.data.status==='running'||node.data.status==='error') return null;
    v=separationPortValue(v,sourceHandle||'foreground');
  }
  if (v && v.real && Array.isArray(v.candidates) && v.candidates.length) {
    let idx = Number.isInteger(p.selectedCand) ? p.selectedCand : 0;
    if (idx < 0 || idx >= v.candidates.length) idx = 0;
    const c = v.candidates[idx];
    if (c && c.url) {
      const label = (v.titles || [])[idx] || c.title;
      if(c.url.startsWith('data:image/'))return {url:c.url,kind:'data',title:label||node.data.defId};
      return { url: normalizeFileUrl(c.url), source: candidateSource(c), kind: 'asset', title: label ? node.data.defId + ' · ' + label : node.data.defId };
    }
  }
  return null;
}

/* Display URLs are previews only; execution inherits the platform asset reference. */

/* M2 的底图 = image 口上游节点当前可选用的图像(节点体显示与真实执行共用同一解析) */
export function resolveUpstreamImage(nodes, edges, targetId, handle = 'image') {
 edges = executionEdges(nodes, edges);
  const e = edges.find(x => x.target === targetId && x.targetHandle === handle);
  if (!e) return null;
  const src = nodes.find(n => n.id === e.source);
  const assets=visibleCharacterAssets(nodes,edges,e.source);
  if(assets.length===1)return {url:ALPHA_API+assets[0].url,source:{assetId:assets[0].id},kind:'asset',title:assets[0].name};
  if(assets.length>1)return null;
  return resolveNodeOutputImage(src,e.sourceHandle);
}

/* M2 指令:连线文本节点优先(io.brief / io.config 的 params.value),否则节点内嵌指令 */
export function resolveM2Instruction(nodes, edges, nodeId) {
 edges = executionEdges(nodes, edges);
  const e = edges.find(x => x.target === nodeId && x.targetHandle === 'instruction');
  if (e) {
    const src = nodes.find(n => n.id === e.source);
    const v = src && src.data.params && String(src.data.params.value || '').trim();
    if (v) return { text: v, wired: true, from: src };
  }
  return null;
}

/* M2 单节点真实执行:节点内(或顶栏)发起,读上游选用结果,写回本节点并同步下游输出节点 */
export async function runM2Live(rf, id) {
 assertNodeEnabled(rf, id);
  const nodes = rf.getNodes();
  const edges = executionEdges(rf.getNodes(), rf.getEdges());
  const node = nodes.find(n => n.id === id);
  if (!node) throw new Error('M2 节点不存在');

  try {
    const characterSources=characterInputs(nodes,edges,id);
    const styleNode=styleSource(nodes,edges,id);
    const creative=(characterSources.length>0||!!styleNode) && node.data.defId!==FINAL_POLISH_ID && node.data.params?.referenceBehavior!=='refine';
    const base = resolveUpstreamImage(nodes, edges, id);
    if (!base && !creative) {
      throw new Error(getLang() === 'en'
        ? 'No base image flowing in — connect an image node, or run M1 live and pick a candidate.'
        : '没有可用底图:连接参考图节点,或先真实试跑 M1 并在候选上点「选用」。');
    }
    const wired = resolveM2Instruction(nodes, edges, id);
    const instruction = node.data.defId === FINAL_POLISH_ID ? FINAL_POLISH_PROMPT : (wired && wired.text) || String((node.data.params || {}).instruction || '').trim();
    const inheritedBrief=[...characterSources.map(s=>s.brief),styleNode?styleBrief(nodes,edges,styleNode):''].filter(Boolean).join('\n\n');
    if (!instruction && !(creative&&inheritedBrief)) {
      throw new Error(getLang() === 'en'
        ? 'No instruction — type one on the node or connect a text node to the instruction port.'
        : '没有修改指令:请在节点上输入,或连一个文本节点到 instruction 口。');
    }

    rf.setNodes(ns => ns.map(n => n.id === id ? { ...n, data: { ...n.data, status: 'running', output: null } } : n));
    const input = creative ? { ...(await prepareCharacterInputs(rf,id)), referenceMode:'character_create' } : base.url.startsWith('data:') ? { image: base.url } : { source: base.source };
    if(styleNode){
      if(!creative)input.referenceMode='style_refine';
      if(!characterSources.length&&base){if(base.url.startsWith('data:'))input.image=base.url;else input.source=base.source;}
      input.style=await prepareStyleInput(rf,id,[inheritedBrief,instruction].filter(Boolean).join('\n\n'),6-(input.illustrationIds?.length||0)-(input.source||input.image?1:0));
      input.referenceContext={...input.referenceContext,brief:[...new Set([input.referenceContext?.brief,input.style.brief].filter(Boolean).flatMap(v=>v.split(/\n\s*\n/)))].join('\n\n')};
    }
    const r = await runM2({ instruction, ...input }).catch(err => {
      throw new Error(getLang() === 'en'
        ? 'Refine request failed: ' + (err && err.message || err)
        : '精修请求失败:' + (err && err.message || err));
    });
    const value = { real: true, module: node.data.defId, prompt: r.prompt, plan: r.prompt, titles: r.titles, candidates: r.candidates, usage: r.usage };
    const output = {
      ok: true, node: id, def: node.data.defId, status: 'review', at: new Date().toISOString(),
      durationMs: r.elapsedMs, data: { portType: 'image', value },
      notes: 'alphamate workflow ' + (r.workflowId || 'M1+M2') + ' · ' + Math.round((r.elapsedMs || 0) / 1000) + 's · ' + t('statusTip.review')
    };
    /* 本节点结果 + 存 params.value 供下游本地试跑消费 */
    const cur = rf.getNodes().find(n => n.id === id);
    rf.updateNodeData(id, {
      status: 'review', output,
      params: { ...((cur && cur.data.params) || {}), value: JSON.stringify(value) }
    });
    /* 下游 io.output 直达同步(中间模块未真实运行,诚实标注) */
    const outIds = collectOutputIds(rf.getEdges(), rf.getNodes(), id);
    const at = output.at, durationMs = output.durationMs;
    rf.setNodes(ns => ns.map(n => {
      if (!outIds.includes(n.id)) return n;
      return { ...n, data: { ...n.data, status: 'review', output: {
        ok: true, node: n.id, def: 'io.output', status: 'review', at,
        durationMs,
        data: { portType: 'any', value },
        notes: getLang() === 'en'
          ? 'Result from live M2 run (shown directly; intermediate modules did not run live this time).'
          : '结果来自 M2 真实执行(直达显示;链路上的中间模块本次未真实运行)。'
      } } };
    }));
    return r;
  } catch (err) {
    rf.updateNodeData(id, {
      status: 'error',
      output: { ok: false, node: id, def: node.data.defId, status: 'error', at: new Date().toISOString(), data: null, notes: String(err && err.message || err) }
    });
    throw err;
  }
}

/* 在 id 节点下游插入一个接续其结果的 M2 并自动连线(持续编辑链:M1 → M2 → M2 → …) */
export function continueRefine(rf, id) {
  const src = rf.getNodes().find(n => n.id === id);
  if (!src) return null;
  const node = makeNode('M2', { x: Math.round(src.position.x + 340), y: Math.round(src.position.y) });
  const edge = { id: nextId('e'), source: id, sourceHandle: 'image', target: node.id, targetHandle: 'image', type: 'default' };
  rf.setNodes(ns => ns.concat(node));
  rf.setEdges(es => es.concat(edge));
  return node.id;
}
