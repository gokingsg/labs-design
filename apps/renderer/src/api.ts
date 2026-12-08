export async function api<T>(path:string, method='GET', value?:unknown, headers?:HeadersInit):Promise<T> {
  const binary = value instanceof File;
  const response = await fetch(path, {
    method,
    headers: binary ? headers : {...headers,...(value === undefined ? {} : {'Content-Type':'application/json'})},
    body: value === undefined ? undefined : binary ? value : JSON.stringify(value)
  });
  if (!response.ok) {
    const info = await response.json().catch(()=>({}));
    throw new Error(info.message || '本机服务暂时无法连接。');
  }
  return response.json() as Promise<T>;
}

export async function openExternal(raw:string) {
  const url = new URL(raw);
  if (!['https:','http:'].includes(url.protocol) || url.username || url.password) throw new Error('请输入有效的网页链接。');
  if (window.labs) await window.labs.openExternal(url.href);
  else window.open(url.href,'_blank','noopener,noreferrer');
}

export function downloadJson(filename:string,value:unknown) {
  const url=URL.createObjectURL(new Blob([JSON.stringify(value,null,2)],{type:'application/json'}));
  const anchor=document.createElement('a');
  anchor.href=url;
  anchor.download=filename;
  anchor.click();
  window.setTimeout(()=>URL.revokeObjectURL(url),1000);
}

export const message = (error:unknown) => error instanceof Error ? error.message : '操作暂时无法完成。';

export async function changeAccount(action:'login'|'logout'|'cancel') {
  if (window.labs) return window.labs.account(action);
  const tab = action === 'login' ? window.open('about:blank', '_blank') : null;
  if (tab) {
    tab.opener = null;
    tab.document.title = 'Alpha 登录';
    tab.document.body.textContent = '正在连接 Alpha 身份认证…';
  }
  try {
    const result = await api<{authorizationUrl?:string}>('/api/account/'+action,'POST');
    if (!result.authorizationUrl) { tab?.close(); return; }
    const url = new URL(result.authorizationUrl);
    if (url.origin !== 'https://ai.insea.io' || url.pathname !== '/webapi/seaauth/login') {
      throw new Error('授权地址无效，请重新登录。');
    }
    if (tab && !tab.closed) tab.location.replace(url.href);
    else if (!tab) window.location.assign(url.href);
  } catch (error) {
    tab?.close();
    throw error;
  }
}
