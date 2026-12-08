import {VECTORIZE_ID} from '../../shared/vectorize.js';
import {SLIDE_STYLE_ID,SLIDE_STYLE_AUTO_ID} from '../../shared/slide-style.js';
import {SEPARATION_ID, DEFAULT_FOREGROUND} from '../../shared/separation.js';
import {FUSION_ID} from '../../shared/fusion.js';
import { FINAL_POLISH_ID, FINAL_POLISH_PROMPT } from '../../shared/refinement.js';
/* Sea Flow Canvas —— 节点类型注册表(ESM,v0.3)
 *
 * 分层原则:
 *   前台节点库只暴露【能力的集合】——M 功能模块(可编排节点)与 F 产品功能(一键模板);
 *   G/V/K/E 原子能力是底层 AI/工程执行细节,不在画布出现,
 *   仅在编译 alphamate(Alpha Intelligence)工作流草案时被展开为平台节点。
 *
 * 节点数据派生自 ../../sea-capability-data.js(window.SEA_MAP)。 */
import '../../vendor/sea-capability-data.js'; /* Labs：数据文件随画板一同拷入 vendor/ */

const SEA_MAP = (typeof window !== 'undefined' && window.SEA_MAP)
  ? window.SEA_MAP
  : globalThis.SEA_MAP || { groups: [], modules: [], phases: [] };

/* ---------- 端口数据类型 ---------- */
export const PORT_TYPES = {
  palette: { label: '品牌色板', color: '#927340' },
  presentation: { label: '演示文稿', color: '#537b79' },
  slideStyle: { label: 'PPT 样式', color: '#6d5a8c' },
  brief:   { label: 'Brief',   color: '#7c6530' },
  text:    { label: '文本',    color: '#8a7a55' },
  image:   { label: '图像',    color: '#a44c3b' },
  layers:  { label: '图层',    color: '#b06a4d' },
  mask:    { label: '遮罩',    color: '#c08356' },
  regions: { label: '区域',    color: '#386a91' },
  report:  { label: '报告',    color: '#386d58' },
  assets:  { label: '证据/资产', color: '#5a6e46' },
  config:  { label: '配置',    color: '#6b5e85' },
  file:    { label: '文件',    color: '#555' },
  any:     { label: '任意',    color: '#999' }
};

/* ---------- 原子能力(内部层,不出现在节点库) ----------
 * 仅用于 alphamate 草案编译:模块节点被展开为这些平台节点。 */
export const ATOM_DEFS = {
  G1: { alpha: { type: 'tools.image.generation', note: '需选择生图模型,把 brief 写入提示词,refs 作为参考图输入。' } },
  G2: { alpha: { type: 'tools.request.http', note: '分层模型(Qwen-Image-Layered 类)以 HTTP 节点接入,需确认内部端点。' } },
  G3: { alpha: { type: 'tools.image.generation', note: '遮罩编辑需模型支持 inpainting;instruction 写入提示词。' } },
  G4: { alpha: { type: 'tools.image.generation', note: '扩图尺寸来自 spec 配置;需确认模型支持 outpainting。' } },
  V1: { alpha: { type: 'tools.llm', note: '选择视觉模型,要求输出结构化版面与文字。' } },
  V2: { alpha: { type: 'tools.llm', note: '选择视觉模型,输出主体/Logo 位置候选(坐标为线索,需复核)。' } },
  V3: { alpha: { type: 'tools.request.http', note: '分割模型(SAM 类)以 HTTP 节点接入,需确认内部端点。' } },
  V4: { alpha: { type: 'tools.llm', note: '选择视觉模型,输出问题线索与置信说明;结论标记待复核。' } },
  K1: { alpha: { type: 'tools.llm', note: '用结构化输出提取主题/受众/时间/规格等字段。' } },
  K2: { alpha: { type: 'tools.llm', note: '按 BU/语种配置生成文案候选;批量翻译可用 Translator 节点替代。' } },
  K3: { alpha: { type: 'tools.knowledge.retrieval', note: '需指定项目内的知识库(expert)与过滤条件。' } },
  K4: { alpha: { type: 'tools.llm', note: '回答必须引用 evidence 来源;无依据时转人工。' } },
  E1: { alpha: { type: 'tools.code', note: '本地解析逻辑移植为 code 节点;注意 5 秒执行上限。' } },
  E2: { alpha: { type: 'tools.code', note: '约束排版为确定性计算;复杂排版超出 code 节点能力时需拆 HTTP 服务。' } },
  E3: { alpha: { type: 'tools.code', note: 'Token 绑定与规则校验为确定性计算。' } },
  E4: { alpha: { type: 'tools.code', note: '印前检查按输出配置执行;结果保留供应商确认环节。' } }
};

