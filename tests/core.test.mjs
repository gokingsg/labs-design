import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp, rm} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {tmpdir} from 'node:os';
import {captureUrl} from '../packages/capture/capture.mjs';
import {siteFiles} from '../packages/render/site.mjs';
import {startWorkspace, eventPatch} from '../apps/server/src/server.mjs';

test('排期校验实际日期、主责、成员去重与会议时间', () => {
  const event = {title:'开放日',url:'https://example.org',description:'开放日',start:'2026-12-01',end:'2026-12-02',
    type:'meeting',priority:'primary',color:'#cce3da',fromTime:'09:00',toTime:'11:00',owner:'替换姓名',participants:['周宁','周宁','林岚']};
  assert.deepEqual(eventPatch(event,'林岚').participants,['周宁']);
  assert.equal(eventPatch(event,'林岚').owner,'林岚');
  assert.throws(()=>eventPatch({...event,end:'2026-12-35'},'林岚'),/日期/);
  assert.throws(()=>eventPatch({...event,toTime:'08:00'},'林岚'),/结束时间/);
});
test('网站模板转义用户文本，采集仅允许公开网页地址', () => {
  const {html} = siteFiles({name:'<script>alert(1)</script>',sections:[{kind:'hero',title:'<设计>',body:'A & B'}]});
  assert.match(html,/&lt;script&gt;/);
  assert.match(html,/A &amp; B/);
  assert.doesNotMatch(html,/<script>/);
  assert.equal(captureUrl('https://example.org/demo').hostname,'example.org');
  for (const value of ['file:///etc/hosts','http://localhost','http://192.168.0.1','http://127.0.0.1:4600','https://u:p@example.org','https://[::1]/']) assert.throws(()=>captureUrl(value));
});
test('本机服务顺延已占用端口、保存记录并阻止无证据导出', async () => {
  const root=await mkdtemp(join(tmpdir(),'labs-core-'));
  let first, second;
  try {
    const renderer=resolve('apps/renderer/dist');
    first=await startWorkspace({root:join(root,'first'),renderer,ports:[4609,4610]});
    second=await startWorkspace({root:join(root,'second'),renderer,ports:[first.port,first.port===4609?4610:4609]});
    const origin=`http://127.0.0.1:${second.port}`;
    const call=(path, options={})=>fetch(origin+path, options);
    assert.notEqual(first.port,second.port);
    const {projects}=await (await call('/api/state')).json();
    assert.equal(projects[0].mock,true);
    const project=`/api/projects/${projects[0].id}`;
    assert.equal((await call(project+'/export',{method:'POST',headers:{Origin:'https://example.com'}})).status,403);
    const missing=await call(project+'/export',{method:'POST',headers:{Origin:origin}});
    assert.equal(missing.status,422);
    assert.match((await missing.json()).message,/1440.*375/);
    const state=await (await call('/api/state')).json();
    assert.equal(state.exports[0].status,'failed');
  } finally {
    await first?.close();await second?.close();
    await rm(root,{recursive:true,force:true});
  }
});
