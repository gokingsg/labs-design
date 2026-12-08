import {spawn} from 'node:child_process';
import {once} from 'node:events';
import {mkdtemp,rm} from 'node:fs/promises';
import {join,resolve} from 'node:path';
import {tmpdir} from 'node:os';
import {setTimeout as wait} from 'node:timers/promises';
import assert from 'node:assert/strict';

const root=await mkdtemp(join(tmpdir(),'labs-desktop-'));
const binary=resolve('dist/Labs Design.app/Contents/MacOS/Electron');
const child=spawn(binary,[],{env:{...process.env,LABS_DATA_ROOT:root},stdio:['ignore','pipe','pipe']});
let log='';
let port;
const finished=once(child,'exit');
child.stdout.on('data',chunk=>{log+=chunk;});
child.stderr.on('data',chunk=>{log+=chunk;});

try {
  for(let attempt=0;attempt<80;attempt++){
    port=/http:\/\/127\.0\.0\.1:(46\d\d)/.exec(log)?.[1];
    if(port&&log.includes('窗口已加载')||child.exitCode!==null)break;
    await wait(150);
  }
  assert.ok(port,log||'服务未启动');
  assert.match(log,/窗口已加载/);
  const origin=`http://127.0.0.1:${port}`;
  const health=await fetch(origin+'/api/health');
  assert.deepEqual(await health.json(),{ok:true,port:Number(port)});
  const windowHtml=await fetch(origin+'/');
  assert.match(await windowHtml.text(),/<title>Labs Design<\/title>/);
  const state=await fetch(origin+'/api/state').then(result=>result.json());
  assert.equal(state.dataRoot,root);
  const project=state.projects[0];
  const path='/api/projects/'+project.id;
  const headers={Origin:origin,'Content-Type':'application/json'};
  const saved=await fetch(origin+path,{method:'PUT',headers,body:JSON.stringify({...project,sections:[
    {id:'hero',kind:'hero',title:'桌面打包验收',body:'站点来自实际模块'}
  ]})});
  assert.equal(saved.status,200);
  const generated=await fetch(origin+path+'/render',{method:'POST',headers});
  const rendered=await generated.json();
  assert.equal(generated.status,201,rendered.message);
  assert.deepEqual(rendered.website.widths,[1440,375]);
  assert.ok(rendered.website.checks.every(check=>check.passed));
  console.log(`macOS 应用冷启动通过。服务端口 ${port}，窗口与打包模块可用，双宽渲染通过。`);
  child.kill('SIGTERM');
  const exit=await Promise.race([finished,wait(9000,undefined,{ref:false}).then(()=>null)]);
  assert.ok(exit,'桌面进程未在期限内退出');
  await assert.rejects(()=>fetch(origin+'/api/health'),/fetch failed/);
  console.log('退出后本机服务已关闭。');
} finally {
  if(child.exitCode===null&&child.signalCode===null){child.kill('SIGKILL');await finished.catch(()=>{});}
  await rm(root,{recursive:true,force:true});
}
