import test from 'node:test';
import assert from 'node:assert/strict';
import {setTimeout as wait} from 'node:timers/promises';
import {createWebAccount} from '../apps/server/src/alpha/web-account.mjs';

test('官方拒绝创建会话时，网页版保留拒绝原因且可重试',async()=>{
  let account;
  const auth=createWebAccount(value=>{account=value;},{
    fetchImpl:async()=>new Response('Forbidden',{status:403})
  });
  try{
    await wait(0);
    for(let i=0;i<2;i++){
      await assert.rejects(auth.handle('login'),{status:403,message:/HTTP 403/});
      assert.equal(account.status,'signedOut');
      assert.equal(account.issue,'accessDenied');
    }
  }finally{await auth.close();}
});

test('网页版授权夹具：合并同时发起的登录，支持取消、重试、会话过期',async()=>{
  let account, snapshot, starts=0, allowed=false;
  const auth=createWebAccount((state,credentials)=>{account=state;snapshot=credentials;},{
    pollInterval:5, timeout:3000, fetchImpl:async (url,options)=>{
      if(url.endsWith('/signin/session')){
        starts++;
        return Response.json({data:null,token:'fixture-poll',oneTimeToken:'fixture-authorize'});
      }
      if(url.endsWith('/poll'))return allowed
        ?Response.json({state:'AUTHENTICATED'},{headers:{'Set-Cookie':'session=fixture-session; HttpOnly'}})
        :Response.json({state:'AUTHENTICATING'});
      assert.equal(new Headers(options.headers).get('cookie'),'session=fixture-session');
      return Response.json({profile:{name:'本机验收账号'}});
    }
  });
  try{
    await wait(0);
    const [a,b]=await Promise.all([auth.handle('login'),auth.handle('login')]);
    assert.deepEqual(a,b);
    assert.equal(starts,1);
    assert.deepEqual(Object.keys(a),['authorizationUrl']);
    assert.equal(new URL(a.authorizationUrl).origin,'https://ai.insea.io');
    await auth.handle('cancel');
    assert.equal(account.status,'signedOut');
    await auth.handle('login');
    allowed=true;
    for(let i=0;i<100&&account.status!=='signedIn';i++)await wait(5);
    assert.equal(account.profile?.name,'本机验收账号');
    assert.equal(snapshot.session,'fixture-session');
    assert.ok(!JSON.stringify(account).includes('fixture-session'));
    auth.expired(snapshot.revision);
    await wait(0);
    assert.equal(account.status,'signedOut');
    assert.equal(snapshot.session,null);
  }finally{await auth.close();}
});
