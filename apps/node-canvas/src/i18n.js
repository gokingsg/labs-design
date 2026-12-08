/* Sea Flow Canvas —— 轻量 i18n(模块级 store;英文默认,localStorage 记忆) */
import { useSyncExternalStore } from 'react';

const KEY = 'sea-flow-lang';
const languageBridge = globalThis.window?.seaCanvasLanguage;
let lang = (languageBridge?.get() ?? (typeof localStorage !== 'undefined' && localStorage.getItem(KEY))) === 'zh' ? 'zh' : 'en';
const listeners = new Set();

function emit() { listeners.forEach(l => l()); }

export function setLang(next) {
  lang = next === 'zh' ? 'zh' : 'en';
  try { localStorage.setItem(KEY, lang); } catch { /* ignore */ }
  languageBridge?.set(lang).catch(() => {});
  emit();
}
export function getLang() { return lang; }
export function tr(en, zh) { return lang === 'zh' ? zh : en; }
export function toggleLang() { setLang(lang === 'en' ? 'zh' : 'en'); }
export function useLang() {
  return useSyncExternalStore(
    cb => { listeners.add(cb); return () => listeners.delete(cb); },
    () => lang
  );
}

/* ---------- 文案字典 ---------- */
const DICT = {
  'availability.label': {en:'Unavailable', zh:'暂不可用'},
  'availability.reason': {en:'This node has no Alpha workflow connected in the selected project.', zh:'此节点在所选项目中尚未接入 Alpha 工作流。'},
  'availability.template': {en:'This template contains nodes with no Alpha workflow in the selected project.', zh:'此模板包含在所选项目中尚未接入 Alpha 工作流的节点。'},
  'availability.noRunnableNodes': {en:'There are no active nodes to run on this canvas.', zh:'当前画布没有可运行的节点。'},
  'bypass.runBlocked': {en:'Restore this bypassed node before running it.', zh:'节点已跳过，请先恢复节点再运行。'},
  'btn.alphaAccess': {en:'Alpha Access', zh:'Alpha 接入'},
  'btn.studio': {en:'Studio', zh:'工作室'},
  'btn.publish': {en:'Publish Function', zh:'发布功能'},
  'btn.exportAlpha.tip': {en:'Export an Alpha workflow schema', zh:'导出 Alpha 工作流结构'},
  'btn.language': {en:'Switch language to Chinese', zh:'切换语言为英文'},
  'brief.placeholder': {en:'Example: annual event key visual, theme “Together”, with room for the event title.', zh:'例如：年会主视觉，主题「同行」，为活动标题留出空间。'},
  'node.unknown': {en:'Unknown node', zh:'未知节点'},
  'node.preview': {en:'Preview', zh:'预览'},
  'node.candidate': {en:'Candidate', zh:'候选方案'},
  'node.alphaLive': {en:'Live via Alpha', zh:'通过 Alpha 真实运行'},
  'bypass.skip': {en:'Bypass', zh:'跳过'},
  'bypass.skipped': {en:'Bypassed', zh:'已跳过'},
  'bypass.skipTip': {en:'Bypass node · Control + B', zh:'跳过节点 · Control + B'},
  'bypass.restoreTip': {en:'Restore node · Control + B', zh:'恢复节点 · Control + B'},
  'bypass.hint': {en:'Skipped: compatible inputs flow through. Without a compatible input, this node supplies no data. Click Bypassed or press Control + B to restore.', zh:'已跳过：兼容输入会直接传给下游；没有兼容输入时不输出数据。点击「已跳过」或按 Control + B 恢复。'},
  'final.prompt': { en: 'Final polish · fixed instruction', zh: '终稿强化 · 固定提示词' },
  'final.run': { en: 'Enhance final image', zh: '强化终稿细节' },
  'app.sub': { en: 'Infinite canvas · compose capability modules into alphamate workflows', zh: '无限画布 · 编排功能模块,编译为 alphamate 工作流' },

  'btn.run': { en: 'Dry Run', zh: '本地试跑' },
  'btn.run.tip': { en: 'Check the data flow locally using simulated AI results. Use the button on a node to run it in Alpha.', zh: '使用模拟 AI 结果在本机检查数据流。通过节点内的按钮在 Alpha 中运行。' },
  'btn.live': { en: 'Live Run M1', zh: '真实试跑 M1' },
  'btn.live.tip': { en: 'Generate key visual candidates using the selected Alpha project', zh: '使用所选 Alpha 项目生成主视觉候选' },
  'btn.liveM2': { en: 'Live Run M2', zh: '真实试跑 M2' },
  'btn.liveM2.tip': { en: 'Refine an image in the selected Alpha project by editing regions, adding text, or removing elements', zh: '使用所选 Alpha 项目精修图像，可局部修改、添加文字或删除元素' },
  'btn.history': { en: 'History', zh: '历史' },
  'btn.history.tip': { en: 'Archived results of previous live runs', zh: '历次真实生成的本地存档' },
  'btn.exportAlpha': { en: 'Export Draft', zh: '导出 alphamate 草案' },
  'btn.exportJson': { en: 'Export JSON', zh: '导出 JSON' },
  'btn.import': { en: 'Import', zh: '导入' },
  'btn.clear': { en: 'Clear', zh: '清空' },
  'btn.close': { en: 'Close', zh: '关闭' },
  'btn.deleteNode': { en: 'Delete node', zh: '删除节点' },

  'status.running': { en: 'Running', zh: '运行中' },
  'status.generating': { en: 'Generating', zh: '生成中' },
  'status.done': { en: 'Done', zh: '完成' },
  'status.review': { en: 'Review', zh: '待复核' },
  'status.error': { en: 'Failed', zh: '失败' },
  'statusTip.running': { en: 'Executing…', zh: '正在执行' },
  'statusTip.generating': { en: 'Generating via alphamate…', zh: '正在调用 alphamate 生成' },
  'statusTip.done': { en: 'Done (input / deterministic compute, trustworthy)', zh: '已完成(输入/确定性计算,结果可信)' },
  'statusTip.review': { en: 'AI-generated draft: must be reviewed and refined by Labs Design Team before delivery', zh: 'AI 生成的草案:需 Labs Design Team 复核、修正后才能交付使用' },
  'statusTip.error': { en: 'Execution failed — see error on the node or in the side panel', zh: '执行失败,查看节点上的错误信息或右侧面板' },

  'cat.io': { en: 'Inputs / Outputs', zh: '输入 / 输出' },
  'cat.m': { en: 'Modules', zh: '功能模块' },
  'cat.tpl': { en: 'Templates', zh: '产品功能模板' },
  'cat.lab': { en: 'Live Test', zh: '测试(真实执行)' },

  'insp.empty1': {
    en: 'Select a node to view parameters and output. Use the left rail to open a category drawer; F templates insert a whole module chain in one click.',
    zh: '选中节点查看参数与输出。左侧图标栏展开分类抽屉;F 产品功能模板一键插入整条模块链。'
  },
  'insp.empty2': {
    en: 'G/V/K/E atomic capabilities are low-level execution details — they expand automatically when exporting an alphamate draft.',
    zh: 'G/V/K/E 原子能力是底层执行细节,导出 alphamate 草案时自动展开。'
  },
  'insp.boundary': { en: 'Boundary', zh: '边界' },
  'insp.atoms': { en: 'Internal execution (expanded on export)', zh: '内部执行(导出 alphamate 时展开)' },
  'insp.recentOutput': { en: 'Latest output', zh: '最近输出' },
  'insp.atomsNote': { en: 'Internal execution (expanded on export)', zh: '内部执行(导出 alphamate 时展开)' },

  'lab.title': { en: 'Test · KV Preview', zh: '测试 · KV 预览生成' },
  'lab.briefPh': { en: 'Campaign brief: theme, audience, style, deliverables…', zh: '活动 Brief:主题、受众、风格、所需物料…' },
  'lab.addRefs': { en: 'Reference images', zh: '参考图' },
  'lab.dropHint': { en: 'Click or drop files, multiple allowed', zh: '点击或拖入,可多选' },
  'lab.directions': { en: 'directions', zh: '个方向' },
  'lab.generate': { en: 'Generate', zh: '生成预览' },
  'lab.generating': { en: 'Generating (15–30s)…', zh: '生成中（约 15–30 秒）…' },
  'lab.runningHint': { en: 'Calling alphamate — usually 15–30s, please wait…', zh: '正在调用 alphamate 生成,通常 15–30 秒,请稍候…' },
  'lab.realNote': { en: 'Generated by alphamate · draft pending review', zh: 'alphamate 真实生成 · 草案待复核' },

  'lab2.title': { en: 'Test · Visual Refinement', zh: '测试 · 视觉精修' },
  'lab2.upload': { en: 'Base image', zh: '底图' },
  'lab2.dropHint': { en: 'Click or drop one image', zh: '点击或拖入一张图' },
  'lab2.instrPh': {
    en: 'Edit instruction, e.g. change the background to deep blue; add the title "TOGETHER 2026" at top center in bold white; remove the logo at bottom right…',
    zh: '修改指令,例如:背景换成深蓝色;顶部居中加标题「同行 2026」白色粗体;删除右下角 logo…'
  },
  'lab2.chipEdit': { en: 'Edit', zh: '修改' },
  'lab2.chipText': { en: 'Add text', zh: '加文字' },
  'lab2.chipRemove': { en: 'Remove', zh: '删元素' },
  'lab2.snipEdit': { en: 'change the background to ', zh: '把背景改成' },
  'lab2.snipText': { en: 'add the title "…" at top center in bold white', zh: '顶部居中添加标题「…」,白色粗体' },
  'lab2.snipRemove': { en: 'remove the … at the bottom right', zh: '删除右下角的…' },
  'lab2.refine': { en: 'Refine', zh: '精修' },
  'lab2.refining': { en: 'Refining (15–30s)…', zh: '精修中(约 15–30s)…' },
  'lab2.runningHint': { en: 'Calling alphamate M2 — usually 15–30s, please wait…', zh: '正在调用 alphamate M2,通常 15–30 秒,请稍候…' },
  'lab2.before': { en: 'Base', zh: '底图' },
  'lab2.after': { en: 'Refined', zh: '精修结果' },
  'lab2.prompt': { en: 'Edit prompt resolved by alphamate', zh: 'alphamate 解析出的编辑提示词' },

  /* M2 节点体(画布内交互) */
  'm2.base': { en: 'Base image', zh: '底图' },
  'm2.noBase': {
    en: 'Nothing flowing in yet — connect an image node, or generate on the M1 node and pick a candidate.',
    zh: '还没有底图流入:连接参考图节点,或先在 M1 节点生成候选图并点「选用」。'
  },
  'm2.srcImageNode': { en: 'image node', zh: '参考图节点' },
  'm2.useWired': { en: 'Instruction from connected text node — edit it at the source', zh: '指令来自连线的文本节点,请在源头编辑' },
  'm2.run': { en: 'Refine this node', zh: '精修本节点' },
  'm2.continue': { en: 'Continue refining', zh: '继续精修' },
  'm2.continueTip': {
    en: 'Insert a downstream M2 wired to this result (M1 → M2 → M2 chain)',
    zh: '在下游插入接续本结果的 M2(M1 → M2 → M2 持续编辑链)'
  },

  /* 后台状态灯 */
  'backend.ok': { en: 'Alpha is reachable · M1 and M2 credentials configured', zh: 'Alpha 可连接 · 已配置 M1 和 M2 凭据' },
  'backend.partial': {
    en: 'M2 credentials are missing. Check Alpha Access.',
    zh: '缺少 M2 凭据，请打开「Alpha 接入」检查。'
  },
  'backend.down': {
    en: 'Connection unavailable. Check the network and reopen Sea Flow Canvas.',
    zh: '连接不可用。请检查网络并重新打开 Sea Flow Canvas。'
  },
  'backend.setup': { en: 'Alpha credentials are missing or invalid. Open Alpha Access to configure them.', zh: 'Alpha 凭据尚未配置或已失效。请打开「Alpha 接入」。' },
  'backend.restricted': {en:'The Alpha account needs authorization for this project’s key visual workflow. Open Alpha Access for details.', zh:'当前 Alpha 账号需要该项目主视觉工作流的授权。请打开「Alpha 接入」查看详情。'},
  'backend.checking': { en: 'Checking local backend…', zh: '正在检查本地后台…' },

  /* 候选选用(流向下游的数据) */
  'node.useAsBase': { en: 'Use as base for downstream', zh: '选用:作为下游(M2 等)的输入' },
  'node.useAsBaseShort': { en: 'Select', zh: '选用' },
  'node.selectedBase': { en: 'Selected — this is what flows downstream', zh: '已选用:此项才是流向下游的数据' },

  'node.uploadImage': { en: 'Upload reference images', zh: '上传参考图' },
  'node.uploadImageMulti': { en: 'Upload reference images (multi)', zh: '上传参考图(可多选)' },
  'node.uploadFile': { en: 'Upload file', zh: '上传文件' },
  'node.addMore': { en: 'Add more', zh: '继续添加' },
  'node.fileChosen': { en: 'File selected', zh: '已选择文件' },
  'node.refImage': { en: 'Reference image', zh: '参考图' },
  'node.dropOrClick': { en: 'Click or drop files', zh: '点击或拖入文件' },
  'node.liveCands': { en: 'live · pending review · click to enlarge', zh: '真实生成 · 待复核 · 点击放大' },
  'node.multiTip': { en: 'multiple connections allowed', zh: '可多连' },
  'node.optional': { en: 'optional', zh: '可选' },
  'node.remove': { en: 'Remove', zh: '移除' },

  'hist.title': { en: 'Generation History', zh: '生成历史' },
  'hist.desc': {
    en: 'Every live run (M1 drafts / M2 refinement, toolbar or test node) is archived locally to output/history/. Files on alphamate expire in ~24h; local archives persist.',
    zh: '每次真实生成(M1 草案 / M2 精修,顶栏试跑 / 测试节点)自动存档到本地 output/history/(alphamate 平台文件约 24h 过期,本地存档长期有效)。'
  },
  'hist.restore': {en:'Restore to canvas',zh:'恢复到画布'},
  'hist.restoring': {en:'Restoring…',zh:'正在恢复…'},
  'hist.restoreFailed': {en:'Restore failed; the canvas was not changed.',zh:'恢复失败，画布未改动。'},
  'hist.restoreHint': {en:'Restore adds this run’s inputs, operation and saved results as a new connected group. Existing nodes stay unchanged; no AI generation is triggered. Older records restore only the settings they actually saved.',zh:'恢复会把本次输入、功能节点和已有结果作为新的一组加入画布，不覆盖现有节点、不重新生成。旧记录仅恢复实际保存过的设置。'},
  'hist.loading': { en: 'Loading…', zh: '加载中…' },
  'hist.empty': { en: 'No runs yet. Use the generate or refine button on a node to create one.', zh: '还没有生成记录。在节点上生成或精修一次即可产生。' },
  'hist.refs': { en: 'ref images', zh: '张参考图' },
  'hist.archiveNote': { en: 'archive · draft pending review', zh: '历史存档 · 草案待复核' },

  'export.title': { en: 'alphamate Workflow Draft', zh: 'alphamate 工作流草案' },
  'export.desc': {
    en: 'Below is the compiled Alpha Intelligence workflow schema draft skeleton. Model choices, prompts and variable references are marked TODO — complete them per alphamate docs and submit via submit_schema.sh (only counts when lint passes).',
    zh: '下面是编译出的 Alpha Intelligence workflow schema 草案骨架。模型选择、提示词与变量引用标注为 TODO,需按 alphamate 文档补全后由 submit_schema.sh 提交(lint 校验通过才算数)。'
  },
  'export.warning': { en: 'Warnings:', zh: '注意:' },
  'export.steps': { en: 'Submit steps', zh: '提交步骤' },
  'export.download': { en: 'Download schema_draft.json', zh: '下载 schema_draft.json' },

  'lb.open': { en: 'Open / download in new tab', zh: '在新窗口打开 / 下载' },

  'toast.emptyCanvas': { en: 'Canvas is empty — add nodes from the left rail.', zh: '画布为空,先从左侧添加节点。' },
  'toast.noM1': { en: 'No M1 module on the canvas — add one first.', zh: '画布上没有 M1 模块,请先从节点库添加。' },
  'toast.noBrief': { en: 'M1 brief input is not connected to a Brief node, or it is empty.', zh: 'M1 的 brief 输入未连接 Brief 节点,或内容为空。' },
  'toast.noM2': { en: 'No M2 module on the canvas — add one first.', zh: '画布上没有 M2 模块,请先从节点库添加。' },
  'toast.cantConnect': { en: 'Cannot connect: type mismatch / input occupied / would form a cycle.', zh: '无法连接:类型不匹配 / 输入口已占用 / 会形成环。' },
  'toast.clearConfirm': { en: 'Clear the canvas? (local save will be overwritten)', zh: '清空画布?(本地存档会被覆盖)' },
  'toast.imported': { en: 'Imported nodes:', zh: '已导入节点数:' },
  'toast.importFail': { en: 'Import failed:', zh: '导入失败:' },

  'bar.hint': { en: 'Control + B to bypass · Drag ports to connect · Delete to remove · Scroll to zoom · Drag canvas to pan · Drag node corner to resize', zh: 'Control + B 跳过 / 恢复 · 拖动端口连线 · Delete 删除选中 · 滚轮缩放 · 拖动空白平移 · 拖节点边角调整大小' },
  'bar.nodes': { en: 'nodes', zh: '节点' },
  'bar.edges': { en: 'edges', zh: '连线' },
  'bar.saved': { en: 'Autosaved', zh: '已自动保存' },
  'bar.saveFail': { en: 'Save failed:', zh: '保存失败:' },
  'bar.restored': { en: 'Restored last canvas', zh: '已恢复上次画布' },
  'bar.seeded': { en: 'Loaded sample chain (F1 KV draft)', zh: '已载入示例链路(F1 KV 草案生成)' },

  'mobile.title': { en: 'Desktop tool', zh: '桌面端工具' },
  'mobile.desc': { en: 'Sea Flow Canvas is a node editor designed for desktop interactions (drag, connect, zoom). Please open it in a desktop browser.', zh: 'Sea Flow Canvas 是节点编辑器,按桌面交互设计(拖拽、连线、缩放)。请在桌面浏览器打开。' }
};

export function t(key) {
  const entry = DICT[key];
  if (!entry) return key;
  return entry[lang] || entry.en;
}

const STATUS_KEY = { running: 'status.running', done: 'status.done', review: 'status.review', error: 'status.error' };
const STATUS_TIP_KEY = { running: 'statusTip.running', done: 'statusTip.done', review: 'statusTip.review', error: 'statusTip.error' };
export function statusLabel(status, generating) {
  if (generating && status === 'running') return t('status.generating');
  return STATUS_KEY[status] ? t(STATUS_KEY[status]) : '';
}
export function statusTip(status, generating) {
  if (generating && status === 'running') return t('statusTip.generating');
  return STATUS_TIP_KEY[status] ? t(STATUS_TIP_KEY[status]) : '';
}
