/* Labs Design（T38）联动桥：画板以同源 iframe 嵌在 Labs 里，直接调用 Labs 本机服务的接口。
 * - 项目：iframe 地址带 ?project=<Labs 项目 id>，画板草稿按项目分别保存。
 * - 素材：输入节点可从「项目素材」选图；结果可存入项目素材。
 * - 任务：节点真实执行时在「任务记录」登记，完成后候选图作为任务结果，可在结果页采用。
 * - 导航与提示：通过 postMessage 请 Labs 外壳切换页面或显示提示。
 * 独立打开（没有 project 参数）时以上联动全部关闭，画板行为与源项目一致。 */
const params = new URLSearchParams(globalThis.location?.search || '');
export const labsProjectId = params.get('project') || '';
export const embedded = Boolean(labsProjectId) && globalThis.window?.parent !== globalThis.window;

async function request(path, options = {}) {
  const response = await fetch(path, options);
  const result = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(result.message || result.error || '请求失败（HTTP ' + response.status + '）');
  return result;
}
const json = (path, method, body) => request(path, {method, headers: {'Content-Type': 'application/json'}, body: body === undefined ? undefined : JSON.stringify(body)});

export function labsNavigate(page) {
  if (embedded) window.parent.postMessage({type: 'labs:navigate', page}, location.origin);
}
export function labsNotice(text) {
  if (embedded) window.parent.postMessage({type: 'labs:notice', text}, location.origin);
}

let stateCache = null;
export async function labsState(force = false) {
  if (!embedded) return null;
  if (!force && stateCache && Date.now() - stateCache.at < 3000) return stateCache.value;
  const value = await request('/api/state');
  stateCache = {at: Date.now(), value};
  return value;
}
export async function labsProject() {
  const state = await labsState();
  return state?.projects.find(item => item.id === labsProjectId) || null;
}
export async function projectAssets() {
  const state = await labsState(true);
  return (state?.assets || []).filter(item => item.projectId === labsProjectId && item.adopted);
}
export const assetUrl = id => '/media/assets/' + encodeURIComponent(id);

function blobToDataURL(blob) {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(reader.result);
    reader.onerror = () => reject(reader.error);
    reader.readAsDataURL(blob);
  });
}
export async function assetDataURL(id) {
  const response = await fetch(assetUrl(id));
  if (!response.ok) throw new Error('素材读取失败。');
  return blobToDataURL(await response.blob());
}

/** 把画板里的一张图片（结果候选、预览）存入当前 Labs 项目的素材。 */
export async function saveToAssets(url, name) {
  if (!embedded) throw new Error('只在 Labs 中可存入项目素材。');
  const response = await fetch(url);
  if (!response.ok) throw new Error('图片读取失败。');
  const blob = await response.blob();
  const type = ['image/png', 'image/jpeg', 'image/webp'].includes(blob.type) ? blob.type : '';
  if (!type) throw new Error('只能存入 PNG、JPEG 或 WebP 图片。');
  const saved = await request('/api/assets', {method: 'POST', body: blob,
    headers: {'Content-Type': type, 'X-Project-Id': labsProjectId, 'X-File-Name': encodeURIComponent(String(name || '画板结果').slice(0, 120))}});
  stateCache = null;
  labsNotice('已存入项目素材：' + saved.name);
  return saved;
}

/** 在 Labs「任务记录」登记一次节点真实执行。 */
export const canvasJobs = {
  async start(name, node) {
    if (!embedded) return null;
    return (await json('/api/canvas-jobs', 'POST', {projectId: labsProjectId, name, node})).id;
  },
  async finish(id, {status, error, candidates}) {
    if (!embedded || !id) return;
    await json('/api/canvas-jobs/' + encodeURIComponent(id), 'PUT', {status, error, candidates});
  }
};
