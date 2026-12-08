import loginModule from '../../../desktop/src/alpha/alpha-login.cjs';
import {problem} from '../store.mjs';

// The local web service owns the session. Only the one-time authorization URL
// goes to the browser. Reloading or opening another tab keeps the same session.
export function createWebAccount(onChange, options = {}) {
  let opening = null;
  let authorize = null;
  const login = loginModule.createAlphaLogin({
    ...options,
    storage: {read: async () => null, write: async () => {}, clear: async () => {}},
    openBrowser(url) { authorize?.(url); },
    onChange
  });
  void login.restore();

  async function handle(action) {
    if (action === 'cancel') return {account: await login.cancel()};
    if (action === 'logout') return {account: await login.logout()};
    if (login.state().status === 'signedIn') return {account: login.state()};
    if (!opening) {
      const ready = Promise.withResolvers();
      authorize = ready.resolve;
      const finished = login.login().then(() => null);
      opening = Promise.race([ready.promise, finished]);
      void finished.finally(() => { opening = null; authorize = null; });
    }
    const authorizationUrl = await opening;
    if (!authorizationUrl) {
      const issue = login.state().issue;
      if (issue === 'accessDenied') throw problem(403, 'Alpha 拒绝了本次授权请求（HTTP 403）。');
      if (issue === 'timeout') throw problem(504, 'Alpha 授权已超时，请重试。');
      if (!issue) throw problem(409, '本次授权已取消。');
      throw problem(502, '未能连接 Alpha 授权服务，请稍后重试。');
    }
    return {authorizationUrl};
  }

  return {handle, expired: login.expired, close: login.cancel};
}
