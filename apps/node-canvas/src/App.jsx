import { uiError } from './messages.js';
import { useCallback, useEffect, useMemo, useRef, useState, useSyncExternalStore } from 'react';
import {
  ReactFlow, ReactFlowProvider, Background, BackgroundVariant, MiniMap, Controls,
  useNodesState, useEdgesState, addEdge, useReactFlow
} from '@xyflow/react';
import '@xyflow/react/dist/style.css';

import { getDef, compatible, productTemplates, isNodeAvailable, defTitle } from './flow/registry.js';
import * as ENGINE from './flow/engine.js';
import {executionGraph, toggleBypass, isBypassShortcut} from './flow/bypass.js';
import * as ALPHA from './flow/alphamate.js';
import { makeNode, nextId, defaultWidth } from './flow/nodeFactory.js';
import AlphaAccessDialog from './components/AlphaAccessDialog.jsx';
import PublishDialog from './components/PublishDialog.jsx';
import SeaNode from './components/SeaNode.jsx';
import LabNode from './components/LabNode.jsx';
import RefineNode from './components/RefineNode.jsx';
import Palette from './components/Palette.jsx';
import Inspector from './components/Inspector.jsx';
import ExportDialog from './components/ExportDialog.jsx';
import Lightbox from './components/Lightbox.jsx';
import HistoryDialog from './components/HistoryDialog.jsx';
import {restoreHistoryGroup,historyRestorePosition,hydrateHistoryNode} from './flow/historyRestore.js';
import { ALPHA_API, health as alphaHealth } from './flow/alphaClient.js';
import { selectedProject, subscribeProject } from './flow/projectSelection.js';
import { t, useLang, getLang } from './i18n.js';
import { IconPlay, IconClock, IconCode, IconExport, IconImport, IconTrash } from './components/icons.jsx';
import { labsProjectId, labsProject, canvasJobs, labsNavigate } from './labs-bridge.js';
import { LABS_TEMPLATES } from './labs-templates.js';

const nodeTypes = { sea: SeaNode, lab: LabNode, refine: RefineNode };
/* Labs（T38）：嵌入 Labs 时按 Labs 项目分别保存画板草稿。 */
const STORAGE_KEY = 'sea-flow-canvas-v2' + (labsProjectId ? ':' + labsProjectId : '');

const NODE_GAP = 260;
const EN_CANVAS_LABELS = {};
const ZH_CANVAS_LABELS = {
  'node.a11yDescription.default': '按回车或空格选中节点，按 Delete 删除，按 Esc 取消选择。',
  'node.a11yDescription.keyboardDisabled': '按回车或空格选中节点，再用方向键移动。按 Delete 删除，按 Esc 取消选择。',
  'node.a11yDescription.ariaLiveMessage': ({direction, x, y}) => `已将节点向${({up:'上', down:'下', left:'左', right:'右'})[direction] || direction}移动至 x: ${x}，y: ${y}`,
  'edge.a11yDescription.default': '按回车或空格选中连线，按 Delete 删除，按 Esc 取消选择。',
  'controls.ariaLabel': '画布控制',
  'controls.zoomIn.ariaLabel': '放大',
  'controls.zoomOut.ariaLabel': '缩小',
  'controls.fitView.ariaLabel': '缩放至适应视窗',
  'controls.interactive.ariaLabel': '切换画布交互',
  'minimap.ariaLabel': '缩略地图',
  'handle.ariaLabel': '连接端口'
};

/* RF 状态 → 引擎/编译器使用的图结构 */
function toGraph(nodes, edges, available) {
  return {
    nodes: nodes.map(n => ({ id: n.id, defId: n.data.defId, params: n.data.params || {}, bypass: !!n.data.bypass, unavailable: !available(n.data.defId) })),
    edges: edges.map(e => ({ id: e.id, from: e.source, fromPort: e.sourceHandle, to: e.target, toPort: e.targetHandle }))
  };
}