/* ---------- M 功能模块端口(前台可编排节点) ---------- */
const MODULE_PORTS = {
  M1: { in: [{ name: 'brief', type: 'text' }, { name: 'refs', type: 'image', optional: true, multi: true }, {name:'style',type:'config',optional:true}],
        out: [{ name: 'candidates', type: 'image' }] },
  M2: { in: [{ name: 'image', type: 'image' }, { name: 'instruction', type: 'text', optional: true }, {name:'style',type:'config',optional:true}],
        out: [{ name: 'image', type: 'image' }] },
  M3: { in: [{ name: 'file', type: 'file' }],
        out: [{ name: 'assets', type: 'layers' }] },
  M4: { in: [{ name: 'query', type: 'text' }, { name: 'evidence', type: 'assets', optional: true }],
        out: [{ name: 'draft', type: 'text' }] },
  M5: { in: [{ name: 'asset', type: 'image' }, { name: 'config', type: 'config' }],
        out: [{ name: 'variants', type: 'image' }] },
  M6: { in: [{ name: 'image', type: 'image' }, { name: 'config', type: 'config' }],
        out: [{ name: 'materials', type: 'image' }] },
  M7: { in: [{ name: 'file', type: 'file' }, { name: 'config', type: 'config', optional: true }],
        out: [{ name: 'report', type: 'report' }] },
  M8: { in: [{ name: 'target', type: 'any' }, { name: 'config', type: 'config', optional: true }],
        out: [{ name: 'report', type: 'report' }] },
  M9: { in: [{ name: 'query', type: 'text' }],
        out: [{ name: 'answer', type: 'text' }] }
};

/* ---------- 输入 / 输出节点 ---------- */
const IO_DEFS = {
  'prompt.creative': {title:'Prompt 创意',group:'m',kind:'input',summary:'选择通用或 Logo 模式，由 Alpha 整理需求与创意意图，输出交给 M1 的提示词；不是成品 Logo。',ports:{in:[{name:'brief',type:'text',optional:true},{name:'refs',type:'image',optional:true}],out:[{name:'prompt',type:'text'}]},defaultParams:{brief:'',designMode:'general',creativeHistory:[]},param:null,alpha:{type:'start',fieldType:'string'}},
  'io.style': {title:'输入 · 插画风格',group:'io',kind:'input',summary:'内置 Sea 插画规范，根据需求从271个元素中检索 PNG 参考。',ports:{in:[{name:'brief',type:'text',optional:true}],out:[{name:'style',type:'config'}]},defaultParams:{mode:'auto',limit:3,elementIds:[],brief:''},param:null,alpha:{type:'start',fieldType:'string'}},
  'io.character': {
    title: '输入 · 人物参考', group:'io', kind:'input',
    summary:'通过头像单选、多选或随机选人，默认传入原始人物模板，结合上游需求创作新画面。',
    ports:{in:[{name:'brief',type:'text',optional:true}],out:[{name:'image',type:'image'}]},
    defaultParams:{selectionMode:'single',characterIds:['robert'],randomCount:1,referenceMode:'sheet',action:'Stand',view:'Front',brief:''},
    param:null,alpha:{type:'start',fieldType:'array[file]'}
  },
  'io.brief': {
    title: '输入 · Brief 文本', group: 'io', kind: 'input',
    summary: '活动需求原文,作为工作流的起点输入。',
    ports: { in: [], out: [{ name: 'text', type: 'text' }] },
    param: { key: 'text', label: 'Brief 内容', kind: 'textarea', placeholder: '例如:2026 年会主视觉,主题「同行」,中文为主,需要 KV + Banner + EDM…' },
    alpha: { type: 'start', fieldType: 'string' }
  },
  'io.image': {
    title: '输入 · 参考图 / 素材', group: 'io', kind: 'input',
    summary: '上传一张或多张参考图/素材(本地预览;「真实试跑 M1」时上传至 alphamate 平台)。',
    ports: { in: [{name:'image',type:'image',optional:true,multi:true}], out: [{ name: 'image', type: 'image' }] },
    param: { key: 'image', label: '图像文件(可多选)', kind: 'file', accept: 'image/*', multi: true },
    alpha: { type: 'start', fieldType: 'array[file]' }
  },
  'io.config': {
    title: '输入 · 品牌 / 输出配置', group: 'io', kind: 'input',
    summary: 'BU、色板、安全区、目标尺寸等约束配置(JSON)。',
    ports: { in: [], out: [{ name: 'config', type: 'config' }] },
    param: { key: 'config', label: '配置 JSON', kind: 'textarea', placeholder: '{ "bu": "sea", "sizes": ["1920x1080"] }' },
    alpha: { type: 'start', fieldType: 'string' }
  },
  'io.file': {
    title: '输入 · 设计文件', group: 'io', kind: 'input',
    summary: '源文件或待检查文件(本地引用,不上传服务器)。',
    ports: { in: [], out: [{ name: 'file', type: 'file' }] },
    param: { key: 'file', label: '文件', kind: 'file', accept: '*/*' },
    alpha: { type: 'start', fieldType: 'file' }
  },
  'io.output': {
    title: '输出 · 结果', group: 'io', kind: 'output',
    summary: '收集工作流的最终结果并展示。',
    ports: { in: [{ name: 'result', type: 'any' }], out: [] },
    param: null,
    alpha: { type: 'end' }
  }
};

