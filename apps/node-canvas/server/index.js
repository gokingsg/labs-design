import {accessDefaults} from '../shared/alpha-access.js';
import {createAlphaSession} from './alpha-session.js';
import {readWorkflowStream} from './workflow-stream.js';
import {createPresentationService} from './presentation.js';
import {createDeckService} from './deck.js';
import {createQualityPresentationService} from './presentation-quality.js';
import {createPresentationRenderBroker} from './presentation-render.js';
import {createPresentationArchive} from './presentation-archive.js';
import {createVectorizeService} from './vectorize.js';
import {createSlideStyleService} from './slide-style.js';
import {createSeparationService} from './separation.js';
import {createRationaleService} from './rationale.js';
import {originSnapshot,inheritProvenance,createProvenanceResolver,provenanceMode} from '../shared/provenance.js';
import {createFusionService} from './fusion.js';
import {createProjectRouter} from './projects.js';
import {createCreativeService} from './creative.js';
import {createAlphaPublishService} from './alpha-publish.js';
/* Sea Flow Canvas —— alphamate 后台代理(ESM,无第三方依赖,Node ≥ 20)
 *
 * 职责:
 *   1. 持有 alphamate Bearer Token(server/.env),不把密钥暴露给前端;
 *   2. POST /api/m1/run  —— 收 { brief, count, images:[dataURL] },
 *      逐张上传到 alphamate,调用 workflow run/dev,返回结构化结果;
 *   3. GET  /api/file/:id —— 代理下载 alphamate 生成的文件(候选 KV 图);
 *   4. GET  /api/health   —— 配置与连通性检查。
 *
 * 运行:npm run server(或 node server/index.js)
 * 配置:复制 server/.env.example 为 server/.env 并填入 ALPHA_TOKEN。 */
import http from 'node:http';
import { createWorkflowService } from './workflows.js';
import { createIllustrationLibrary } from './illustrations.js';
import { createStyleLibrary } from './styles.js';
import { readFileSync, existsSync, mkdirSync, writeFileSync, readdirSync, mkdtempSync, rmSync } from 'node:fs';
import { execFile } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { dirname, join, extname } from 'node:path';
import { homedir, tmpdir } from 'node:os';

const HERE = dirname(fileURLToPath(import.meta.url));
/* 历史目录:默认仓库内 output/history;打包版(.app 只读)由 Electron 壳通过
 * SEA_HISTORY_DIR 指到 ~/Library/Application Support/Sea Flow Canvas/history */
const HISTORY_DIR = process.env.SEA_HISTORY_DIR
  ? join(process.env.SEA_HISTORY_DIR)
  : join(HERE, '..', 'output', 'history');

/* ---------- 配置 ---------- */
const desktop = process.env.SEA_CANVAS_DESKTOP === '1' ? await new Promise((resolve, reject) => {
  const timeout = setTimeout(() => reject(new Error('Missing desktop configuration')), 6000);
  process.once('message', message => {
    clearTimeout(timeout);
    if (message?.type !== 'alpha-access:bootstrap' || !/^[a-f0-9]{64}$/.test(message.key)) {
      reject(new Error('Invalid desktop configuration'));
      return;
    }
    resolve(message);
  });
}) : null;

function loadEnv() {
  const example = join(HERE, '.env.example');
  const defaults = existsSync(example) ? accessDefaults(readFileSync(example, 'utf8')) : {};
  const fileEnv = {};
  const config = process.env.SEA_CANVAS_ENV_FILE || join(HERE, '.env');
  if (!desktop && existsSync(config)) {
    for (const line of readFileSync(config, 'utf8').split('\n')) {
      const match = /^\s*([A-Z0-9_]+)\s*=\s*(.*?)\s*$/.exec(line);
      if (match) fileEnv[match[1]] = match[2].replace(/^["']|["']$/g, '');
    }
  }
  const env = desktop ? {...defaults,...desktop.configuration} : {...defaults,...fileEnv,...process.env};
  return {
    env,
    presentationToken: env.ALPHA_PRESENTATION_TOKEN || '',
    rationaleWorkflowId: env.ALPHA_RATIONALE_WORKFLOW_ID || '',
    rationaleToken: env.ALPHA_RATIONALE_TOKEN || '',
    vectorizeWorkflowId: env.ALPHA_VECTORIZE_WORKFLOW_ID || '',
    vectorizeToken: env.ALPHA_VECTORIZE_TOKEN || '',
    slideStyleWorkflowId: env.ALPHA_SLIDE_STYLE_WORKFLOW_ID || '',
    slideStyleToken: env.ALPHA_SLIDE_STYLE_TOKEN || '',
    slideStyleAutoWorkflowId: env.ALPHA_SLIDE_STYLE_AUTO_WORKFLOW_ID || '',
    slideStyleAutoToken: env.ALPHA_SLIDE_STYLE_AUTO_TOKEN || '',
    deckWorkflowId: env.ALPHA_DECK_WORKFLOW_ID || '',
    deckToken: env.ALPHA_DECK_TOKEN || '',
    separationWorkflowId: env.ALPHA_SEPARATION_WORKFLOW_ID || '',
    separationToken: env.ALPHA_SEPARATION_TOKEN || '',
    fusionWorkflowId: env.ALPHA_FUSION_WORKFLOW_ID || '',
    fusionToken: env.ALPHA_FUSION_TOKEN || '',
    creativeToken: env.ALPHA_CREATIVE_TOKEN || '',
    creativeWorkflowId: env.ALPHA_CREATIVE_WORKFLOW_ID || '28174',
    styleToken: env.ALPHA_STYLE_TOKEN || '',
    styleWorkflowId: env.ALPHA_STYLE_WORKFLOW_ID || '28122',
    illustrationToken: env.ALPHA_ILLUSTRATION_TOKEN || '',
    illustrationWorkflowId: env.ALPHA_ILLUSTRATION_WORKFLOW_ID || '28049',
    canvasToken: env.ALPHA_CANVAS_TOKEN || '',
    canvasWorkflowId: env.ALPHA_CANVAS_WORKFLOW_ID || '',
    token: env.ALPHA_TOKEN || '',
    workflowId: env.ALPHA_WORKFLOW_ID || '27565',
    /* M2 视觉精修(workflow 27944):token 按 workflow 隔离,需单独创建 */
    tokenM2: env.ALPHA_TOKEN_M2 || '',
    workflow2Id: env.ALPHA_WORKFLOW2_ID || '27944',
    base: (env.ALPHA_BASE || 'https://ai.insea.io').replace(/\/$/, ''),
    port: desktop ? 0 : Number(env.PORT || 4598)
  };
}
const BASE_CONF=loadEnv();
const alphaAccount = desktop ? createAlphaSession({
  onExpired:revision=>process.send?.({type:'alpha-login:expired',revision})
}) : null;
if (alphaAccount) {
  alphaAccount.update(desktop.alphaAccount);
  process.on('message',message=>{
    if (message?.type === 'alpha-login:update') alphaAccount.update(message);
  });
}
const projects=createProjectRouter({defaultConfig:BASE_CONF,env:BASE_CONF.env,userAccess:alphaAccount});
const CONF=projects.config;
const prepareAlphaPublish=createAlphaPublishService({getProject:()=>{
 const p=projects.current();
 return {id:p.projectId,name:p.name,workflows:Object.fromEntries(['creative','slideStyle','slideStyleAuto','deck'].map(role=>[role,projects.role(role).workflowId]))};
}});
const isUnified=()=>!!CONF.canvasWorkflowId;
const GENERATE=projects.role('generate'),REFINE=projects.role('refine'),ILLUSTRATION=projects.role('illustration');
const STYLE=projects.role('style'),CREATIVE=projects.role('creative');
const illustrations = createIllustrationLibrary({
  async callWorkflow(input) {
    if (!ILLUSTRATION.token) throw new Error('人物参考服务尚未配置，请更新后台配置。');
    const response=await alphaFetch('/api/workflows/'+ILLUSTRATION.workflowId+'/run', {
      method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(input)
    },ILLUSTRATION.token);
    const json=await response.json();const data=json.data||json;
    if(!response.ok||data.status!=='succeeded')throw new Error('人物参考选择失败：'+(data.error?.message||json.error?.message||response.status));
    return {workflowId:ILLUSTRATION.workflowId,outputs:data.outputs,elapsedMs:data.elapsed_time_ms,requestId:data.request_id};
  }
});
const styles=createStyleLibrary({async callWorkflow(input){
 if(!STYLE.token)throw new Error('风格检索服务尚未配置，请重新打开新版应用。');
 const response=await alphaFetch('/api/workflows/'+STYLE.workflowId+'/run',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(input)},STYLE.token);
 const json=await response.json(),data=json.data||json;
 if(!response.ok||data.status!=='succeeded')throw new Error('元素检索失败：'+(data.error?.message||json.error?.message||response.status));
 return {outputs:data.outputs};
}});
const creative=createCreativeService({async callWorkflow(input){
 if(!CREATIVE.token)throw Error('创意服务尚未配置，请重新打开新版应用。');
 const {images=[],sources=[],...params}=input,refs=[];
 const credential={token:CREATIVE.token,workflowId:CREATIVE.workflowId};
 for(const [i,img] of images.entries())refs.push(await uploadImage(dataUrlToBlob(img,i),credential));
 for(const source of sources)refs.push(await uploadImage(await sourceBytes(source),credential));
 const response=await alphaFetch('/api/workflows/'+CREATIVE.workflowId+'/run',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({...params,...(refs.length?{refs}:{})})},CREATIVE.token);
 const json=await response.json(),data=json.data||json;
 if(!response.ok||data.status!=='succeeded')throw Error('创意探索失败：'+(data.error?.message||json.error?.message||response.status));
 return {outputs:data.outputs,elapsedMs:data.elapsed_time_ms};
}});
// Existing canvas/history assets can come from development or the desktop archive.
const HISTORY_ROOTS = [...new Set([HISTORY_DIR, join(HERE, '..', 'output', 'history'), join(homedir(), 'Library', 'Application Support', 'Sea Flow Canvas', 'history')])];
function historyFile(runId, file) {
  if (!/^[A-Za-z0-9_-]+$/.test(runId || '') || !/^[A-Za-z0-9][A-Za-z0-9_.-]*$/.test(file || '')) return null;
  for (const root of HISTORY_ROOTS) {
    const path = join(root, runId, file);
    if (existsSync(path)) return path;
  }
  return null;
}
function sourceFromPayload(payload) {
  const source = payload.source;
  if (!source || typeof source !== 'object') return null;
  return { assetId: String(source.assetId || ''), fileId: String(source.fileId || ''), workflowId: String(source.workflowId || ''), historyId: String(source.historyId || ''), file: String(source.file || ''), ...(source.provenance ? {provenance:source.provenance} : {}) };
}
async function sourceBytes(source) {
  if (source.assetId) return illustrations.bytes(source.assetId);
  const path = historyFile(source.historyId, source.file);
  if (path) return { buf: readFileSync(path), mime: mimeForPath(path), name: source.file };
  if (!/^[A-Za-z0-9_-]+$/.test(source.fileId)) throw new Error('底图缺少有效的文件引用，请重新生成或上传底图。');
  const ownerToken=projects.tokenForWorkflow(source.workflowId);
  if(source.workflowId&&!ownerToken)throw new Error('素材所属工作流尚未配置，请重新上传图片。');
  const creds=ownerToken?[ownerToken]:[GENERATE.token,CONF.token,CONF.tokenM2];
  for (const token of [...new Set(creds.filter(Boolean))]) {
    const r = await alphaFetch('/api/files?id=' + encodeURIComponent(source.fileId), {}, token);
    if (r.ok) return { buf: Buffer.from(await r.arrayBuffer()), mime: r.headers.get('content-type') || 'image/png', name: 'source.png' };
  }
  throw new Error('底图的平台文件已不可用，且未找到本地存档，请重新生成或上传底图。');
}
function mimeForPath(path) {
  return ({ '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.webp': 'image/webp' })[extname(path).toLowerCase()] || 'application/octet-stream';
}