function App() {
  const lang = useLang(); /* 语言切换触发重渲染 */
  const [nodes, setNodes, onNodesChange] = useNodesState([]);
  const [edges, setEdges, onEdgesChange] = useEdgesState([]);
  const [selectedId, setSelectedId] = useState(null);
  const [running, setRunning] = useState(false);
  const [toast, setToast] = useState(null);
  const [alphaResult, setAlphaResult] = useState(null);
  const [publishing, setPublishing] = useState(false);
  const [accessOpen, setAccessOpen] = useState(false);
  const [alphaAccount, setAlphaAccount] = useState(null);
  useEffect(() => {
    const bridge = window.seaAlphaAccess;
    if (!bridge) return;
    let stopped = false;
    let received = false;
    const unsubscribe = bridge.onAccountChange(state => {
      received = true;
      if (!stopped) setAlphaAccount(state);
    });
    bridge.account().then(state => {
      if (!stopped && !received) setAlphaAccount(state);
    }).catch(() => {
      if (!stopped && !received) setAlphaAccount({status:'signedOut',issue:'unavailable'});
    });
    return () => { stopped=true; unsubscribe(); };
  }, []);
  const accountStatus = alphaAccount?.status;
  const [histOpen, setHistOpen] = useState(false);
  const [moreOpen, setMoreOpen] = useState(false);
  const [labsName, setLabsName] = useState('');
  useEffect(() => { labsProject().then(p => setLabsName(p?.name || '')).catch(() => {}); }, []);
  const [saveState, setSaveState] = useState('');
  const [ready, setReady] = useState(false);
  const viewportRef = useRef(null);
  const toastTimer = useRef(null);
  const rf = useReactFlow();
  const { screenToFlowPosition, fitView } = rf;

  /* 后台状态灯:挂载与每 15s 探活 /api/health,失联提前暴露(而不是等执行时报错)
   * ok=全就绪(M1+M2);partial=后台在跑但是旧版/缺 M2 配置;down=失联 */
  const [backend, setBackend] = useState('checking');
  const projectId = useSyncExternalStore(subscribeProject, selectedProject);
  const [projects, setProjects] = useState([]);
  const [projectsFailed, setProjectsFailed] = useState(false);
  const workflows = projects.find(project => project.id === projectId)?.workflows;
  const available = useCallback(id => isNodeAvailable(id, workflows), [workflows]);
  const canvasNodes = useMemo(() => nodes.map(node => {
    const unavailable = !available(node.data.defId);
    return {...node, connectable: !unavailable, data:{...node.data, unavailable}};
  }), [nodes, available]);

  useEffect(() => {
    let alive = true;
    async function checkProjects() {
      try {
        const response = await fetch(ALPHA_API + '/api/projects');
        const result = await response.json();
        if (!response.ok || !Array.isArray(result.items)) throw new Error('Invalid project list');
        if (alive) {
          setProjects(result.items);
          setProjectsFailed(false);
        }
      } catch {
        if (alive) setProjectsFailed(true);
      }
    }
    checkProjects();
    const timer = setInterval(checkProjects, 15000);
    return () => { alive = false; clearInterval(timer); };
  }, [accountStatus]);
  useEffect(() => {
    let alive = true;
    const check = async () => {
      const h = await alphaHealth();
      if (!alive) return;
      if (['webAppDisabled','accountDenied','noPublishedVersion'].includes(h?.accessStatus)) setBackend('restricted');
      else if (['missing','denied','accountExpired'].includes(h?.accessStatus)) setBackend('setup');
      else if (!h || !h.ok) setBackend('down');
      else if (h.m2 && h.m2.tokenConfigured) setBackend('ok');
      else setBackend('partial');
    };
    check();
    const iv = setInterval(check, 15000);
    return () => { alive = false; clearInterval(iv); };
  }, [projectId, accountStatus]);

  const showToast = useCallback((msg, ms) => {
    setToast(msg);
    clearTimeout(toastTimer.current);
    toastTimer.current = setTimeout(() => setToast(null), ms || 3600);
  }, []);

  useEffect(() => {
    const onKey = event => {
      if (location.hash !== '#canvas' || running || !isBypassShortcut(event)
        || document.querySelector('[role="dialog"], .dialog-backdrop, .lightbox-backdrop, .presentation-overlay')) return;
      const current = rf.getNodes();
      const selected = current.filter(n => n.selected && !n.data.unavailable).map(n => n.id);
      if (!selected.length || current.some(n => n.data.status === 'running')) return;
      event.preventDefault();
      setNodes(ns => toggleBypass(ns, selected));
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [rf, running, setNodes]);

  /* ---------- 连线校验 ---------- */
  const isValidConnection = useCallback(conn => {
    if (!conn.source || !conn.target || conn.source === conn.target) return false;
    const fromNode = nodes.find(n => n.id === conn.source);
    const toNode = nodes.find(n => n.id === conn.target);
    if (!fromNode || !toNode || !available(fromNode.data.defId) || !available(toNode.data.defId)) return false;
    const fromDef = getDef(fromNode.data.defId);
    const toDef = getDef(toNode.data.defId);
    const outPort = fromDef.ports.out.find(p => p.name === conn.sourceHandle);
    const inPort = toDef.ports.in.find(p => p.name === conn.targetHandle);
    if (!outPort || !inPort) return false;
    if (!compatible(outPort.type, inPort.type)) return false;
    if (!inPort.multi && edges.some(e => e.target === conn.target && e.targetHandle === conn.targetHandle)) return false;
    const graphEdges = edges.map(e => ({ from: e.source, to: e.target }));
    if (ENGINE.wouldCycle(graphEdges, conn.source, conn.target)) return false;
    return true;
  }, [nodes, edges, available]);

  const onConnect = useCallback(conn => {
    if (!isValidConnection(conn)) {
      showToast(t('toast.cantConnect'));
      return;
    }
    setEdges(eds => addEdge({ ...conn, type: 'default' }, eds));
  }, [isValidConnection, setEdges, showToast]);

  /* ---------- 节点增删 ---------- */
  const addNodeAt = useCallback((defId, position) => {
    const node = makeNode(defId, position);
    setNodes(ns => ns.concat(node));
    return node;
  }, [setNodes]);

  const canvasCenter = useCallback(() => {
    const el = document.querySelector('.react-flow');
    const rect = el ? el.getBoundingClientRect() : { left: 0, top: 0, width: 800, height: 600 };
    return screenToFlowPosition({ x: rect.left + rect.width / 2, y: rect.top + rect.height / 2 });
  }, [screenToFlowPosition]);

  const handleAddNode = useCallback(defId => {
    if (!available(defId)) return;
    const c = canvasCenter();
    const node = addNodeAt(defId, { x: Math.round(c.x - 100), y: Math.round(c.y) });
    setSelectedId(node.id);
  }, [addNodeAt, canvasCenter, available]);

  const handleRestoreHistory = useCallback(async item => {
    // Read files first. Nothing on the existing canvas changes if restoration fails.
    const group = await restoreHistoryGroup(item);
    const position = historyRestorePosition(rf.getNodes(), canvasCenter());
    const restoredNodes = group.nodes.map(n => ({...n,position:{x:n.position.x+position.x,y:n.position.y+position.y}}));
    setNodes(ns => ns.map(n => ({...n,selected:false})).concat(restoredNodes));
    setEdges(es => es.concat(group.edges));
    setSelectedId(group.mainId);
    setHistOpen(false);
    // Fit only the inserted group, not the whole existing canvas.
    requestAnimationFrame(() => requestAnimationFrame(() => fitView({nodes:restoredNodes.map(n=>({id:n.id})),padding:0.18,duration:350})));
    showToast((getLang()==='en'
      ? `Restored ${group.nodes.length} nodes. Existing canvas kept; no AI run was started.`
      : `已恢复 ${group.nodes.length} 个节点，保留现有画布，未重新生成。`)
      + (group.warnings.length ? (getLang()==='en'?' Some old upstream settings were not archived; see the restored node note.':' 旧记录部分上游设置未存档，请查看恢复节点提示。') : ''),7000);
  }, [rf,canvasCenter,setNodes,setEdges,fitView,showToast]);

  /* 主链连线:from 的第一个输出口 → to 的第一个兼容且未占用的输入口 */
  const wireMain = useCallback((fromNode, toNode, currentEdges) => {
    const fromDef = getDef(fromNode.data.defId);
    const toDef = getDef(toNode.data.defId);
    for (const out of fromDef.ports.out) {
      for (const inn of toDef.ports.in) {
        if (currentEdges.some(e => e.target === toNode.id && e.targetHandle === inn.name)) continue;
        if (!compatible(out.type, inn.type)) continue;
        currentEdges.push({
          id: nextId('e'),
          source: fromNode.id, sourceHandle: out.name,
          target: toNode.id, targetHandle: inn.name,
          type: 'default'
        });
        return true;
      }
    }
    return false;
  }, []);

  /* F 产品功能模板:Brief 输入 → 模块链 → 输出,补齐必填的 config 输入 */
  const handleAddTemplate = useCallback(tplId => {
    const tpl = productTemplates().find(t => t.id === tplId);
    if (!tpl) return;
    if (!tpl.modules.every(available)) {
      const missing = tpl.modules.filter(id => !available(id)).map(id => defTitle(getDef(id), 'zh')).join('、');
      showToast('模板「' + defTitle(tpl, 'zh') + '」中的 ' + missing + ' 未接入当前 Alpha 项目，无法插入。', 6000);
      return;
    }
    const base = canvasCenter();
    const startX = Math.round(base.x - (tpl.modules.length * NODE_GAP) / 2);
    const y = Math.round(base.y);

    const newNodes = [];
    const newEdges = [];
    const brief = makeNode('io.brief', { x: startX, y });
    newNodes.push(brief);
    let prev = brief;
    const mods = [];
    tpl.modules.forEach(mid => {
      const m = makeNode(mid, { x: prev.position.x + NODE_GAP, y });
      newNodes.push(m);
      wireMain(prev, m, newEdges);
      prev = m;
      mods.push(m);
    });
    const out = makeNode('io.output', { x: prev.position.x + NODE_GAP, y });
    newNodes.push(out);
    wireMain(prev, out, newEdges);

    /* 补齐未被主链覆盖的必填输入 */
    let configNode = null;
    mods.forEach(m => {
      const def = getDef(m.data.defId);
      def.ports.in.filter(p => !p.optional).forEach(p => {
        if (newEdges.some(e => e.target === m.id && e.targetHandle === p.name)) return;
        if (p.type === 'config') {
          if (!configNode) {
            configNode = makeNode('io.config', { x: m.position.x, y: y - 150 });
            newNodes.push(configNode);
          }
          newEdges.push({ id: nextId('e'), source: configNode.id, sourceHandle: 'config', target: m.id, targetHandle: p.name, type: 'default' });
        } else if (p.type === 'text' || p.type === 'brief') {
          newEdges.push({ id: nextId('e'), source: brief.id, sourceHandle: 'text', target: m.id, targetHandle: p.name, type: 'default' });
        }
      });
    });

    setNodes(ns => ns.concat(newNodes));
    setEdges(es => es.concat(newEdges));
    showToast((getLang() === 'en'
      ? 'Template inserted: ' + defTitle(tpl, 'en') + '. Fill in the brief to get started.'
      : '已插入模板 ' + tpl.title + '。填写需求后即可开始。'));
  }, [canvasCenter, setNodes, setEdges, wireMain, showToast, available]);

  const handleDeleteNode = useCallback(id => {
    setNodes(ns => ns.filter(n => n.id !== id));
    setEdges(es => es.filter(e => e.source !== id && e.target !== id));
    setSelectedId(null);
  }, [setNodes, setEdges]);

  const handleParamChange = useCallback((id, value) => {
    setNodes(ns => ns.map(n => n.id === id ? { ...n, data: { ...n.data, params: { ...n.data.params, value } } } : n));
  }, [setNodes]);

  const handleParamsPatch = useCallback((id, patch) => {
    setNodes(ns => ns.map(n => n.id === id ? { ...n, data: { ...n.data, params: { ...n.data.params, ...patch } } } : n));
  }, [setNodes]);

  const runFlow = useCallback(async () => {
    if (running || nodes.some(n=>n.data.status==='running')) return;
    if (!nodes.some(n => available(n.data.defId) && !n.data.bypass)) { showToast(t('availability.noRunnableNodes')); return; }
    setRunning(true);
    setNodes(ns => ns.map(n => n.data.bypass || !available(n.data.defId) ? n : ({ ...n, data: { ...n.data, status: 'idle', output: null } })));
    const graph = toGraph(nodes, edges, available);
    const summary = await ENGINE.run(graph.nodes, graph.edges, getDef, {
      onStatus(id, status) {
        setNodes(ns => ns.map(n => n.id === id ? { ...n, data: { ...n.data, status } } : n));
      },
      onOutput(id, output) {
        setNodes(ns => ns.map(n => n.id === id ? { ...n, data: { ...n.data, output } } : n));
      },
      onError(msg) { showToast(uiError(msg)); }
    });
    setRunning(false);
    if (typeof summary?.total === 'number') {
      showToast(summary.ok
        ? (getLang() === 'en'
          ? 'Run finished: ' + summary.total + ' nodes' + (summary.review ? ', ' + summary.review + ' AI results pending review (mock)' : '')
          : '执行完成:' + summary.total + ' 个节点' + (summary.review ? ',' + summary.review + ' 个含 AI 结果待复核(mock)' : ''))
        : (getLang() === 'en'
          ? 'Run finished with ' + summary.failed + ' failed node(s) — click a node for details.'
          : '执行完成,' + summary.failed + ' 个节点失败,点击节点查看原因。'));
    }
  }, [running, nodes, edges, setNodes, showToast, available]);

  /* ---------- Labs 联动（T38）：真实执行登记到「任务记录」 ---------- */
  const jobRefs = useRef(new Map());
  useEffect(() => {
    if (running) return; /* 模拟试跑不调用 Alpha，不登记任务 */
    for (const node of nodes) {
      const status = node.data.status, record = jobRefs.current.get(node.id);
      const def = getDef(node.data.defId);
      const title = def ? defTitle(def, getLang()) : node.data.defId;
      if (status === 'running' && !record) {
        const entry = {id: null, pending: canvasJobs.start(title, {id: node.id, title})};
        jobRefs.current.set(node.id, entry);
        entry.pending.then(id => { entry.id = id; }).catch(() => {});
      } else if (record && status !== 'running') {
        jobRefs.current.delete(node.id);
        const value = node.data.output?.data?.value;
        const candidates = Array.isArray(value?.candidates) ? value.candidates.map((c, i) => ({url: c.url, title: (value.titles || [])[i] || (title + ' · 候选 ' + (i + 1))})).filter(c => c.url) : [];
        const failed = status === 'error' || node.data.output?.status === 'error';
        record.pending.then(id => canvasJobs.finish(id, failed
          ? {status: 'interrupted', error: String(node.data.output?.notes || '节点执行失败。').slice(0, 500)}
          : {status: 'done', candidates})).catch(() => {});
      }
    }
  }, [nodes, running]);
  /* Labs 工作流模板：按模板的节点与连线插入整条链，放在当前视口中央。 */
  const addLabsTemplate = useCallback(id => {
    const tpl = LABS_TEMPLATES.find(item => item.id === id);
    if (!tpl) return;
    const missing = tpl.nodes.filter(item => !available(item.defId)).map(item => defTitle(getDef(item.defId), 'zh'));
    if (missing.length) { showToast('模板「' + tpl.name + '」中的 ' + [...new Set(missing)].join('、') + ' 未接入当前 Alpha 项目，无法插入。', 6000); return; }
    const c = canvasCenter();
    const width = Math.max(...tpl.nodes.map(item => item.x)) + 260, height = Math.max(...tpl.nodes.map(item => item.y)) + 200;
    const made = Object.fromEntries(tpl.nodes.map(item => [item.key, makeNode(item.defId, {x: Math.round(c.x - width / 2 + item.x), y: Math.round(c.y - height / 2 + item.y)})]));
    const added = Object.values(made);
    setNodes(ns => ns.map(n => ({...n, selected: false})).concat(added.map((n, i) => ({...n, selected: i === 0}))));
    setEdges(es => es.concat(tpl.edges.map(([from, fromPort, to, toPort]) => ({id: nextId('e'), source: made[from].id, sourceHandle: fromPort, target: made[to].id, targetHandle: toPort, type: 'default'}))));
    setSelectedId(added[0].id);
    requestAnimationFrame(() => requestAnimationFrame(() => fitView({nodes: added.map(n => ({id: n.id})), padding: 0.2, duration: 300})));
    showToast('已插入模板「' + tpl.name + '」。', 3600);
  }, [available, canvasCenter, setNodes, setEdges, fitView, showToast]);
  useEffect(() => {
    const onMessage = event => {
      if (event.origin !== location.origin || event.source !== window.parent) return;
      if (event.data?.type === 'labs:addTemplate') (String(event.data.id).startsWith('labs-') ? addLabsTemplate : handleAddTemplate)(event.data.id);
    };
    window.addEventListener('message', onMessage);
    return () => window.removeEventListener('message', onMessage);
  });

  /* ---------- 持久化 ---------- */
  const saveTimer = useRef(null);
  useEffect(() => {
    if (!ready) return;
    clearTimeout(saveTimer.current);
    saveTimer.current = setTimeout(() => {
      try {
        localStorage.setItem(STORAGE_KEY, JSON.stringify({
          nodes: nodes.map(n => ({
            id: n.id, type: n.type, position: n.position, style: n.style,
            width: n.width, height: n.height, /* NodeResizer 调整后的尺寸存在顶层属性上 */
            data: { defId: n.data.defId, params: n.data.params || {}, bypass: !!n.data.bypass }
          })),
          edges,
          viewport: viewportRef.current
        }));
        setSaveState(new Date().toLocaleTimeString());
      } catch (e) {
        setSaveState('');
      }
    }, 300);
  }, [nodes, edges, ready]);

  /* 启动:恢复存档或载入示例(F1 KV 草案生成) */
  useEffect(() => {
    let restored = false;
    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      if (raw) {
        const data = JSON.parse(raw);
        if (Array.isArray(data.nodes)) {
          setNodes(data.nodes.map(n => hydrateHistoryNode({
            ...n,
            width: typeof n.width === 'number' ? n.width : undefined,
            height: typeof n.height === 'number' ? n.height : undefined,
            style: (n.style && n.style.width) ? n.style : { width: defaultWidth(n.data.defId) },
            data: { ...n.data, status: 'idle', output: null }
          })));
          setEdges(data.edges || []);
          viewportRef.current = data.viewport || null;
          restored = true;
        }
      }
    } catch (e) { /* 忽略损坏存档 */ }

    if (!restored) {
      const brief = makeNode('io.brief', { x: 60, y: 160 });
      const m1 = makeNode('M1', { x: 390, y: 160 });
      const out = makeNode('io.output', { x: 720, y: 160 });
      setNodes([brief, m1, out]);
      setEdges([
        { id: nextId('e'), source: brief.id, sourceHandle: 'text', target: m1.id, targetHandle: 'brief', type: 'default' },
        { id: nextId('e'), source: m1.id, sourceHandle: 'candidates', target: out.id, targetHandle: 'result', type: 'default' }
      ]);
      setSaveState('');
      setTimeout(() => fitView({ padding: 0.25 }), 50);
    } else {
      setSaveState('');
    }
    setReady(true);
    /* Labs（T38）：通知外壳画板已就绪，可接收模板插入。 */
    if (window.parent !== window) window.parent.postMessage({ type: 'labs:ready' }, location.origin);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  /* ---------- 导入 / 导出 ---------- */
  const exportJSON = () => {
    const a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([JSON.stringify({ nodes, edges }, null, 2)], { type: 'application/json' }));
    a.download = 'flow-canvas.json';
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  };

  const importJSON = ev => {
    const f = ev.target.files && ev.target.files[0];
    if (!f) return;
    const reader = new FileReader();
    reader.onload = () => {
      try {
        const data = JSON.parse(reader.result);
        setNodes((data.nodes || []).map(n => ({
          ...n,
          width: typeof n.width === 'number' ? n.width : undefined,
          height: typeof n.height === 'number' ? n.height : undefined,
          style: (n.style && n.style.width) ? n.style : { width: defaultWidth(n.data && n.data.defId) },
          data: { status: 'idle', output: null, params: {}, ...n.data }
        })));
        setEdges(data.edges || []);
        setSelectedId(null);
        showToast(t('toast.imported') + ' ' + (data.nodes || []).length);
      } catch (e) { showToast(t('toast.importFail') + ' ' + e.message); }
    };
    reader.readAsText(f);
    ev.target.value = '';
  };

  const clearAll = () => {
    if (!window.confirm(t('toast.clearConfirm'))) return;
    setNodes([]);
    setEdges([]);
    setSelectedId(null);
  };

  const exportAlphamate = () => {
    setAlphaResult(ALPHA.compile(toGraph(nodes, edges, available)));
  };

  const selectedNode = canvasNodes.find(n => n.id === selectedId) || null;

  return (
    <div className="app">
      <header className="topbar">
        <div className="topbar-title">
          <h1>专业工作台</h1>
          <small>{[labsName, saveState ? t('bar.saved') + ' ' + saveState : '', nodes.length + ' 个节点 / ' + edges.length + ' 条连线',
            backend === 'down' ? '画板后台未连接' : backend === 'setup' ? 'Alpha 凭证未配置' : backend === 'restricted' ? 'Alpha 访问受限' : ''].filter(Boolean).join('　·　')}</small>
        </div>
        <div className="topbar-actions">
          <button className="btn" onClick={runFlow} disabled={running || nodes.some(n=>n.data.status==='running')} title="按连线检查整条流程。不调用 Alpha，生成内容为模拟结果；真实生成请用节点上的「生成本节点」。">
            <IconPlay size={13} /> 模拟试跑
          </button>
          <button className="btn" onClick={() => setHistOpen(true)} title={t('btn.history.tip')}>
            <IconClock size={13} /> 运行历史
          </button>
          <div className="topbar-more">
            <button className="btn" aria-haspopup="menu" aria-expanded={moreOpen} onClick={() => setMoreOpen(!moreOpen)}>更多</button>
            {moreOpen && <div className="more-menu" role="menu" onClick={() => setMoreOpen(false)}>
              <label className="more-item" role="menuitem"><IconImport size={13} /> 导入工作流
                <input type="file" accept="application/json" hidden onChange={importJSON} /></label>
              <button className="more-item" role="menuitem" onClick={exportJSON}><IconExport size={13} /> 导出工作流 JSON</button>
              <button className="more-item" role="menuitem" onClick={exportAlphamate}><IconCode size={13} /> 导出 alphamate 草案</button>
              <button className="more-item" role="menuitem" onClick={() => labsNavigate('service')}>Alpha 项目与凭证</button>
              <button className="more-item danger" role="menuitem" onClick={clearAll}><IconTrash size={13} /> 清空画布</button>
            </div>}
          </div>
          {window.seaAlphaAccess && <button className="btn" onClick={()=>setAccessOpen(true)}>{t('btn.alphaAccess')}</button>}
          <button className="btn primary" onClick={()=>setPublishing(true)}>封装为应用</button>
        </div>
      </header>

      <Palette available={available} onAddNode={handleAddNode} onAddTemplate={handleAddTemplate} />

      <main className="canvas-wrap">
        <ReactFlow
          nodes={canvasNodes}
          edges={edges}
          nodeTypes={nodeTypes}
          onNodesChange={onNodesChange}
          onEdgesChange={onEdgesChange}
          onConnect={onConnect}
          isValidConnection={isValidConnection}
          onSelectionChange={sel => setSelectedId(sel.nodes.length ? sel.nodes[0].id : null)}
          onMoveEnd={(ev, vp) => { viewportRef.current = vp; }}
          defaultViewport={viewportRef.current || undefined}
          deleteKeyCode={['Backspace', 'Delete']}
          minZoom={0.25}
          maxZoom={2}
          proOptions={{ hideAttribution: true }}
          ariaLabelConfig={lang === 'zh' ? ZH_CANVAS_LABELS : EN_CANVAS_LABELS}
        >
          <Background variant={BackgroundVariant.Dots} gap={28} size={1.2} color="#cfc8b8" />
          <MiniMap pannable zoomable className="minimap" />
          <Controls />
        </ReactFlow>
        <div className="mobile-note">
          <h2>{t('mobile.title')}</h2>
          <p>{t('mobile.desc')}</p>
        </div>
      </main>

      <Inspector node={selectedNode} onParamChange={handleParamChange} onParamsPatch={handleParamsPatch} onDelete={handleDeleteNode} alphaProject={projects.find(p => p.id === projectId)} />



      {accessOpen && <AlphaAccessDialog projects={projects} account={alphaAccount} onClose={()=>setAccessOpen(false)} />}
      <>{publishing && <PublishDialog graph={executionGraph(toGraph(nodes, edges, available))} selectedId={selectedNode?.data.bypass || selectedNode?.data.unavailable ? null : selectedId} onClose={()=>setPublishing(false)}/>}</>
      <ExportDialog result={alphaResult} onClose={() => setAlphaResult(null)} />
      <HistoryDialog open={histOpen} onClose={() => setHistOpen(false)} onRestore={handleRestoreHistory} />
      <Lightbox />
      {toast && <div className="toast">{toast}</div>}
    </div>
  );
}

export default function AppWithProvider() {
  return (
    <ReactFlowProvider>
      <App />
    </ReactFlowProvider>
  );
}
