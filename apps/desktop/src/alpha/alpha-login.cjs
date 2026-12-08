const {setTimeout: wait} = require('node:timers/promises');

const ALPHA = 'https://ai.insea.io';
const COOKIE = /^[\x21\x23-\x2b\x2d-\x3a\x3c-\x5b\x5d-\x7e]{1,16384}$/;
const failure = code => Object.assign(new Error(code), {code});

function sessionCookie(headers) {
  for (const value of headers.getSetCookie()) {
    const candidate = /^\s*session=([^;]*)/.exec(value)?.[1];
    if (candidate && COOKIE.test(candidate)) return candidate;
  }
  return null;
}

function createAlphaLogin({storage,openBrowser,onChange = () => {},fetchImpl = fetch,pollInterval = 1500,timeout = 180000}) {
  let state = {status:'restoring',profile:null};
  let session = null;
  let revision = 0;
  let attempt = null;
  let operation = null;

  function change(status, profile = null, issue = null) {
    state = {status,profile,issue};
    onChange(state, snapshot());
    return state;
  }

  function snapshot() { return {session,revision}; }
  function accept(value, profile, issue = null) {
    session = value;
    revision++;
    return change('signedIn',profile,issue);
  }

  async function request(path, options, signal) {
    const deadline = AbortSignal.timeout(12000);
    return fetchImpl(ALPHA+path,{...options,redirect:'error',signal:signal ? AbortSignal.any([signal,deadline]) : deadline});
  }

  async function profileFor(value, signal) {
    if (!COOKIE.test(value)) throw failure('expired');
    const response = await request('/webapi/profile',{
      headers:{Accept:'application/json',Cookie:'session='+value}
    },signal);
    if ([401,403].includes(response.status)) throw failure('expired');
    if (!response.ok) throw failure('unavailable');
    const {profile} = await response.json();
    if (!profile || ![profile.id,profile.name,profile.email].some(Boolean)) throw failure('unavailable');
    return {name:String(profile.name || profile.email || 'Alpha').slice(0,160)};
  }

  async function post(route, signal, data) {
    const response = await request('/webapi/signin/session'+route,{
      method:'POST',
      headers:{Accept:'application/json',...(data ? {'Content-Type':'application/json'} : {})},
      body:data ? JSON.stringify(data) : undefined
    },signal);
    if (response.status === 403) throw failure('accessDenied');
    if (!response.ok) throw failure('unavailable');
    return {response,data:await response.json()};
  }

  async function restore() {
    try {
      const saved = await storage.read();
      if (saved) return accept(saved,await profileFor(saved));
      return change('signedOut');
    } catch (error) {
      if (error.code === 'expired') {
        await storage.clear().catch(()=>{});
        return change('signedOut',null,'expired');
      }
      return change('signedOut',null,error.code === 'ENOENT' ? null : 'restoreFailed');
    }
  }

  function login() {
    if (operation || state.status !== 'signedOut') return operation || Promise.resolve(state);
    const controller = new AbortController();
    attempt = controller;
    const signal = AbortSignal.any([controller.signal,AbortSignal.timeout(timeout)]);
    change('waiting');
    operation = (async () => {
      try {
        const {data:{token,oneTimeToken}} = await post('',signal);
        if (typeof token !== 'string' || !token || typeof oneTimeToken !== 'string' || !oneTimeToken) {
          throw failure('unavailable');
        }
        signal.throwIfAborted();
        await openBrowser(ALPHA+'/webapi/seaauth/login?token='+encodeURIComponent(oneTimeToken));
        for (;;) {
          signal.throwIfAborted();
          const {response,data} = await post('/poll',signal,{token});
          if (data.state === 'AUTHENTICATING') {
            await wait(pollInterval,undefined,{signal});
            continue;
          }
          const value = data.state === 'AUTHENTICATED' && sessionCookie(response.headers);
          if (!value) throw failure('unavailable');
          const profile = await profileFor(value,signal);
          signal.throwIfAborted();
          let issue = null;
          try { await storage.write(value); }
          catch { issue = 'sessionOnly'; }
          if (signal.aborted) {
            if (!issue) await storage.clear().catch(()=>{});
            signal.throwIfAborted();
          }
          return accept(value,profile,issue);
        }
      } catch (error) {
        const issue = controller.signal.aborted ? null : signal.aborted ? 'timeout' :
          ['accessDenied','expired'].includes(error.code) ? error.code : 'unavailable';
        return change('signedOut',null,issue);
      } finally {
        attempt = null;
        operation = null;
      }
    })();
    return operation;
  }

  function cancel() {
    attempt?.abort();
    return operation || Promise.resolve(state);
  }

  async function logout(issue = null) {
    if (attempt) await cancel();
    session = null;
    revision++;
    change('signingOut');
    try { await storage.clear(); }
    catch { return change('signedOut',null,'clearFailed'); }
    return change('signedOut',null,issue);
  }

  function expired(observedRevision) {
    if (session && observedRevision === revision) void logout('expired');
  }

  return {restore,login,cancel,logout,expired,snapshot,state:()=>state};
}

module.exports = {createAlphaLogin};