/* ---------- 测试节点(真实执行,免连线) ---------- */
const LAB_DEFS = {
  'io.m1lab': {
    title: '测试 · KV 预览生成', group: 'lab', kind: 'lab', kindLabel: '测试 · 真实执行', component: 'lab',
    summary: '免连线的 M1 真实执行测试节点:节点内直接填 Brief、传多张参考图、调用 alphamate 生成 KV 候选预览。结果标「待复核」。',
    boundary: '调用所选项目的主视觉生成工作流，消耗平台额度;结果是草案,需 Labs 复核。',
    ports: { in: [], out: [{ name: 'candidates', type: 'image' }] },
    param: null,
    alpha: null
  },
  'io.m2lab': {
    title: '测试 · 视觉精修', group: 'lab', kind: 'lab', kindLabel: '测试 · 真实执行', component: 'refine',
    summary: '免连线的 M2 真实执行测试节点:节点内上传底图、填写修改指令(局部修改 / 添加文字 / 删除指定元素),调用 alphamate 输出精修图。结果标「待复核」。',
    boundary: '调用所选项目的图像精修工作流，消耗平台额度;结果是草案,需 Labs 复核,不能直接视为已批准资产。',
    ports: { in: [], out: [{ name: 'image', type: 'image' }] },
    param: null,
    alpha: null
  }
};

/* ---------- 英文标题(i18n;长描述保留中文源数据) ---------- */
export const EN_TITLES = {
  'prompt.creative':'Prompt · Creative Refinement',
  'io.style':'Input · Illustration Style',
  'io.character': 'Input · Character References',
  'io.brief': 'Input · Brief Text',
  'io.image': 'Input · Reference Images',
  'io.config': 'Input · Brand / Output Config',
  'io.file': 'Input · Design File',
  'io.output': 'Output · Result',
  'io.m1lab': 'Test · KV Preview',
  'io.m2lab': 'Test · Visual Refinement',
  M1: 'M1 · Brief to KV Drafts',
  M2: 'M2 · Visual Refinement',
  'design.palette':'Brand · Five-color Palette',
  'design.presentation':'Generate · PPT Full Deck',
  [SLIDE_STYLE_ID]:'PPT · Style Exploration',
  [SLIDE_STYLE_AUTO_ID]:'PPT · Self-defined Styles (compare)',
  'design.rationale':'English Design Rationale',
  [VECTORIZE_ID]: 'Edit · PNG to SVG',
  [SEPARATION_ID]: 'Foreground & Background Separation',
  [FUSION_ID]: 'Foreground & Background Blend',
  [FINAL_POLISH_ID]: 'Final · Detail Enhancement',
  M3: 'M3 · Asset Extraction',
  M4: 'M4 · Spec Composition',
  M5: 'M5 · BU Variants',
  M6: 'M6 · Multi-size Adaptation',
  M7: 'M7 · Prepress & Export',
  M8: 'M8 · Brand Compliance',
  M9: 'M9 · Brand Knowledge',
  F1: 'F1 · KV Draft Generation',
  F2: 'F2 · Material Adaptation',
  F3: 'F3 · Event Asset Library',
  F4: 'F4 · Guideline Generation',
  F5: 'F5 · BU Variant Generation',
  F6: 'F6 · Prepress & Export',
  F7: 'F7 · Event Workflow Orchestration',
  F8: 'F8 · Design Governance',
  F9: 'F9 · Brand Asset Library',
  F10: 'F10 · Brand Checker',
  F11: 'F11 · Brand Q&A'
};