/* ---------- 工具 ---------- */
function cors(req, res) {
  if (desktop) return;
  const origin = req.headers.origin || '';
  if (/^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin)) {
    res.setHeader('Access-Control-Allow-Origin', origin);
    res.setHeader('Vary', 'Origin');
  }
  res.setHeader('Access-Control-Allow-Methods', 'GET,POST,OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, X-Sea-Project');
}

function send(res, code, obj) {
  const body = JSON.stringify({projectId:projects.current().projectId,...obj});
  res.writeHead(code, { 'Content-Type': 'application/json; charset=utf-8' });
  res.end(body);
}

function readBody(req, limit = 60 * 1024 * 1024) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    req.on('data', c => {
      size += c.length;
      if (size > limit) { reject(new Error('请求体过大')); req.destroy(); return; }
      chunks.push(c);
    });
    req.on('end', () => resolve(Buffer.concat(chunks)));
    req.on('error', reject);
  });
}

function dataUrlToBlob(dataUrl, idx) {
  const m = String(dataUrl).match(/^data:([^;,]+)?(;base64)?,(.*)$/s);
  if (!m) throw new Error('第 ' + (idx + 1) + ' 张图片不是有效的 data URL');
  const mime = m[1] || 'image/png';
  const buf = m[2] ? Buffer.from(m[3], 'base64') : Buffer.from(decodeURIComponent(m[3]), 'utf8');
  const ext = (mime.split('/')[1] || 'png').replace('jpeg', 'jpg');
  return { buf, mime, name: 'ref-' + (idx + 1) + '.' + ext };
}

async function checkAlphaToken(token, workflowId) {
  if (!token) return 'missing';
  try {
    const settings = {redirect:'error', signal:AbortSignal.timeout(10000)};
    // An empty multipart request is rejected after checking the workflow-scoped token.
    // It uploads no data and cannot start a workflow.
    const response = workflowId
      ? await alphaFetch('/api/workflows/'+encodeURIComponent(workflowId)+'/upload', {
          ...settings, method:'POST', body:new FormData()
        }, token)
      : await alphaFetch('/api/files?id=__sea_canvas_access_check__', settings, token);
    const body = await response.json().catch(() => ({}));
    const code = body.error?.code;
    if (workflowId ? response.status === 400 && code === 'BAD_MULTIPART_REQUEST'
      : response.status === 404 && code === 'FILE_EXPIRED') return 'accepted';
    if (response.status === 401 || response.status === 403) return 'denied';
    return 'unreachable';
  } catch {
    return 'unreachable';
  }
}

async function alphaFetch(path, init = {}, token) {
  const credential = token || GENERATE.token;
  if (credential?.kind === 'alphaAccount') return alphaAccount.fetchFor(path,init,credential);
  return fetch(CONF.base + path, {
    ...init,
    headers: { Authorization: 'Bearer ' + (credential || ''), ...(init.headers || {}) }
  });
}

/* ---------- alphamate 调用 ---------- */
async function uploadImage(img, cred = {}) {
  const token = cred.token || GENERATE.token;
  const workflowId = cred.workflowId || GENERATE.workflowId;
  const form = new FormData();
  form.append('file', new Blob([img.buf], { type: img.mime }), img.name);
  const res = await alphaFetch('/api/workflows/' + workflowId + '/upload', { method: 'POST', body: form }, token);
  if (!res.ok) throw new Error('图片上传失败 HTTP ' + res.status + ': ' + (await res.text()).slice(0, 200));
  const data = await res.json();
  const fileId = data.data?.file_id || data.file_id;
  if (!fileId) throw new Error('上传响应缺少 file_id');
  return fileId;
}

