import {getDef, compatible} from './registry.js';
import {t} from '../i18n.js';

// Keep the saved graph intact. Only data consumers use these virtual connections.
export function executionEdges(nodes, edges, defs = getDef) {
  if (!nodes.some(n => n.data?.bypass || n.data?.unavailable)) return edges;
  const byId = new Map(nodes.map(n => [n.id, n]));
  function sources(id, handle, seen = new Set()) {
    const node = byId.get(id);
    if (node?.data?.unavailable) return [];
    if (!node?.data?.bypass) return [{source:id, sourceHandle:handle}];
    if (seen.has(id)) return [];
    const next = new Set(seen); next.add(id);
    const def = defs(node.data.defId);
    const out = def?.ports?.out.find(p => p.name === handle);
    if (!out) return [];
    const incoming = edges.filter(e => e.target === id);
    const candidates = (def.ports.in || []).filter(p => compatible(p.type, out.type) && incoming.some(e => e.targetHandle === p.name));
    // Prefer an identically named port, then an exact type, then registry order.
    const input = candidates.find(p => p.name === handle) || candidates.find(p => p.type === out.type) || candidates[0];
    if (!input) return [];
    return incoming.filter(e => e.targetHandle === input.name).flatMap(e => sources(e.source, e.sourceHandle, next));
  }
  return edges.filter(e => !byId.get(e.target)?.data?.bypass && !byId.get(e.target)?.data?.unavailable).flatMap(e => {
    if (byId.get(e.source)?.data?.unavailable) return [{...e, source:null, sourceHandle:null}];
    if (!byId.get(e.source)?.data?.bypass) return [e];
    const target = defs(byId.get(e.target)?.data?.defId)?.ports?.in.find(p => p.name === e.targetHandle);
    let resolved = sources(e.source, e.sourceHandle).filter(s => {
      const out = defs(byId.get(s.source)?.data?.defId)?.ports?.out.find(p => p.name === s.sourceHandle);
      return out && target && compatible(out.type, target.type);
    });
    if (!target?.multi) resolved = resolved.slice(0, 1);
    // An empty wire stays wired, so consumers cannot fall back to a stale upload.
    if (!resolved.length) return [{...e, source:null, sourceHandle:null}];
    return resolved.map((s, i) => ({...e, ...s, id:i ? `${e.id}:bypass:${i}` : e.id}));
  });
}

export function executionGraph(graph, defs = getDef, {keepBlocked = false} = {}) {
  const nodes = graph.nodes.map(n => ({id:n.id, data:{defId:n.defId, bypass:n.bypass, unavailable:n.unavailable}}));
  const edges = graph.edges.map(e => ({id:e.id, source:e.from, sourceHandle:e.fromPort, target:e.to, targetHandle:e.toPort}));
  return {
    ...graph,
    nodes:graph.nodes.filter(n => !n.bypass && !n.unavailable),
    edges:executionEdges(nodes, edges, defs).filter(e => keepBlocked || e.source != null).map(e => ({id:e.id, from:e.source, fromPort:e.sourceHandle, to:e.target, toPort:e.targetHandle}))
  };
}

export function toggleBypass(nodes, ids) {
  const selected = new Set(ids);
  const targets = nodes.filter(n => selected.has(n.id));
  if (!targets.length || nodes.some(n => n.data.status === 'running')) return nodes;
  const bypass = !targets.every(n => n.data.bypass);
  return nodes.map(n => selected.has(n.id) ? {...n, data:{...n.data, bypass}} : n);
}

export function isBypassShortcut(event) {
  const target = event.target;
  return event.ctrlKey && !event.metaKey && !event.altKey && !event.shiftKey
    && !event.repeat && !event.isComposing && event.key?.toLowerCase() === 'b'
    && !target?.isContentEditable && !target?.closest?.('input, textarea, select, [role="textbox"], [contenteditable]:not([contenteditable="false"])');
}

export function assertNodeEnabled(rf, id) {
  const data = rf.getNodes().find(n => n.id === id)?.data;
  if (data?.unavailable) throw Error(t('availability.reason'));
  if (data?.bypass) throw Error('节点已跳过，请先恢复节点再运行。');
}
