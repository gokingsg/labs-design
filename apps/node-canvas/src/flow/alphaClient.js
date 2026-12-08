import {projectFetch,selectedProject} from './projectSelection.js';
/* Sea Flow Canvas —— alphamate 真实执行客户端(ESM,v0.4)
 * 前端统一经本地后台(localhost:4598)调用 alphamate workflow 27565;
 * 后台持有 Bearer Token,前端不接触密钥。 */
import { getLang } from '../i18n.js';

/* 用 127.0.0.1 而不是 localhost:避开 ::1/IPv4 解析分歧与 Chromium 局域网访问策略的边缘情况 */
/* Labs Design：嵌入在 /node-canvas.html 时，经 Labs 本机服务的 /node-canvas 代理访问同一套后台。 */
export const ALPHA_API = globalThis.window?.seaAlphaAccess ? window.location.origin
  : globalThis.window?.location?.pathname?.endsWith('/node-canvas.html') ? window.location.origin + '/node-canvas'
  : import.meta.env?.VITE_ALPHA_API || 'http://127.0.0.1:4598';

export function currentAssetOrigin(value) {
  const url = String(value || '');
  const legacy = /^https?:\/\/(?:127\.0\.0\.1|localhost)(?::\d+)?(\/api\/.*)$/i.exec(url);
  return legacy ? ALPHA_API + legacy[1] : url;
}

/* 平台文件 URL 统一收口到本地代理:
 * 旧会话/导入数据里可能残留直连 ai.insea.io 的文件地址(约 24h 过期 + 平台不允许跨域,
 * fetch 会直接 reject)。这里把各种形态归一为本地 /api/file/<id>(由后台带 token 代理)。 */
export function normalizeFileUrl(url) {
  const s = currentAssetOrigin(url);
  if (!s) return s;
  if (s.startsWith('data:')) return s;
  let m = s.match(/[?&]id=([A-Za-z0-9]+)/);          /* https://ai.insea.io/api/files?id=xxx */
  if (!m) m = s.match(/\/api\/file\/([A-Za-z0-9]+)/); /* 已是本地代理形态 */
  if (!m) return s;
  const m2 = /[?&]m2=1/.test(s) ? '?m2=1' : '';
  const owner=s.match(/[?&]workflowId=(\d+)/)?.[1];
  return ALPHA_API + '/api/file/' + m[1] + m2 + (owner?(m2?'&':'?')+'workflowId='+owner:'');
}

/* 图片压缩:长边 ≤ maxDim,转 JPEG,控制 localStorage 与上传体积 */
export function fileToDataURL(file, maxDim = 1024, quality = 0.85, preserveAlpha = false) {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onerror = () => reject(new Error('读取文件失败'));
    reader.onload = () => {
      if (!file.type.startsWith('image/')) return resolve(reader.result);
      const img = new Image();
      img.onerror = () => resolve(reader.result); /* 解析失败就用原图 */
      img.onload = () => {
        const scale = Math.min(1, maxDim / Math.max(img.width, img.height));
        if (scale >= 1 && file.type === 'image/png' && file.size < 400 * 1024) return resolve(reader.result);
        const canvas = document.createElement('canvas');
        canvas.width = Math.round(img.width * scale);
        canvas.height = Math.round(img.height * scale);
        canvas.getContext('2d').drawImage(img, 0, 0, canvas.width, canvas.height);
        resolve(canvas.toDataURL(preserveAlpha ? 'image/png' : 'image/jpeg', quality));
      };
      img.src = reader.result;
    };
    reader.readAsDataURL(file);
  });
}

/* 网络层失败的统一人话报错(fetch 抛 TypeError "Failed to fetch" 时,用户看到的是不可懂的英文) */
function netError() {
  return getLang() === 'en'
    ? 'Cannot reach the local backend. Quit and reopen Sea Flow Canvas to restart it.'
    : '无法连接本地后台。请退出并重新打开 Sea Flow Canvas。';
}

/* 调用 M1 工作流:brief + images(dataURL[]) + count → 方案与候选图 */
export async function runM1({ brief, originalBrief, images = [], illustrationIds = [], style, count = 3 }) {
  let res;
  try {
    res = await projectFetch(ALPHA_API + '/api/m1/run', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ brief, originalBrief, count, images, illustrationIds, style })
    });
  } catch { throw new Error(netError()); }
  const json = await res.json().catch(() => null);
  if (!res.ok || !json || !json.ok) {
    throw new Error((json && json.error) || ('后台 HTTP ' + res.status + '(npm run server 是否已启动?)'));
  }
  return {
    plan: json.plan || '',
    titles: json.titles || [],
    /* 后台已落盘存档时给本地 URL;否则降级为 alphamate 代理(文件约 24h 过期) */
    candidates: (json.candidates || []).map(c => ({ ...c, url: normalizeFileUrl(c.url ? ALPHA_API + c.url : ALPHA_API + '/api/file/' + c.id+'?workflowId='+encodeURIComponent(c.workflowId||json.workflowId)) })),
    projectId: json.projectId,
    workflowId: json.workflowId,
    elapsedMs: json.elapsedMs,
    usage: json.usage || null,
    requestId: json.requestId || null,
    historyId: json.historyId || null
  };
}