async function runWorkflow({ brief, count, refs }) {
  const body = isUnified() ? { mode: 'generate', brief } : { brief };
  if (count) body.count = count;
  if (refs && refs.length) body.refs = refs;
  const res = await alphaFetch('/api/workflows/' + GENERATE.workflowId + '/run', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body)
  });
  const text = await res.text();
  let json;
  try { json = JSON.parse(text); } catch { throw new Error('workflow 响应非 JSON: ' + text.slice(0, 200)); }
  if (!res.ok) throw new Error('workflow 执行失败 HTTP ' + res.status + ': ' + (json.error ? [json.error.code, json.error.message].filter(Boolean).join(': ') : text.slice(0, 200)));
  const data = json.data || json;
  if (data.status && data.status !== 'succeeded') {
    throw new Error('workflow 状态 ' + data.status + (data.error ? ': ' + [data.error.code, data.error.message].filter(Boolean).join(': ') : ''));
  }
  const o = data.outputs || {};
  const candidates = [];
  for (const key of ['cand_1', 'cand_2', 'cand_3']) {
    for (const f of o[key] || []) {
      if (f && f.id) candidates.push({ id: f.id, mime: f.mime_type, name: f.file_name, size: f.size, firstPrompt:o['prompt_'+key.slice(-1)]||'' });
    }
  }
  return {
    workflowId: GENERATE.workflowId,
    plan: o.plan || '',
    titles: o.titles || [],
    candidates,
    elapsedMs: data.elapsed_time_ms,
    usage: data.usage || null,
    requestId: data.request_id || null
  };
}

/* M2 视觉精修(workflow 27944):原图 + 修改指令 → 精修图 + 编辑提示词 */
async function runWorkflowM2({ instruction, imageRef, characterRequest, styleContext, styleRefs=[] }) {
  const res = await alphaFetch('/api/workflows/' + REFINE.workflowId + '/run', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(characterRequest || { ...(isUnified() ? { mode: 'refine' } : {}), image: imageRef, instruction, ...(styleContext?{refs:styleRefs,character_context:JSON.stringify({style:styleContext,referenceRole:'The image input is the original to enhance. Additional refs are style examples only; preserve the original layout, identities, object count and text. Do not insert reference objects.'})}:{}) })
  }, REFINE.token);
  const text = await res.text();
  let json;
  try { json = JSON.parse(text); } catch { throw new Error('M2 workflow 响应非 JSON: ' + text.slice(0, 200)); }
  if (!res.ok) throw new Error('M2 workflow 执行失败 HTTP ' + res.status + ': ' + (json.error ? [json.error.code, json.error.message].filter(Boolean).join(': ') : text.slice(0, 200)));
  const data = json.data || json;
  if (data.status && data.status !== 'succeeded') {
    throw new Error('M2 workflow 状态 ' + data.status + (data.error ? ': ' + [data.error.code, data.error.message].filter(Boolean).join(': ') : ''));
  }
  const o = data.outputs || {};
  const candidates = [];
  for (const f of o.image || []) {
    if (f && f.id) candidates.push({ id: f.id, mime: f.mime_type, name: f.file_name, size: f.size });
  }
  return {
    workflowId: REFINE.workflowId,
    prompt: o.prompt || '',
    candidates,
    elapsedMs: data.elapsed_time_ms,
    usage: data.usage || null,
    requestId: data.request_id || null
  };
}

/* ---------- 历史存档 ----------
 * alphamate 文件有时效(expired_at ≈ 24h),每次真实生成的结果落盘到
 * output/history/<runId>/,保证历史记录长期可查。 */
function mimeExt(mime) {
  const ext = (String(mime || 'image/png').split('/')[1] || 'png').replace('jpeg', 'jpg');
  return '.' + ext.replace(/[^a-z0-9]/g, '');
}

async function downloadTo(fileId, dest, token) {
  const r = await alphaFetch('/api/files?id=' + fileId, {}, token);
  if (!r.ok) throw new Error('下载候选图失败 HTTP ' + r.status);
  writeFileSync(dest, Buffer.from(await r.arrayBuffer()));
}

async function archiveRun({ brief, count, refImages, result, style }) {
  const stamp = new Date().toISOString().replace(/[:.]/g, '-').slice(0, 19);
  const runId = stamp + '-' + Math.random().toString(36).slice(2, 6);
  const dir = join(HISTORY_DIR, runId);
  mkdirSync(dir, { recursive: true });

  const candidates = [];
  for (let i = 0; i < result.candidates.length; i++) {
    const c = result.candidates[i];
    const fname = 'cand-' + (i + 1) + mimeExt(c.mime);
    await downloadTo(c.id, join(dir, fname));
    candidates.push({ id: c.id, file: fname, mime: c.mime, size: c.size, provenance:c.provenance, firstPrompt:c.firstPrompt, title: (result.titles || [])[i] || ('候选 ' + (i + 1)) });
  }
  const refs = [];
  for (let i = 0; i < (refImages || []).length; i++) {
    try {
      const img = dataUrlToBlob(refImages[i], i);
      const fname = 'ref-' + (i + 1) + mimeExt(img.mime);
      writeFileSync(join(dir, fname), img.buf);
      refs.push({ file: fname, mime: img.mime });
    } catch { /* 参考图存档失败不阻断 */ }
  }

  const meta = {
    id: runId, at: new Date().toISOString(), projectId:projects.current().projectId, workflowId: result.workflowId, brief, count, style,
    plan: result.plan, titles: result.titles,
    candidates, refs,
    elapsedMs: result.elapsedMs, usage: result.usage, requestId: result.requestId
  };
  writeFileSync(join(dir, 'meta.json'), JSON.stringify(meta, null, 2));
  return meta;
}

/* M2 精修存档:kind 'm2';brief 字段复用存修改指令,refs[0] 为底图,candidates 为精修结果 */
async function archiveRunM2({ instruction, sourceDataUrl, source, result, characterRequest, illustrationIds=[], style=null }) {
  const stamp = new Date().toISOString().replace(/[:.]/g, '-').slice(0, 19);
  const runId = stamp + '-' + Math.random().toString(36).slice(2, 6);
  const dir = join(HISTORY_DIR, runId);
  mkdirSync(dir, { recursive: true });

  const titles = [characterRequest?'参考创作结果':'精修结果'];
  const candidates = [];
  for (let i = 0; i < result.candidates.length; i++) {
    const c = result.candidates[i];
    const fname = 'cand-' + (i + 1) + mimeExt(c.mime);
    await downloadTo(c.id, join(dir, fname), REFINE.token);
    candidates.push({ id: c.id, file: fname, mime: c.mime, size: c.size, provenance:c.provenance, firstPrompt:c.firstPrompt, title: titles[i] || ('精修 ' + (i + 1)) });
  }
  const refs = [];
  try {
    const img = sourceDataUrl ? dataUrlToBlob(sourceDataUrl, 0) : await sourceBytes(source);
    const fname = 'source' + mimeExt(img.mime);
    writeFileSync(join(dir, fname), img.buf);
    refs.push({ file: fname, mime: img.mime, title: '底图' });
  } catch { /* 底图存档失败不阻断 */ }
  for(const [index,id] of (style?.elementIds||[]).entries()) {
    const img=styles.bytes(id),file='element-'+(index+1)+'.png';
    writeFileSync(join(dir,file),img.buf);refs.push({file,mime:img.mime,title:styles.asset(id).name});
  }
  for(const [index,id] of illustrationIds.entries()) {
    const img=illustrations.bytes(id),file='character-'+(index+1)+'.png';
    writeFileSync(join(dir,file),img.buf);refs.push({file,mime:img.mime,title:illustrations.asset(id).name});
  }

  const meta = {
    id: runId, at: new Date().toISOString(), kind: 'm2', projectId:projects.current().projectId, workflowId: result.workflowId, source,
    brief: characterRequest?.brief || instruction, instruction, characterRequest, illustrationIds, style, prompt: result.prompt, titles,
    candidates, refs,
    elapsedMs: result.elapsedMs, usage: result.usage, requestId: result.requestId
  };
  writeFileSync(join(dir, 'meta.json'), JSON.stringify(meta, null, 2));
  return meta;
}

