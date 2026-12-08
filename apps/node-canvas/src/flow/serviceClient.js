import {projectFetch,selectedProject} from './projectSelection.js';
import { ALPHA_API, currentAssetOrigin } from './alphaClient.js';
export async function service(path, body) {
  let response;
  try { response = await projectFetch(ALPHA_API + path, body === undefined ? {} : {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)}); }
  catch { throw new Error('无法连接工作流服务，请重新打开新版应用或启动后台。'); }
  const result = await response.json().catch(()=>null);
  if (!response.ok || !result) throw Object.assign(new Error(result?.error || '工作流服务尚未更新，请退出并重新打开新版应用。'), {status:response.status});
  return result;
}
export function assetUrl(c) {return c.url ? (/^https?:|^data:/.test(c.url)?currentAssetOrigin(c.url):ALPHA_API+c.url) : ALPHA_API+'/api/file/'+c.id+'?workflowId='+encodeURIComponent(c.workflowId||'');}
export function assetSource(c) {return {fileId:c.id,workflowId:c.workflowId,historyId:c.historyId,file:c.file,...(c.provenance?{provenance:c.provenance}:{})};}
