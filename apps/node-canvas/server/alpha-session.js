import {readWorkflowStream} from './workflow-stream.js';

const ALPHA = 'https://ai.insea.io';
const validWorkflow = value => /^\d{1,12}$/.test(String(value||''));
const validCookie = value => typeof value === 'string' && /^[\x21\x23-\x2b\x2d-\x3a\x3c-\x5b\x5d-\x7e]{1,16384}$/.test(value);
const accessErrors = {
  accountExpired:['Alpha 登录已过期，请重新登录。',401],
  webAppDisabled:['此工作流尚未开放 Alpha 账号访问，请联系管理员或导入授权配置。',403],
  accountDenied:['当前 Alpha 账号没有此工作流的访问权限。',403],
  noPublishedVersion:['此工作流没有可运行的已发布版本。',409],
  unreachable:['暂时无法连接 Alpha，请重试。',502]
};
const accessError = status => {
  const [message,httpStatus] = accessErrors[status] || accessErrors.unreachable;
  return Object.assign(new Error(message),{status:httpStatus,code:status});
};

function latestVersion(versions) {
  if (!Array.isArray(versions)) return null;
  const published = versions.filter(item=>/^\d+(?:\.\d+){0,3}$/.test(String(item?.version ?? '')));
  published.sort((a,b)=>Number(b.id||0)-Number(a.id||0));
  return published.length ? String(published[0].version) : null;
}

export function createAlphaSession({fetchImpl=fetch,onExpired=()=>{}}={}) {
  let account = {session:null,revision:0};
  const cache = new Map();
  function update(next) {
    if (!Number.isSafeInteger(next?.revision) || next.revision < account.revision) return;
    const session = validCookie(next.session) ? next.session : null;
    if (next.revision === account.revision && session === account.session) return;
    account = {session,revision:next.revision};
    cache.clear();
  }
  function credential(workflowId) {
    return account.session && validWorkflow(workflowId)
      ? {kind:'alphaAccount',workflowId:String(workflowId),revision:account.revision} : null;
  }
  function signedIn() { return Boolean(account.session); }
  function active(credential) {
    return account.session && account.revision === credential.revision;
  }
  function expire(credential) {
    if (!active(credential)) return;
    update({session:null,revision:credential.revision});
    onExpired(credential.revision);
  }

  async function request(relative, options, credential) {
    if (!active(credential)) throw accessError('accountExpired');
    const headers = new Headers(options.headers);
    headers.delete('authorization');
    headers.set('cookie','session='+account.session);
    const response = await fetchImpl(ALPHA+relative,{...options,headers,redirect:'manual'});
    if (response.status === 401) expire(credential);
    return response;
  }

  async function resolveAccess(credential) {
    if (!active(credential)) return {status:'accountExpired'};
    try {
      const response = await request('/webapi/app/workflows/'+credential.workflowId+'?webapp=true',{
        headers:{Accept:'application/json'},signal:AbortSignal.timeout(10000)
      },credential);
      const body = await response.json().catch(()=>({}));
      if (response.status === 401) return {status:'accountExpired'};
      if (body.error?.code === 'WORKFLOW_APP_DISABLED') return {status:'webAppDisabled'};
      if (response.status === 403) return {status:'accountDenied'};
      if (!response.ok) return {status:'unreachable'};
      const version = latestVersion(body.versions);
      return version ? {status:'accountAccepted',version} : {status:'noPublishedVersion'};
    } catch (error) {
      return {status:error.code === 'accountExpired' ? error.code : 'unreachable'};
    }
  }

  function check(credential, fresh=false) {
    if (!active(credential)) return Promise.resolve({status:'accountExpired'});
    const item = cache.get(credential.workflowId);
    if (!fresh && item && item.until > Date.now()) return item.value;
    const value = resolveAccess(credential);
    cache.set(credential.workflowId,{until:Date.now()+15000,value});
    return value;
  }

  async function fetchFor(path, init, credential) {
    if (!validWorkflow(credential.workflowId)) throw accessError('accountDenied');
    const url = new URL(path,ALPHA);
    const route = /^\/api\/workflows\/(\d+)\/(run|upload)$/.exec(url.pathname);
    const file = url.pathname === '/api/files' && url.searchParams.get('id');
    if ((route && route[1] !== credential.workflowId) || (!route && !file)) throw accessError('accountDenied');
    const prefix = '/webapi/app/workflows/'+credential.workflowId;
    const options = {signal:AbortSignal.timeout(120000),...init};
    if (file) {
      const result = await request(prefix+'/files?webapp=true&id='+encodeURIComponent(file),options,credential);
      const location = result.headers.get('location');
      if (location && [301,302,303,307,308].includes(result.status)) {
        const target = new URL(location,ALPHA);
        if (target.protocol !== 'https:' || target.username || target.password) throw accessError('unreachable');
        return fetchImpl(target,{method:'GET',signal:options.signal});
      }
      if (result.status === 401) throw accessError('accountExpired');
      return result;
    }
    const access = await check(credential);
    if (access.status !== 'accountAccepted') throw accessError(access.status);
    const upload = route[2] === 'upload';
    const stream = url.searchParams.get('stream') === 'true';
    const response = await request(prefix+(upload ? '/upload?webapp=true'
      : '/run/'+encodeURIComponent(access.version)+'?webapp=true&sse=true'),options,credential);
    if (response.status === 401) throw accessError('accountExpired');
    if (!upload && !stream && response.ok) {
      return Response.json({data:await readWorkflowStream(response)});
    }
    return response;
  }
  return {update,credential,signedIn,check,fetchFor};
}