export function defTitle(def, lang) {
  if (!def) return '';
  if (lang === 'en' && EN_TITLES[def.id]) return EN_TITLES[def.id];
  return def.title;
}

/* ---------- 英文文案(i18n;与 EN_TITLES 同层,源数据文件不动) ---------- */
const EN_INFO = {
  'prompt.creative': {summary:'Choose General or Logo mode to refine the brief through Alpha. Outputs a prompt for M1, not a finished logo; each mode remembers its own recent ideas.'},
  'io.style': {summary:'Uses the built-in Sea illustration guidelines to find PNG references among 271 elements based on the brief.'},
  'design.palette': {summary:'Extracts five reference colors from an image, identifies primary and accent colors, and supports manual adjustments.',boundary:'Color extraction is deterministic. Review contrast and apply the full brand guidelines before use.'},
  'design.presentation': {summary:'Uses the selected upstream PPT style to choose among 52 Sea layouts and generate HTML for the full deck. A design review flags pages for revision, and you can compare the first draft.',boundary:'Choose an upstream style generated on this Mac. Only the Sea template structure is used. Review the facts in the HTML output.'},
  'design.rationale': {summary:'Uses the current image and original brief to write an English design rationale for a general audience.',boundary:'Check that the rationale matches the image and its intended purpose.'},
  [SEPARATION_ID]: {summary:'Extracts the subject, people and headline onto a white foreground and reconstructs the background.',boundary:'AI may redraw details. Review the foreground lettering and reconstructed areas.'},
  'io.character': {summary:'Select one or more characters, or draw at random. Pass original character sheets and the connected brief to create a new scene.'},
  [SLIDE_STYLE_ID]:{summary:'Draws 3 random design systems from a 74-style library (awesome-design-md) and applies them, with your references and brief, to 6 key pages of the Sea template; only the cover uses a generated image. Pick one to pass downstream.',boundary:'Fonts are limited to locally installed families; review colour, type and layout before use.'},
  [SLIDE_STYLE_AUTO_ID]:{summary:'Comparison node: the workflow reads your brief and references, proposes 3 styles of its own (drawing on awesome-design-md design languages), writes a DESIGN.md for each and applies it to the same 6 key pages.',boundary:'Fonts are limited to installed families; review before use.'},
  [VECTORIZE_ID]:{summary:'Convert a PNG illustration to an editable SVG with a fixed palette and smooth closed curves.',boundary:'Experimental conversion; inspect faces, fingers and lettering.'},
  [FUSION_ID]: {summary:'Blend a foreground subject naturally into a selected background.',boundary:'AI may redraw fine details. Review the result.'},
  [FINAL_POLISH_ID]: { summary: 'Refine image details and visual quality for final output.', boundary: 'Enhanced results still require human review before delivery.' },
  'io.brief': { summary: 'The original campaign brief — the starting input of the workflow.', paramLabel: 'Brief content' },
  'io.image': { summary: 'Upload one or more reference images / assets (local preview; uploaded to alphamate on "Live Run M1").', paramLabel: 'Image files (multi-select)' },
  'io.config': { summary: 'Constraint config (JSON): BU, palette, safe areas, target sizes.', paramLabel: 'Config JSON' },
  'io.file': { summary: 'Source file or file to check (local reference; stays on this device).', paramLabel: 'File' },
  'io.output': { summary: 'Collects the final result of the workflow for display.' },
  'io.m1lab': {
    summary: 'No wiring needed — a live M1 test node: enter a brief, attach reference images, and generate KV candidates via alphamate right on the node. Results are marked for review.',
    boundary: 'Uses the selected project’s key visual workflow and consumes Alpha quota; results are drafts and must be reviewed by Labs.'
  },
  'io.m2lab': {
    summary: 'No wiring needed — a live M2 test node: upload a base image, describe the edit (local changes / add text / remove elements), and get a refined image via alphamate. Results are marked for review.',
    boundary: 'Uses the selected project’s image refinement workflow and consumes Alpha quota; results are drafts and must be reviewed by Labs — not approved assets.'
  },
  M1: {
    summary: 'Helps Labs Design Team turn Sea HR Team\'s campaign briefs into multiple KV candidates; Labs proposes and converges direction based on HR feedback.',
    boundary: 'Draft count is configured per task; all design production, fixes and review are owned by Labs. The earlier "3–5 days compressed to hours" claim lacked a baseline and was removed.'
  },
  M2: {
    summary: 'Helps Labs Design Team edit and extend chosen directions, completing fixes and refinement based on Sea HR Team feedback.',
    boundary: 'Labs owns all design fixes, review and final creative judgement; generated results are not approved assets.'
  },
  M3: {
    summary: 'Reads real source files first. When only flattened images exist, generative layering or object segmentation may be used, with assets organised by quality-check results.',
    boundary: 'Layered model output yields editable RGBA layers, but does not promise recovery of original fonts, vector paths or design engineering.'
  },
  M4: {
    summary: 'Helps Labs Design Team compose approved rules, structural information and examples into a campaign-specific Guideline.',
    boundary: 'Rules must come from valid official specifications; Guideline fixes, review and output are done by Labs — the model must not invent official specs.'
  },
  M5: {
    summary: 'Calls the approved asset library for the target BU\'s logo, colours, fonts and copy, generating variants per template.',
    boundary: 'The BU set and count come from config, not hard-coded as "four"; logos are never redrawn by image models.'
  },
  M6: {
    summary: 'Re-layouts sizes and text with the layout engine, generates extended backgrounds when needed, and checks information completeness.',
    boundary: 'Automation is limited to defined templates and specs; unsupported aspect ratios go to manual handling.'
  },
  M7: {
    summary: 'Helps Labs Design Team check colours and files against the target output config; final export, review and delivery are done by Labs.',
    boundary: 'Without a confirmed printer config or font licence, only a to-be-confirmed report is produced — never marked "print-ready". Suppliers provide output conditions; this does not replace Labs\' design review and file output responsibility.'
  },
  M8: {
    summary: 'Separates AI visual issue cues from computable rule checks, returning itemised results and review items.',
    boundary: 'Existing capability markers follow project records and are not verified against live services; newly added checks do not imply existing implementations already cover them.'
  },
  M9: {
    summary: 'Combines retrieval, version filtering, permissions and cited generation into a complete brand knowledge service.',
    boundary: 'RAG is a composed service, not a single atomic capability; existing live status follows project records.'
  }
};

