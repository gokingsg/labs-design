import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {startWorkspace} from '../apps/server/src/server.mjs';
import {teamHubUrl} from '../packages/schema/team-calendar.mjs';

// T36：两台设备（两个独立数据目录的本机服务）通过团队中枢共享排期。
const event=(title,day)=>({title,url:'https://www.figma.com/design/example',description:'团队周会',start:day,end:day,
  type:'design',priority:'primary',color:'#cce3da',fromTime:'14:00',toTime:'15:00',participants:[]});

function client(workspace){
  const base='http://127.0.0.1:'+workspace.port;
  return async(path,method='GET',body)=>{
    const response=await fetch(base+path,{method,headers:{'content-type':'application/json',origin:base},body:body&&JSON.stringify(body)});
    const result=await response.json();
    return {status:response.status,body:result};
  };
}

// 另一台设备的缓存约 2.5 秒刷新一次，按页面轮询的方式等待同步。
async function until(api,check){
  let state;
  for(let attempt=0;attempt<25;attempt++){
    state=(await api('/api/state')).body;
    if(check(state))return state;
    await new Promise(ready=>setTimeout(ready,300));
  }
  return state;
}

test('团队中枢：加入码、主责权限、双端同步与离线提示',{timeout:60000},async()=>{
  const roots=await Promise.all([mkdtemp(join(tmpdir(),'labs-team-a-')),mkdtemp(join(tmpdir(),'labs-team-b-'))]);
  const renderer=resolve('apps/renderer/dist');
  let a,b;
  try{
    a=await startWorkspace({root:roots[0],renderer,webAccount:false});
    b=await startWorkspace({root:roots[1],renderer,webAccount:false});
    const apiA=client(a), apiB=client(b);

    const hosted=await apiA('/api/team/host','POST',{name:'主持人'});
    assert.equal(hosted.status,201);
    assert.equal(hosted.body.mode,'host');
    assert.match(hosted.body.joinCode,/^[A-Z0-9]{6}$/);
    const hubUrl=hosted.body.hubUrl;
    assert.match(hubUrl,/^http:\/\/127\.0\.0\.1:462[0-5]$/);

    // 页面状态不暴露令牌。
    const stateA=(await apiA('/api/state')).body;
    assert.equal(JSON.stringify(stateA).includes('token'),false);

    assert.equal((await apiB('/api/team/join','POST',{hubUrl,code:'WRONG1',name:'成员乙'})).status,403);
    const outside=await apiB('/api/team/join','POST',{hubUrl:'http://example.com:4620',code:hosted.body.joinCode,name:'成员乙'});
    assert.equal(outside.status,422,JSON.stringify(outside.body));
    const joined=await apiB('/api/team/join','POST',{hubUrl,code:hosted.body.joinCode.toLowerCase(),name:'成员乙'});
    assert.equal(joined.status,201,JSON.stringify(joined.body));
    assert.equal(joined.body.member.name,'成员乙');

    const created=await apiA('/api/calendar','POST',{...event('品牌发布评审','2026-12-03'),owner:'伪造的主责'});
    assert.equal(created.status,201,JSON.stringify(created.body));
    assert.equal(created.body.owner,'主持人');
    const seen=await until(apiB,state=>state.events.length===1);
    assert.deepEqual(seen.events.map(item=>item.title),['品牌发布评审']);
    assert.deepEqual((await until(apiB,state=>state.team.members?.length===2)).team.members.map(item=>item.name).sort(),['主持人','成员乙'].sort());

    // 非主责不能修改或删除；主责的修改带旧版本号会冲突。
    assert.equal((await apiB('/api/calendar/'+created.body.id,'PUT',{...created.body,title:'被改'})).status,403);
    assert.equal((await apiB('/api/calendar/'+created.body.id,'DELETE')).status,403);
    const second=await apiB('/api/calendar','POST',{...event('官网首屏','2026-12-04'),participants:['主持人']});
    assert.equal(second.body.owner,'成员乙');
    const both=(await until(apiA,state=>state.events.length===2)).events.map(item=>item.title).sort();
    assert.deepEqual(both,['品牌发布评审','官网首屏'].sort());
    const updated=await apiA('/api/calendar/'+created.body.id,'PUT',{...created.body,title:'品牌发布评审 · 二稿'});
    assert.equal(updated.status,201);
    assert.equal((await apiA('/api/calendar/'+created.body.id,'PUT',{...created.body,title:'旧版本'})).status,409);

    // 浏览器不能绕过本机服务直接访问中枢。
    const direct=await fetch(hubUrl+'/team/events',{headers:{origin:'http://evil.test'}});
    assert.equal(direct.status,403);

    // 主持人停止共享后，成员看到明确的同步中断，并保留最近一次的排期。
    await apiA('/api/team/leave','POST');
    let offline;
    for(let attempt=0;attempt<20&&!offline?.team.error;attempt++){
      await new Promise(ready=>setTimeout(ready,400));
      offline=(await apiB('/api/state')).body;
    }
    assert.match(offline.team.error,/无法连接团队中枢/);
    assert.equal(offline.events.length,2);
    assert.equal((await apiA('/api/state')).body.team.mode,'off');
  }finally{
    await a?.close();await b?.close();
    await Promise.all(roots.map(root=>rm(root,{recursive:true,force:true})));
  }
});

test('团队地址只允许局域网与登记端口',()=>{
  assert.equal(teamHubUrl('http://192.168.1.20:4620/'),'http://192.168.1.20:4620');
  assert.equal(teamHubUrl('http://design-mac.local:4621'),'http://design-mac.local:4621');
  for(const bad of ['https://192.168.1.20:4620','http://8.8.8.8:4620','http://192.168.1.20:80','http://192.168.1.20:4620/path','http://user:x@10.0.0.2:4620'])
    assert.throws(()=>teamHubUrl(bad),/局域网/);
});