function listHistory() {
  if (!existsSync(HISTORY_DIR)) return [];
  const out = [];
  for (const name of readdirSync(HISTORY_DIR)) {
    const metaPath = join(HISTORY_DIR, name, 'meta.json');
    try { out.push(JSON.parse(readFileSync(metaPath, 'utf8'))); } catch { /* 跳过损坏目录 */ }
  }
  return out.sort((a, b) => String(b.at).localeCompare(String(a.at)));
}

function historyItemToJson(meta) {
  return {
    ...meta,
    candidates: (meta.candidates || []).map(c => ({ ...c, provenance:c.provenance||resolveProvenance({historyId:meta.id,file:c.file,fileId:c.id}), workflowId: meta.workflowId || (meta.kind === 'm2' ? CONF.workflow2Id : CONF.workflowId), historyId: meta.id, url: '/api/history/' + meta.id + '/' + c.file })),
    refs: (meta.refs || []).map(r => ({ ...r, url: '/api/history/' + meta.id + '/' + r.file }))
  };
}

const resolveProvenance=createProvenanceResolver(source=>{
  let meta;
  const path=historyFile(source.historyId,'meta.json');
  if(path){try{meta=JSON.parse(readFileSync(path,'utf8'));}catch{}}
  if(!meta&&source.fileId)meta=listHistory().find(m=>(m.candidates||[]).some(c=>c.id===source.fileId));
  const candidate=meta?.candidates?.find(c=>(!source.file||c.file===source.file)&&(!source.fileId||c.id===source.fileId));
  return candidate?{meta,candidate}:null;
});
function tagRefined(result,source,instruction,newBrief) {
  const parent=resolveProvenance(source);
  result.candidates=result.candidates.map(c=>({...c,provenance:parent.origins.length||newBrief===undefined
    ?inheritProvenance(parent,{kind:'refine',instruction})
    :originSnapshot({id:c.id,brief:newBrief,prompt:result.prompt||''})}));
}

async function executeRefine(payload) {
  if (!REFINE.token) throw Object.assign(new Error('请在「Alpha 接入」登录 Alpha，或导入此工作流的授权配置。'), {status:400});

  const style=styles.resolve(payload.style);
  if(payload.referenceMode==='character_create') {
    if(!isUnified())throw Object.assign(new Error('人物创作需要统一生成与精修工作流，请更新后台配置。'),{status:400});
    const ids=Array.isArray(payload.illustrationIds)?[...new Set(payload.illustrationIds)]:[];
    if((!ids.length&&!style)||ids.length+(style?.elementIds.length||0)+(payload.source||payload.image?1:0)>6)throw Object.assign(new Error('请选择 1–6 张人物参考图。'),{status:400});
    const brief=String(payload.referenceContext?.brief||style?.brief||'').trim(),instruction=String(payload.instruction||'').trim();
    if(!brief&&!instruction)throw Object.assign(new Error('请在最初的 prompt 或 M2 中填写创作需求。'),{status:400});
    if(brief.length>4000||instruction.length>2000)throw Object.assign(new Error('原始需求最多 4000 字，补充要求最多 2000 字。'),{status:400});
    const metadata=ids.map(id=>{const a=illustrations.asset(id);return {name:a.name,action:a.action,view:a.view,kind:a.kind,...(a.members?{characters:a.members.map(m=>({name:m.name,action:m.action,view:m.view})),layout:'Separate labeled cells show different people; use each person once, do not reproduce labels or the grid.'}:{})};});
    const refs=[];for(const id of ids)refs.push(await uploadImage(illustrations.bytes(id),REFINE));
    for(const id of style?.elementIds||[])refs.push(await uploadImage(styles.bytes(id),REFINE));
    if(payload.source||payload.image)refs.push(await uploadImage(payload.image?dataUrlToBlob(payload.image,0):await sourceBytes(payload.source),REFINE));
    const context={characters:metadata,style,baseReference:!!(payload.source||payload.image),referenceOrder:'character images, then element images, then optional base composition image',selectionReason:String(payload.referenceContext?.selectionReason||'').slice(0,1500)};
    const characterRequest={mode:'character_create',brief,instruction,refs,character_context:JSON.stringify(context)};
    const result=await runWorkflowM2({characterRequest});
    if(!result.candidates.length)throw new Error('人物创作未返回图片。');
    tagRefined(result,payload.source,instruction,brief);
    const archived=await archiveRunM2({instruction,result,characterRequest,illustrationIds:ids,style,sourceDataUrl:payload.image,source:payload.source});
    const item=historyItemToJson(archived);
    return {ok:true,workflowId:REFINE.workflowId,referenceMode:'character_create',prompt:item.prompt,titles:item.titles,candidates:item.candidates,historyId:item.id,elapsedMs:result.elapsedMs,usage:result.usage,requestId:result.requestId};
  }

  const instruction = String(payload.instruction || '').trim();
  if (!instruction) throw Object.assign(new Error('修改指令不能为空'), {status:400});
  if (instruction.length > 2000) throw Object.assign(new Error('修改指令过长(上限 2000 字)'), {status:400});
  const image = typeof payload.image === 'string' ? payload.image : '';
  const source = sourceFromPayload(payload);
  if (!image.startsWith('data:') && !source) throw Object.assign(new Error('缺少底图：需要平台素材引用或上传图片。'), {status:400});
  if(style&&!isUnified())throw Object.assign(new Error('风格强化需要统一生成工作流，请更新后台。'),{status:400});
  if(style?.elementIds.length>5)throw Object.assign(new Error('终稿底图占用1张参考名额，元素最多5张。'),{status:400});
  const styleRefs=[];for(const id of style?.elementIds||[])styleRefs.push(await uploadImage(styles.bytes(id),REFINE));
  let inherited = isUnified() && source && source.workflowId === REFINE.workflowId && /^[A-Za-z0-9_-]+$/.test(source.fileId);
  let imageRef = inherited ? source.fileId : await uploadImage(image.startsWith('data:') ? dataUrlToBlob(image, 0) : await sourceBytes(source), REFINE);
  let result;
  try { result = await runWorkflowM2({ instruction, imageRef, styleContext:style, styleRefs }); }
  catch (err) {
    // Expired platform file: re-upload the durable archive, entirely on the backend.
    if (!inherited || !/FILE_EXPIRED|FILE_NOT_PRESENT|file.*(expired|missing|not found)/i.test(err.message) || !historyFile(source.historyId, source.file)) throw err;
    imageRef = await uploadImage(await sourceBytes(source), REFINE);
    inherited = false;
    result = await runWorkflowM2({ instruction, imageRef, styleContext:style, styleRefs });
  }
  if (!result.candidates.length) throw new Error('M2 workflow 未返回精修图');
  tagRefined(result,source,instruction);

  /* 落盘存档(精修图 + 底图 + meta);存档失败降级为 alphamate 代理 URL */
  let archived = null;
  try { archived = await archiveRunM2({ instruction, sourceDataUrl: image.startsWith('data:') ? image : null, source, result, style }); } catch (e) { /* 降级 */ }
  if (archived) {
    const item = historyItemToJson(archived);
    return {
      ok: true, workflowId: REFINE.workflowId, inputFileId: imageRef, inherited: !!inherited, prompt: item.prompt, titles: item.titles, candidates: item.candidates,
      elapsedMs: result.elapsedMs, usage: result.usage, requestId: result.requestId,
      historyId: archived.id
    };
  }
  return {
    ok: true, workflowId: REFINE.workflowId, inputFileId: imageRef, inherited: !!inherited, prompt: result.prompt, titles: ['精修结果'],
    candidates: result.candidates.map(c => ({ ...c, workflowId: REFINE.workflowId, proxyUrl: true, m2: true })),
    elapsedMs: result.elapsedMs, usage: result.usage, requestId: result.requestId,
    archived: false
  };
}