const EN_TPL_DESC = {
  F1: 'Turns an event brief into key visual candidates with M1 for the design team to select and review.',
  F2: 'Generates selected-spec materials from an approved KV and templates, checked before delivery.',
  F3: 'Manages layered assets, masks, templates and approved versions, distributed via the engineering foundation.',
  F4: 'Generates Guideline drafts from approved assets and rules; Labs Design Team fixes, reviews and outputs; Sea HR Team verifies application needs.',
  F5: 'Generates and checks brand variants using each BU\'s approved assets and terminology.',
  F6: 'Outputs check reports and deliverables per printer config, keeping the supplier confirmation step.',
  F7: 'Orchestrates Sea HR Team requests and feedback rounds with Labs\' drafting, fixing, review, refinement, adaptation and final output. AI assists Labs — not an unattended auto-designer.',
  F8: 'Manages templates, rule versions, permissions, reviews, quality samples and audit records.',
  F9: 'Search, manage and download brand assets; file storage, versions and permissions rely on the engineering foundation, not the knowledge model.',
  F10: 'Upload materials to get rule results, issue evidence and items for human review.',
  F11: 'Answers questions based on valid specifications with sources shown; questions without evidence go to humans.'
};

const EN_PHASES = {
  p0: 'Brand · Existing', p1: 'Event · Prove Value', p2: 'Event · Scale', p3: 'Event · Platform'
};

const EN_PORT_TYPES = {
  brief: 'Brief', text: 'Text', image: 'Image', layers: 'Layers', mask: 'Mask',
  regions: 'Regions', report: 'Report', presentation: 'Presentation', slideStyle: 'PPT Style', palette: 'Palette', assets: 'Evidence/Assets', config: 'Config', file: 'File', any: 'Any'
};

export function defSummary(def, lang) {
  if (lang === 'en' && EN_INFO[def.id] && EN_INFO[def.id].summary) return EN_INFO[def.id].summary;
  return def.summary || '';
}
export function defBoundary(def, lang) {
  if (lang === 'en' && EN_INFO[def.id] && EN_INFO[def.id].boundary) return EN_INFO[def.id].boundary;
  return def.boundary || '';
}
export function defParamLabel(def, lang) {
  if (lang === 'en' && EN_INFO[def.id] && EN_INFO[def.id].paramLabel) return EN_INFO[def.id].paramLabel;
  return def.param ? def.param.label : '';
}
export function tplDesc(tpl, lang) {
  if (lang === 'en' && EN_TPL_DESC[tpl.id]) return EN_TPL_DESC[tpl.id];
  return tpl.description || '';
}
export function phaseTitle(phaseId, zhTitle, lang) {
  if (lang === 'en' && EN_PHASES[phaseId]) return EN_PHASES[phaseId];
  return zhTitle;
}
export function portTypeLabel(type, lang) {
  if (lang === 'en' && EN_PORT_TYPES[type]) return EN_PORT_TYPES[type];
  const pt = PORT_TYPES[type];
  return pt ? pt.label : type;
}