export async function health() {
  try {
    const res = await projectFetch(ALPHA_API + '/api/health');
    return await res.json();
  } catch {
    return { ok: false, error: '后台未启动(npm run server)' };
  }
}

/* 调用 M2 工作流(视觉精修):原图(dataURL)+ 修改指令 → 精修图 + 编辑提示词
 * 指令覆盖三类操作:局部修改、添加文字(写明内容)、删除指定元素 */
export async function runM2({ instruction, image, source, referenceMode, referenceContext, illustrationIds, style }) {
  if (source || style) {
    const h = await health();
    if(style && (!h || h.apiVersion < 4 || !h.apiVersion)) throw new Error(getLang() === 'en'
      ? 'An older backend is still running. Quit Sea Flow Canvas completely and reopen the updated app.'
      : '仍连接到旧版后台。请完全退出 Sea Flow Canvas 后打开新版应用，风格精修需要新版后台。');
    if (!h || h.apiVersion < 2 || !h.apiVersion) throw new Error(getLang() === 'en'
      ? 'The backend needs updating for inherited assets. Fully quit Sea Flow Canvas and reopen the updated app.'
      : '当前后台尚未更新到素材继承版本，请完全退出 Sea Flow Canvas 后重新打开新版应用。');
  }
  let res;
  try {
    res = await projectFetch(ALPHA_API + '/api/m2/run', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ instruction, image, source, referenceMode, referenceContext, illustrationIds, style })
    });
  } catch { throw new Error(netError()); }
  const json = await res.json().catch(() => null);
  if (!res.ok || !json || !json.ok) {
    throw new Error((json && json.error) || ('后台 HTTP ' + res.status + '(npm run server 是否已启动?)'));
  }
  return {
    prompt: json.prompt || '',
    titles: json.titles || [],
    /* 后台已落盘存档时给本地 URL;否则降级为 alphamate 代理(M2 文件走 ?m2=1,约 24h 过期) */
    candidates: (json.candidates || []).map(c => ({ ...c, url: normalizeFileUrl(c.url ? ALPHA_API + c.url : ALPHA_API + '/api/file/' + c.id + '?m2=1&workflowId='+encodeURIComponent(c.workflowId||json.workflowId)) })),
    projectId: json.projectId,
    workflowId: json.workflowId,
    elapsedMs: json.elapsedMs,
    usage: json.usage || null,
    requestId: json.requestId || null,
    historyId: json.historyId || null
  };
}

/* 把可访问的图片 URL(本地存档 / 后台代理)拉回为 dataURL,供再次作为工作输入 */
export async function urlToDataURL(url) {
  const target = normalizeFileUrl(url);
  let res;
  try {
    res = await projectFetch(target);
  } catch {
    /* fetch 被拒:区分"后台不在"与"后台在但该地址不可达"(过期平台直链/畸形 URL),带上地址可自诊断 */
    const h = await health();
    throw new Error(h && h.ok
      ? (getLang() === 'en'
        ? 'Image address unreachable even though the backend is running (expired direct link or blocked URL): ' + target.slice(0, 140)
        : '后台运行中,但该图片地址无法访问(可能是过期的平台直链或被拦截):' + target.slice(0, 140))
      : netError());
  }
  if (!res.ok) throw new Error('图片拉取失败 HTTP ' + res.status);
  const blob = await res.blob();
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onerror = () => reject(new Error('图片读取失败'));
    reader.onload = () => resolve(reader.result);
    reader.readAsDataURL(blob);
  });
}

/* 历史记录:每次真实生成的落盘存档(output/history/) */
export async function listHistory() {
  try {
    const res = await projectFetch(ALPHA_API + '/api/history');
    const json = await res.json();
    if (!json || !json.ok) return [];
    return (json.items || []).map(item => ({
      ...item,
      candidates: (item.candidates || []).map(c => ({ ...c, url: String(c.url).startsWith('http') ? c.url : ALPHA_API + c.url })),
      refs: (item.refs || []).map(r => ({ ...r, url: String(r.url).startsWith('http') ? r.url : ALPHA_API + r.url }))
    }));
  } catch {
    return [];
  }
}