async function executeGenerate(payload) {
  if (!GENERATE.token) throw Object.assign(new Error('请在「Alpha 接入」登录 Alpha，或导入此工作流的授权配置。'), {status:400});

  const brief = String(payload.brief || '').trim();
  const originalBrief=String(payload.originalBrief||brief).slice(0,20000);
  if (!brief) throw Object.assign(new Error('brief 不能为空'), {status:400});
  const style=styles.resolve(payload.style);
  const count = Math.min(3, Math.max(1, Number(payload.count) || 3));
  const images = Array.isArray(payload.images) ? [...payload.images] : [];
  const illustrationIds = Array.isArray(payload.illustrationIds) ? [...new Set(payload.illustrationIds)] : [];
  if(images.length+illustrationIds.length+(style?.elementIds.length||0)+(payload.source?1:0)>6) throw Object.assign(new Error('参考图合计最多 6 张，请减少人物或其他参考图。'),{status:400});
  for(const id of illustrationIds) {
    const image=illustrations.bytes(id);
    images.push('data:'+image.mime+';base64,'+image.buf.toString('base64'));
  }

  for(const id of style?.elementIds||[]){const img=styles.bytes(id);images.push('data:'+img.mime+';base64,'+img.buf.toString('base64'));}
  const refs = [];
  if (payload.source) refs.push(await uploadImage(await sourceBytes(payload.source), GENERATE));
  for (let i = 0; i < images.length; i++) {
    const img = dataUrlToBlob(images[i], i);
    refs.push(await uploadImage(img));
  }
  const characterGuide = illustrationIds.length ? '\n\n人物参考要求：附图包含已选插画人物，请保留每个人物的脸型、发型、服装配色和插画风格。单人模板里的多个姿态属于同一个人；合并参考图中各个姓名标签对应不同人物，每个人物都需要保留；不要把名字、姿态标签和参考板排版本身画进成品。已选素材：'+illustrationIds.map(id=>{const a=illustrations.asset(id);return a.name+' / '+a.action+' / '+a.view;}).join('；') : '';
  const promptStyle=style?{...style}:null;
  if(promptStyle?.brief?.trim()===brief)delete promptStyle.brief;
  const result = await runWorkflow({ brief:brief+characterGuide+(style?'\n\nRequired illustration style and element reference roles:\n'+JSON.stringify(promptStyle):''), count, refs });

  result.candidates=result.candidates.map(c=>({...c,provenance:originSnapshot({id:c.id,brief:originalBrief,prompt:c.firstPrompt||''})}));

  /* 落盘存档(候选图 + 参考图 + meta);存档失败降级为 alphamate 代理 URL */
  let archived = null;
  try { archived = await archiveRun({ brief, count, refImages: images, result, style }); } catch (e) { /* 降级 */ }
  if (archived) {
    const item = historyItemToJson(archived);
    return {
      ok: true, workflowId: GENERATE.workflowId, plan: item.plan, titles: item.titles, candidates: item.candidates,
      elapsedMs: result.elapsedMs, usage: result.usage, requestId: result.requestId,
      historyId: archived.id
    };
  }
  return {
    ok: true, workflowId: GENERATE.workflowId, plan: result.plan, titles: result.titles,
    candidates: result.candidates.map(c => ({ ...c, workflowId: GENERATE.workflowId, proxyUrl: true })),
    elapsedMs: result.elapsedMs, usage: result.usage, requestId: result.requestId,
    archived: false
  };
}

const executeVectorize=createVectorizeService({
 credential:projects.role('vectorize'),directory:HISTORY_DIR,getProjectId:()=>projects.current().projectId,
 readImage:value=>typeof value==='string'?dataUrlToBlob(value,0):sourceBytes(value),upload:uploadImage,
 async call(input,cred){
  const response=await alphaFetch('/api/workflows/'+cred.workflowId+'/run',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(input)},cred.token);
  const json=await response.json();if(!response.ok)throw Error('矢量转换请求失败：'+(json.error?.message||response.status));return json.data||json;
 }
});

/* 生成素材压成 1600px JPEG 再内嵌进页面：用 macOS 自带 sips，失败时保留原图 */
async function compressForPage(image){
  const dir=mkdtempSync(join(tmpdir(),'sea-asset-'));
  try{
    const src=join(dir,'in'),out=join(dir,'out.jpg');writeFileSync(src,image.buf);
    await new Promise((resolve,reject)=>execFile('/usr/bin/sips',['-s','format','jpeg','-s','formatOptions','82','-Z','1600',src,'--out',out],{timeout:20000},e=>e?reject(e):resolve()));
    const buf=readFileSync(out);return buf.length&&buf.length<image.buf.length?{buf,mime:'image/jpeg'}:image;
  }catch{return image;}finally{rmSync(dir,{recursive:true,force:true});}
}
/* node.debug 事件带着每个节点的输出：LLM / Agent 文本（结构化输出为 JSON）与生成文件。
 * 工作流整体失败时，用它保住已经跑完的分支。 */
function collectNodeOutput(nodes, d) {
  const node = nodes[d.id] || (nodes[d.id] = {});
  const walk = x => {
    if (Array.isArray(x)) return x.forEach(walk);
    if (!x || typeof x !== 'object') return;
    if (/^(llm|agent):output:/.test(String(x.id || ''))) {
      const text = (x.children || []).find(c => c.type === 'text')?.title;
      if (typeof text === 'string') { node.text = text; try { const f = JSON.parse(text); if (f && typeof f === 'object') node.fields = f; } catch {} }
    }
    if (x.title === 'Output Files') for (const item of x.children?.[0]?.items || []) { try { const f = JSON.parse(item.data.file_name); if (f?.id) (node.files || (node.files = [])).push(f); } catch {} }
    Object.values(x).forEach(walk);
  };
  walk(d.groups);
}
/* 非流式 API 在网关约 300 秒处断开会导致平台 abort 运行；改用 SSE，事件流保持连接直到 workflow.completed */
async function alphaStreamRun(path, body, token, timeoutMs = 20 * 60 * 1000) {
  const response = await alphaFetch(path+'?stream=true',{
    method:'POST',headers:{'Content-Type':'application/json',Accept:'text/event-stream'},
    body:JSON.stringify(body),signal:AbortSignal.timeout(timeoutMs)
  },token);
  const nodes={},timing={};
  const result = await readWorkflowStream(response,{onEvent(name,data) {
    if (name === 'node.debug' && data.id) collectNodeOutput(nodes,data);
    if (name === 'node.completed' && data.id && (data.caller_chain || []).length <= 1 && Number.isFinite(data.duration_ms)) {
      timing[data.id] = Math.round(data.duration_ms/100)/10;
    }
  }});
  return {...result,nodes,timing};
}
/* 两个 PPT 样式节点共用同一套服务：library 从风格库抽 3 个，auto 由工作流自己构思 3 个 */
const slideStyleAdapters={
 directory:HISTORY_DIR,getProjectId:()=>projects.current().projectId,
 readImage:(value,i)=>typeof value==='string'?dataUrlToBlob(value,i):sourceBytes(value),upload:uploadImage,
 async download(fileId,cred){
  // One retry: a transient network error should not discard a finished direction.
  for(let attempt=1;;attempt++){
   try{
    const response=await alphaFetch('/api/files?id='+encodeURIComponent(fileId),{},cred.token);
    if(!response.ok)throw Error('生成素材下载失败 HTTP '+response.status);
    return {buf:Buffer.from(await response.arrayBuffer()),mime:(response.headers.get('content-type')||'image/png').split(';')[0]};
   }catch(error){if(attempt>=2)throw error;await new Promise(r=>setTimeout(r,1500));}
  }
 },
 optimize:compressForPage,
 async call(input,cred){
  return alphaStreamRun('/api/workflows/'+cred.workflowId+'/run',input,cred.token);
 }
};
const executeSlideStyle=createSlideStyleService({...slideStyleAdapters,mode:'library',credential:projects.role('slideStyle')});
const executeSlideStyleAuto=createSlideStyleService({...slideStyleAdapters,mode:'auto',credential:projects.role('slideStyleAuto')});
// Full deck in the upstream style: reads the style node's saved result from history.
const executeDeck=createDeckService({...slideStyleAdapters,findFile:historyFile,credential:projects.role('deck')});