const ZH_PORT_NAMES = {
  brief:'需求', refs:'参考图', text:'文本', prompt:'提示词', candidates:'候选图', style:'风格',
  image:'图像', instruction:'修改指令', result:'结果', description:'设计说明', file:'文件', config:'配置',
  palette:'色板', foreground:'前景图', background:'背景图', presentation:'演示文稿', attachments:'附件',
  logo:'品牌标识', report:'报告', materials:'物料', query:'问题', draft:'草案', assets:'素材',
  evidence:'证据', asset:'素材', variants:'变体', target:'待检查内容', answer:'答案'
};
const EN_PORT_LABELS = {
  refs:'References', brief:'Brief', candidates:'Candidates', input:'Input',
  instruction:'Instructions', attachments:'Attachments', logo:'Logo'
};
export function portNameLabel(port, lang) {
  if (lang === 'zh') return port.label || ZH_PORT_NAMES[port.name] || port.name;
  return EN_PORT_LABELS[port.name] || (port.name[0]?.toUpperCase() || '') + port.name.slice(1);
}
const EN_KIND_LABELS = {
  'design.palette': 'Local · Color extraction',
  'design.presentation': 'Alpha · Full deck',
  [SLIDE_STYLE_ID]: 'Alpha · Key slide styles',
  [SLIDE_STYLE_AUTO_ID]: 'Alpha · Three original styles'
};
export function defKindLabel(def, lang) {
  if (lang === 'en' && EN_KIND_LABELS[def.id]) return EN_KIND_LABELS[def.id];
  if (lang !== 'en') return def.kindLabel || def.kind;
  if (def.kind === 'module') return def.execKind === 'ai' ? 'Module · AI (review)' : 'Module · deterministic';
  if (def.kind === 'input') return 'Input';
  if (def.kind === 'output') return 'Output';
  if (def.kind === 'lab') return 'Live test';
  return def.kindLabel || def.kind;
}

const LOCAL_NODES = new Set(['io.brief', 'io.image', 'io.output', 'design.palette']);
const WORKFLOW_ROLES = {
  M1: 'generate', 'io.m1lab': 'generate',
  M2: 'refine', 'io.m2lab': 'refine', [FINAL_POLISH_ID]: 'refine',
  'prompt.creative': 'creative', 'io.style': 'style', 'io.character': 'illustration',
  'design.rationale': 'rationale', [FUSION_ID]: 'fusion', [SEPARATION_ID]: 'separation',
  [VECTORIZE_ID]: 'vectorize', [SLIDE_STYLE_ID]: 'slideStyle', [SLIDE_STYLE_AUTO_ID]: 'slideStyleAuto',
  'design.presentation': 'deck'
};

/* Labs（T38）：节点属性栏显示执行方。 */
export function nodeExecutor(id) {
  if (Object.hasOwn(WORKFLOW_ROLES, id)) return 'alpha';
  if (LOCAL_NODES.has(id)) return 'local';
  return null;
}
export function isNodeAvailable(id, workflows) {
  if (LOCAL_NODES.has(id)) return true;
  const role = Object.hasOwn(WORKFLOW_ROLES, id) ? WORKFLOW_ROLES[id] : null;
  if (!role) return false;
  // The server supplies project-specific associations when it is reachable.
  if (!workflows) return true;
  const workflowId = workflows[role] ?? (['generate', 'refine'].includes(role) ? workflows.canvas : null);
  return /^\d+$/.test(String(workflowId || ''));
}

/* ---------- 组装注册表 ---------- */
function atomKindMap() {
  const map = {};
  SEA_MAP.groups.forEach(group => {
    const kind = group.type.indexOf('工程') === 0 ? 'deterministic' : 'ai';
    group.items.forEach(item => { map[item.id] = kind; });
  });
  return map;
}

let _registry = null;
let _templates = null;

function buildRegistry() {
  const atomKind = atomKindMap();
  const defs = {};

  Object.keys(IO_DEFS).forEach(id => { defs[id] = Object.assign({ id }, IO_DEFS[id]); });
  Object.keys(LAB_DEFS).forEach(id => { defs[id] = Object.assign({ id, color: '#386a91' }, LAB_DEFS[id]); });

  /* 原子能力仅登记为内部定义(编译期使用),不进节点库 */
  SEA_MAP.groups.forEach(group => {
    group.items.forEach(item => {
      const extra = ATOM_DEFS[item.id] || { alpha: null };
      defs[item.id] = {
        id: item.id,
        title: item.id + ' · ' + item.title,
        group: group.id,
        internal: true,
        kind: atomKind[item.id] || 'ai',
        summary: item.summary,
        boundary: item.boundary,
        alpha: extra.alpha
      };
    });
  });

  /* M 功能模块:前台可编排节点 */
  SEA_MAP.modules.forEach(mod => {
    const ports = MODULE_PORTS[mod.id] || { in: [{ name: 'in', type: 'any', optional: true }], out: [{ name: 'out', type: 'any' }] };
    const hasAI = mod.from.some(a => atomKind[a] !== 'deterministic');
    defs[mod.id] = {
      id: mod.id,
      title: mod.id + ' · ' + mod.title,
      sub: mod.sub,
      group: 'm',
      groupTitle: '功能模块',
      color: '#4a4640',
      kind: 'module',
      execKind: hasAI ? 'ai' : 'deterministic',
      kindLabel: hasAI ? '模块 · 含 AI(需复核)' : '模块 · 确定性',
      summary: mod.description,
      boundary: mod.boundary,
      atoms: mod.from.slice(),
      ports,
      alpha: null /* 编译期展开为原子子图 */
    };
  });

  defs['design.palette'] = {...defs.M2,id:'design.palette',title:'品牌 · 五色色板',color:'#927340',kindLabel:'本地 · 图像取色',summary:'从图像提取五个参考色，区分主色与辅助色，可手动调整。',boundary:'确定性像素取色，不是完整品牌规范；使用前复核对比度。',atoms:[],ports:{in:[{name:'image',label:'取色图片',type:'image'}],out:[{name:'palette',label:'五色色板',type:'palette'}]},defaultParams:{image:null}};
  defs['design.presentation'] = {...defs.M2,id:'design.presentation',title:'生成 · PPT 演示文稿',color:'#537b79',kindLabel:'Alpha · 整套幻灯片',summary:'接上游 PPT 样式节点选用的风格，按目标页数从 Sea 模版 52 个版式中逐页挑选，写大纲后并行生成每页 HTML；再由设计总监按画术 huashu-design 与 frontend-design 准则审查整套，只重写被标出的页面，输出整套演示（可对比初稿）。',boundary:'风格来自上游样式节点（同一台电脑上已生成并选用）；版式只取 Sea 模版的结构，不带 Sea 视觉。输出 HTML，事实仍需复核。',atoms:[],ports:{in:[{name:'brief',label:'演示内容',type:'text',optional:true},{name:'style',label:'PPT 样式',type:'slideStyle'},{name:'logo',label:'品牌 Logo',type:'image',optional:true},{name:'attachments',label:'图片附件',type:'image',optional:true,multi:true}],out:[{name:'presentation',label:'整套演示',type:'presentation'}]},defaultParams:{brief:'',pageCount:10}};
  defs[SLIDE_STYLE_ID] = {...defs.M2,id:SLIDE_STYLE_ID,title:'PPT · 样式探索',color:'#6d5a8c',kindLabel:'Alpha · 关键页样式',summary:'每次从 74 个设计系统风格库（awesome-design-md）随机抽 3 个，结合参考图与文字迁移到 Sea 模版的 6 个关键页；只有封面生图。选用一个传给下游。',boundary:'字体限于本机字体；只借鉴设计语言，不使用原品牌名称与标识。需人工复核。',atoms:['V1','K2'],ports:{in:[{name:'brief',label:'风格描述',type:'text',optional:true},{name:'refs',label:'参考图',type:'image',optional:true,multi:true},{name:'palette',label:'品牌色板',type:'palette',optional:true}],out:[{name:'style',label:'选用的样式',type:'slideStyle'}]},defaultParams:{brief:''}};
  defs[SLIDE_STYLE_AUTO_ID] = {...defs[SLIDE_STYLE_ID],id:SLIDE_STYLE_AUTO_ID,title:'PPT · 风格自拟（对比）',color:'#3f6f8c',kindLabel:'Alpha · 自拟 3 个风格',summary:'对比调试用：不预选风格，由工作流理解提示词与参考图后自己构思 3 个风格（可借鉴 awesome-design-md 的设计语言），各写一份 DESIGN.md，再迁移到同样的 6 个关键页。',boundary:'字体限于本机字体；需人工复核。'};
  defs['design.rationale'] = {...defs.M2,id:'design.rationale',title:'英文设计说明',summary:'结合当前画面与首次创作需求，生成面向非专业读者的英文说明。',boundary:'请复核说明是否符合画面与真实用途。',atoms:['V1'],ports:{in:[{name:'image',type:'image'}],out:[{name:'description',type:'text'}]},defaultParams:{context:'',image:null}};
  defs[VECTORIZE_ID] = {...defs.M2,id:VECTORIZE_ID,title:'编辑 · PNG 转 SVG',color:'#537b79',summary:'固定主色、闭合色块、修正曲线，输出可编辑 SVG。',boundary:'试验版；五官、手指与文字需放大复核。',atoms:['V1','E1'],ports:{in:[{name:'image',label:'PNG 原图',type:'image'}],out:[{name:'image',label:'矢量结果',type:'image'}]},defaultParams:{image:null}};
  defs[SEPARATION_ID] = {...defs.M2,id:SEPARATION_ID,title:'前景背景分离',color:'#537b79',summary:'将主体、人物、标题文字提取为纯白底前景图，并补全背景。',boundary:'AI 可能重绘细节，前景文字与背景补全需复核。',atoms:['G1'],ports:{in:[{name:'image',label:'原图',type:'image'}],out:[{name:'foreground',label:'前景图',type:'image'},{name:'background',label:'补全背景',type:'image'}]},defaultParams:{image:null,subjects:DEFAULT_FOREGROUND}};
  defs[FUSION_ID] = {
    ...defs.M2, id:FUSION_ID, title:'前景背景融合', color:'#537b79',
    summary:'选择背景图与前景图，自然协调比例、光影与边缘，生成一张融合图。',
    boundary:'AI 融合会重绘局部细节，输出需复核。', atoms:['G1'],
    ports:{in:[{name:'background',label:'背景图',type:'image'},{name:'foreground',label:'前景图',type:'image'}],out:[{name:'image',type:'image'}]},
    defaultParams:{instruction:'',background:null,foreground:null}
  };
  defs[FINAL_POLISH_ID] = {
    ...defs.M2, id: FINAL_POLISH_ID, title: '终稿 · 细节强化', color: '#927340',
    summary: '优化已生成图像的细节与质感，完成输出前的最后打磨。',
    boundary: '强化后仍需人工复核，不等同于已批准的交付资产。',
    ports: { in: [{ name: 'image', type: 'image' }, {name:'style',type:'config',optional:true}], out: [{ name: 'image', type: 'image' }] },
    defaultParams: { instruction: FINAL_POLISH_PROMPT }
  };
  return defs;
}