const executeSeparation = createSeparationService({
  credential:projects.role('separation'),
  readImage:value=>typeof value==='string'?dataUrlToBlob(value,0):sourceBytes(value),
  upload:uploadImage,
  async call(input,cred){
    const response=await alphaFetch('/api/workflows/'+cred.workflowId+'/run',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(input)},cred.token);
    const json=await response.json();if(!response.ok)throw Error('分离请求失败：'+(json.error?.message||response.status));return json.data||json;
  },
  async archive({result,image,credential}){
    const runId=new Date().toISOString().replace(/[:.]/g,'-')+'-'+Math.random().toString(36).slice(2,8);
    const dir=join(HISTORY_DIR,runId);mkdirSync(dir,{recursive:true});
    const candidates=[];
    for(const [i,c] of result.candidates.entries()){
      const file=c.role+mimeExt(c.mime);await downloadTo(c.id,join(dir,file),credential.token);
      candidates.push({...c,file,title:result.titles[i]});
    }
    const file='source'+mimeExt(image.mime);writeFileSync(join(dir,file),image.buf);
    const meta={...result,id:runId,at:new Date().toISOString(),kind:'separation',projectId:projects.current().projectId,brief:result.prompt,candidates,refs:[{file,mime:image.mime,title:'原图'}]};
    writeFileSync(join(dir,'meta.json'),JSON.stringify(meta,null,2));
    return {ok:true,...result,candidates:historyItemToJson(meta).candidates,historyId:runId};
  }
});

const executeFusion = createFusionService({
  credential:projects.role('fusion'),
  resolveProvenance,
  readImage: value => typeof value === 'string' ? dataUrlToBlob(value,0) : sourceBytes(value),
  upload:uploadImage,
  async call(input,cred) {
    const response=await alphaFetch('/api/workflows/'+cred.workflowId+'/run',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(input)},cred.token);
    const json=await response.json();
    if(!response.ok)throw new Error('图像融合请求失败：'+(json.error?.message||response.status));
    return json.data||json;
  },
  async archive({result,background,foreground,credential}) {
    const runId=new Date().toISOString().replace(/[:.]/g,'-')+'-'+Math.random().toString(36).slice(2,8);
    const dir=join(HISTORY_DIR,runId);mkdirSync(dir,{recursive:true});
    const candidates=[];
    for(const [i,c] of result.candidates.entries()) {
      const file='cand-'+(i+1)+mimeExt(c.mime);
      await downloadTo(c.id,join(dir,file),credential.token);
      candidates.push({...c,file,title:'融合结果'});
    }
    const refs=[];
    for(const [role,label,img] of [['background','背景图',background],['foreground','前景图',foreground]]) {
      const file=role+mimeExt(img.mime);writeFileSync(join(dir,file),img.buf);refs.push({file,mime:img.mime,title:label});
    }
    const meta={...result,id:runId,at:new Date().toISOString(),kind:'fusion',projectId:projects.current().projectId,brief:result.prompt||'前景背景融合',candidates,refs};
    writeFileSync(join(dir,'meta.json'),JSON.stringify(meta,null,2));
    const item=historyItemToJson(meta);
    return {ok:true,...result,candidates:item.candidates,historyId:runId};
  }
});

const describe=createRationaleService({
  credential:projects.role('rationale'),resolveProvenance,
  readImage:value=>typeof value==='string'?dataUrlToBlob(value,0):sourceBytes(value),
  upload:uploadImage,
  async call(input,cred){
    const response=await alphaFetch('/api/workflows/'+cred.workflowId+'/run',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(input)},cred.token);
    const json=await response.json();
    if(!response.ok)throw Error('英文设计说明请求失败：'+(json.error?.message||response.status));
    return json.data||json;
  }
});

// PPT is deliberately bound to the user's existing project and published chatflow.
const presentationFiles=new Map();
// Restore the dedicated deck manifest without exposing credentials or executing HTML.
if(existsSync(HISTORY_DIR))for(const runId of readdirSync(HISTORY_DIR)){
 if(!/^ppt_[A-Za-z0-9_-]+$/.test(runId))continue;
 const path=join(HISTORY_DIR,runId,'presentation.json');if(!existsSync(path))continue;
 try{const saved=JSON.parse(readFileSync(path,'utf8'));for(const f of saved.files||[])if(/^[A-Za-z0-9_-]+$/.test(f.id))presentationFiles.set(f.id,{...f,projectId:saved.projectId,historyId:runId});}catch{}
}
function presentationCredential(){
 if(projects.current().projectId!=='4076')throw Object.assign(Error('PPT chatflow 29458 属于 Sea AI Design 项目，请先切换到该项目。'),{status:400});
 if(!BASE_CONF.presentationToken)throw Object.assign(Error('请在后台环境配置 ALPHA_PRESENTATION_TOKEN 后重新启动服务。'),{status:503});
 return BASE_CONF.presentationToken;
}
const presentationAdapters={
 readImage:value=>typeof value==='string'?dataUrlToBlob(value,0):sourceBytes(value),
 async uploadFile(img){
  const form=new FormData();form.append('file',new Blob([img.buf],{type:img.mime}),img.name);
  const r=await alphaFetch('/api/chatflows/29458/upload',{method:'POST',body:form},presentationCredential());
  const j=await r.json();if(!r.ok)throw Error('PPT 附件上传失败：'+(j.error?.message||r.status));
  const id=j.data?.file_id||j.data?.id||j.file_id;if(!id)throw Error('PPT 附件上传响应缺少文件 ID。');return id;
 },
 runChatflow:body=>alphaFetch('/api/chatflows/29458/run/4.0?stream=true',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(body),signal:AbortSignal.timeout(15*60*1000)},presentationCredential())
};
const presentationRenderBroker=createPresentationRenderBroker();
const renderPresentation=options=>presentationRenderBroker.render(options);
renderPresentation.isAvailable=()=>typeof process.send==='function'&&process.connected;
const generatePresentation=createQualityPresentationService({...presentationAdapters,deliverOnReviewFailure:true,design:createPresentationService({...presentationAdapters,vision:true}),renderDeck:renderPresentation});

const workflows = createWorkflowService({ directory: process.env.SEA_SERVICE_DIR || join(HISTORY_DIR, '..', 'service'), generate: executeGenerate, refine: executeRefine, fuse:executeFusion, separate:executeSeparation, vectorize:executeVectorize, selectIllustrations: payload=>illustrations.select(payload), selectStyle: payload=>styles.select(payload), creative, getProjectId:()=>projects.current().projectId, runInProject:projects.run });