function buildTemplates() {
  const templates = [];
  SEA_MAP.phases.forEach(phase => {
    phase.items.forEach(f => {
      templates.push({
        id: f.id,
        title: f.id + ' · ' + f.title,
        phase: phase.title + ' ' + phase.sub,
        phaseId: phase.id,
        built: phase.id === 'p0',
        description: f.id === 'F1' ? '将活动需求交给 M1 生成主视觉候选，由设计团队选用和复核。' : f.description,
        modules: f.id === 'F1' ? ['M1'] : f.from.slice()
      });
    });
  });
  return templates;
}

export function getDef(id) {
  if (!_registry) _registry = buildRegistry();
  return Object.hasOwn(_registry, id) ? _registry[id] : null;
}

export function allDefs() {
  if (!_registry) _registry = buildRegistry();
  return _registry;
}

/* 前台节点库:输入/输出 + M 模块;原子能力(internal)不暴露 */
export function palette() {
  const reg = allDefs();
  const groups = [
    { id: 'io', title: '输入 / 输出', items: [] },
    { id: 'm', title: 'M · 功能模块', items: [] },
    { id: 'lab', title: '测试(真实执行)', items: [] }
  ];
  Object.keys(reg).forEach(id => {
    const def = reg[id];
    if (def.internal) return;
    const g = groups.find(x => x.id === def.group);
    if (g) g.items.push(def);
  });
  return groups;
}

export function productTemplates() {
  if (!_templates) _templates = buildTemplates();
  return _templates;
}

/* 端口类型兼容:同类型,或任一端为 any */
export function compatible(outType, inType) {
  return outType === inType || outType === 'any' || inType === 'any';
}