/* ---------- HTTP 服务 ---------- */
async function handleRequest(req, res) {
  cors(req, res);
  if (req.method === 'OPTIONS') { res.writeHead(204); res.end(); return; }
  const url = new URL(req.url, 'http://localhost');

  try {
    const api = url.pathname;
    const body = async () => { try { return JSON.parse((await readBody(req)).toString('utf8')); } catch { throw Object.assign(new Error('请求体必须是 JSON'), {status:400}); } };
    if(api==='/api/presentation/run'&&req.method==='POST'){
     presentationCredential();
     const request=await body();
     const result=await generatePresentation(request);
     const runId='ppt_'+Date.now().toString(36),dir=join(HISTORY_DIR,runId);mkdirSync(dir,{recursive:true});
     const files=[];
     if(result.html){
       const zip=createPresentationArchive({html:result.html,report:result.report});
       const id=runId+'_bundle',f={id,name:'presentation-offline.zip',mime:'application/zip',type:'zip',size:zip.length,archived:true,renderer:'agent_vision_review_v1'};
       writeFileSync(join(dir,id+'.artifact'),zip);
       presentationFiles.set(id,{...f,projectId:projects.current().projectId,historyId:runId});
       files.push({...f,url:'/api/presentation/files/'+id+'?projectId='+projects.current().projectId});
      }
      if(result.html){
      const id=runId+'_deck',f={id,name:'presentation.html',mime:'text/html',type:'html',size:Buffer.byteLength(result.html),archived:true,renderer:'agent_vision_review_v1'};
      writeFileSync(join(dir,id+'.artifact'),result.html);
      presentationFiles.set(id,{...f,projectId:projects.current().projectId,historyId:runId});
      files.push({...f,url:'/api/presentation/files/'+id+'?projectId='+projects.current().projectId});
     }
     for(const f of result.files||[]){
      if(!/^[A-Za-z0-9_-]+$/.test(f.id))continue;
      let archived=false;try{const response=await alphaFetch('/api/files?id='+encodeURIComponent(f.id),{},BASE_CONF.presentationToken);if(response.ok){const bytes=Buffer.from(await response.arrayBuffer());if(bytes.length<=50*1024*1024){writeFileSync(join(dir,f.id+'.artifact'),bytes);archived=true;}}}catch{}
      const record={...f,projectId:projects.current().projectId,historyId:runId,archived};presentationFiles.set(f.id,record);
      files.push({...f,archived,url:'/api/presentation/files/'+encodeURIComponent(f.id)+'?projectId='+projects.current().projectId});
     }
     const {html:_html,...metadata}=result;
     const saved={...metadata,files,historyId:runId,projectId:projects.current().projectId};
     writeFileSync(join(dir,'presentation-input.json'),JSON.stringify({brief:request.brief,style:request.style,pageCount:request.pageCount,structures:request.structures,palette:request.palette,logoProvided:!!request.logo,attachmentCount:request.attachments?.length||0,templateLibraryVersion:'2.5.0'},null,2));
     writeFileSync(join(dir,'presentation.json'),JSON.stringify(saved,null,2));return send(res,200,saved);
    }
    const pf=api.match(/^\/api\/presentation\/files\/([A-Za-z0-9_-]+)$/);
    if(pf&&req.method==='GET'){
     const f=presentationFiles.get(pf[1]);
     if(!f||url.searchParams.get('projectId')!==f.projectId)return send(res,404,{ok:false,error:'文件记录不存在或项目不匹配，请重新生成。'});
     const local=historyFile(f.historyId,f.id+'.artifact');
     let bytes=local?readFileSync(local):null;
     if(!bytes){const response=await alphaFetch('/api/files?id='+encodeURIComponent(f.id),{},BASE_CONF.presentationToken);if(!response.ok)return send(res,response.status,{ok:false,error:'平台文件已不可用，且没有本地归档，请重新生成。'});bytes=Buffer.from(await response.arrayBuffer());}
     res.writeHead(200,{'Content-Type':f.mime||'application/octet-stream','X-Content-Type-Options':'nosniff','Content-Security-Policy':"sandbox; default-src 'none'",'Content-Disposition':"attachment; filename*=UTF-8''"+encodeURIComponent(f.name||'presentation'),'Cache-Control':'private, no-store'});
     return res.end(bytes);
    }
    if(api==='/api/rationale/run'&&req.method==='POST')return send(res,200,await describe(await body()));
    if(api==='/api/rationale/context'&&req.method==='POST'){const p=resolveProvenance((await body()).image);return send(res,200,{ok:true,provenance:p,sourceMode:provenanceMode(p)});}
    if(api==='/api/vectorize/run'&&req.method==='POST')return send(res,200,await executeVectorize(await body()));
    if(api==='/api/slide-style/run'&&req.method==='POST')return send(res,200,await executeSlideStyle(await body()));
    if(api==='/api/slide-style-auto/run'&&req.method==='POST')return send(res,200,await executeSlideStyleAuto(await body()));
    if(api==='/api/deck/run'&&req.method==='POST')return send(res,200,await executeDeck(await body()));
    if(api==='/api/alpha-publish/prepare'&&req.method==='POST')return send(res,200,prepareAlphaPublish(await body()));
    if(api==='/api/separation/run'&&req.method==='POST')return send(res,200,await executeSeparation(await body()));
    if(api==='/api/fusion/run'&&req.method==='POST')return send(res,200,await executeFusion(await body()));
    if(api==='/api/projects'&&req.method==='GET')return send(res,200,{ok:true,items:projects.list(),defaultProjectId:'4076'});
    if(api==='/api/alpha-access/status'&&req.method==='GET'){
      const checks = new Map();
      const items = await Promise.all(projects.accessRoles().map(async ([role, credential]) => {
        const {workflowId, token} = credential;
        const key = workflowId+':'+token;
        if (workflowId && token && !checks.has(key)) {
          const status = token.kind === 'alphaAccount'
            ? alphaAccount.check(token,true).then(result=>result.status)
            : checkAlphaToken(token,workflowId);
          checks.set(key,status);
        }
        return {role, workflowId, status:!workflowId ? 'unmapped' : token ? await checks.get(key) : 'missing'};
      }));
      return send(res,200,{ok:true,items});
    }
    if(api==='/api/styles'&&req.method==='GET')return send(res,200,{ok:true,...styles.catalog()});
    if(api==='/api/creative/run'&&req.method==='POST')return send(res,200,await creative(await body()));
    if(api==='/api/styles/select'&&req.method==='POST')return send(res,200,await styles.select(await body()));
    const styleMatch=api.match(/^\/api\/styles\/assets\/([A-Za-z0-9_]+)$/);
    if(styleMatch&&req.method==='GET'){const img=styles.bytes(styleMatch[1]);res.writeHead(200,{'Content-Type':img.mime,'Access-Control-Allow-Origin':'*'});return res.end(img.buf);}
    if(api==='/api/illustrations'&&req.method==='GET')return send(res,200,{ok:true,...illustrations.catalog()});
    if(api==='/api/illustrations/select'&&req.method==='POST')return send(res,200,await illustrations.select(await body()));
    const illustrationMatch=api.match(/^\/api\/illustrations\/(assets|files)\/(.+)$/);
    if(illustrationMatch&&req.method==='GET'){
      const key=decodeURIComponent(illustrationMatch[2]);
      if(illustrationMatch[1]==='assets'){const img=illustrations.bytes(key);res.writeHead(200,{'Content-Type':img.mime,'Cache-Control':'no-cache'});return res.end(img.buf);}
      const path=illustrations.file(key);
      if(!path)return send(res,404,{ok:false,error:'素材不存在。'});
      res.writeHead(200,{'Content-Type':'image/png','Cache-Control':'no-cache'});return res.end(readFileSync(path));
    }
    if (api === '/api/workflows' && req.method === 'GET') return send(res, 200, {items:workflows.list()});
    if (api === '/api/workflows' && req.method === 'POST') return send(res, 201, workflows.draft(await body()));
    const wm=api.match(/^\/api\/workflows\/([\w-]+)(?:\/(publish|runs))?$/);
    if (wm) {
      if(req.method==='GET' && !wm[2]) return send(res,200,workflows.get(wm[1]));
      if(req.method==='POST' && wm[2]==='publish') return send(res,201,workflows.publish(wm[1]));
      if(req.method==='POST' && wm[2]==='runs') return send(res,202,workflows.submit(wm[1],await body()));
    }
    if(api==='/api/jobs' && req.method==='GET') return send(res,200,{items:workflows.jobs()});
    const jm=api.match(/^\/api\/jobs\/([\w-]+)$/);
    if(jm && req.method==='GET') return send(res,200,workflows.job(jm[1]));
    if (url.pathname === '/api/runtime') return send(res,200,{service:'sea-flow-canvas',apiVersion:26});
    if (url.pathname === '/api/health') {
      const credential = GENERATE.token;
      const accessStatus = credential?.kind === 'alphaAccount'
        ? (await alphaAccount.check(credential)).status : await checkAlphaToken(credential);
      const reachable = ['accepted','accountAccepted'].includes(accessStatus);
      return send(res, 200, {
        ok: reachable, apiVersion: 26, accessStatus, unified: isUnified(), workflowId: GENERATE.workflowId, base: CONF.base, tokenConfigured: !!GENERATE.token,
        m2: { workflowId: REFINE.workflowId, tokenConfigured: !!REFINE.token },
        illustrations: {workflowId:ILLUSTRATION.workflowId,tokenConfigured:!!ILLUSTRATION.token}
      });
    }

    if (req.method === 'POST' && ['/api/m1/run','/api/m2/run'].includes(url.pathname)) {
      const payload = JSON.parse((await readBody(req)).toString('utf8'));
      return send(res, 200, await (url.pathname.includes('/m1/') ? executeGenerate(payload) : executeRefine(payload)));
    }

    /* 历史记录列表 */
    if (url.pathname === '/api/history' && req.method === 'GET') {
      return send(res, 200, { ok: true, items: listHistory().filter(m=>(m.projectId||'4076')===projects.current().projectId).map(historyItemToJson) });
    }

    /* 历史存档静态文件:/api/history/<runId>/<file> */
    const histMatch = url.pathname.match(/^\/api\/history\/([A-Za-z0-9_-]+)\/([A-Za-z0-9_.-]+)$/);
    if (histMatch && req.method === 'GET') {
      const fpath = historyFile(histMatch[1], histMatch[2]);
      if (!fpath) return send(res, 404, { ok: false, error: '文件不存在' });
      const ext = extname(fpath).toLowerCase();
      const mime = ext === '.html' ? 'text/html; charset=utf-8' : ext === '.css' ? 'text/css; charset=utf-8' : ext === '.svg' ? 'image/svg+xml' : ext === '.json' ? 'application/json' : ext === '.png' ? 'image/png' : ext === '.jpg' ? 'image/jpeg' : ext === '.webp' ? 'image/webp' : 'application/octet-stream';
      res.writeHead(200, { 'Content-Type': mime, 'Cache-Control': 'private, max-age=86400', ...(ext==='.html'?{'Content-Security-Policy':"default-src 'none'; img-src data:; style-src 'unsafe-inline'; font-src data:; sandbox",'X-Content-Type-Options':'nosniff',...(url.searchParams.has('download')?{'Content-Disposition':'attachment; filename="'+histMatch[2]+'"'}:{})}:{}),...(ext==='.svg'?{'Content-Security-Policy':"default-src 'none'; sandbox",'X-Content-Type-Options':'nosniff',...(url.searchParams.has('download')?{'Content-Disposition':'attachment; filename="vectorized.svg"'}:{})}:{}) });
      res.end(readFileSync(fpath));
      return;
    }

    const fileMatch = url.pathname.match(/^\/api\/file\/([A-Za-z0-9]+)$/);
    if (fileMatch && req.method === 'GET') {
      /* ?m2=1 走 M2 workflow 的 token;文件按 workflow 隔离,拿错 token 会 401/404
       * —— 所以主 token 失败时自动用另一个 token 重试一次(新旧数据混用时免疫) */
      const useM2 = url.searchParams.get('m2') === '1';
      const owner=url.searchParams.get('workflowId');
      const ownerToken=projects.tokenForWorkflow(owner);
      if(owner&&!ownerToken)return send(res,400,{ok:false,error:'素材所属工作流尚未配置。'});
      const first = owner?ownerToken:useM2 ? REFINE.token : GENERATE.token;
      const second = owner?null:useM2 ? CONF.token : CONF.tokenM2;
      if (!first && !second) return send(res, 500, { ok: false, error: '未配置 ALPHA_TOKEN / ALPHA_TOKEN_M2' });
      let r = first ? await alphaFetch('/api/files?id=' + fileMatch[1], {}, first) : null;
      if ((!r || !r.ok) && second && second !== first) {
        r = await alphaFetch('/api/files?id=' + fileMatch[1], {}, second);
      }
      if (!r || !r.ok) return send(res, (r && r.status) === 404 ? 404 : 502, { ok: false, error: '文件获取失败 HTTP ' + ((r && r.status) || 0) });
      res.writeHead(200, {
        'Content-Type': r.headers.get('content-type') || 'application/octet-stream',
        'Cache-Control': 'private, max-age=3600'
      });
      res.end(Buffer.from(await r.arrayBuffer()));
      return;
    }

    send(res, 404, { ok: false, error: '未知端点 ' + url.pathname });
  } catch (err) {
    const diagnostics={...(typeof err.code==='string'?{code:err.code.slice(0,120)}:{}),...(typeof err.stage==='string'?{stage:err.stage.slice(0,80)}:{}),...(Number.isInteger(err.upstreamStatus)?{upstreamStatus:err.upstreamStatus}:{})};
    if(url.pathname==='/api/presentation/run')console.warn('[presentation]',JSON.stringify({...diagnostics,message:String(err.message||err).slice(0,400)}));
    send(res, err.status || 502, { ok: false, error: String(err && err.message || err),...diagnostics });
  }
}
const server=http.createServer((req,res)=>{
 if (desktop && req.headers['x-sea-desktop-key'] !== desktop.key) return res.writeHead(403).end();
 try{return projects.run(req.headers['x-sea-project']||'4076',()=>handleRequest(req,res));}
 catch(error){cors(req,res);send(res,error.status||400,{ok:false,error:error.message});}
});

server.listen(CONF.port, '127.0.0.1', () => {
  const port = server.address().port;
  console.log('[sea-alpha-server] listening on http://127.0.0.1:' + port);
  if (desktop) process.send({type:'alpha-access:ready',port});
  console.log('[sea-alpha-server] M1 workflow: ' + GENERATE.workflowId + ' @ ' + CONF.base + ' · token: ' + (GENERATE.token ? '已配置' : '未配置(请填写 server/.env)'));
  console.log('[sea-alpha-server] M2 workflow: ' + REFINE.workflowId + ' @ ' + CONF.base + ' · token: ' + (REFINE.token ? '已配置' : '未配置(M2 真实试跑不可用)'));
});

// Desktop-spawned backends must not survive a crashed or replaced parent app.
if (process.send) process.once('disconnect', () => process.exit(0));
