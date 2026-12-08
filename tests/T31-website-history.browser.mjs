import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {startWorkspace} from '../apps/server/src/server.mjs';

test('设计版本保留真实双宽成果和结构，恢复不会覆盖已有版本号',{timeout:50000},async()=>{
  const data=await mkdtemp(join(tmpdir(),'labs-website-history-'));
  const workspace=await startWorkspace({root:data,renderer:resolve('apps/renderer/dist')});
  try{
    const origin='http://127.0.0.1:'+workspace.port;
    const request=async(pathname,method='GET',payload)=>{
      const response=await fetch(origin+pathname,{method,headers:{Origin:origin,'Content-Type':'application/json'},
        ...(payload?{body:JSON.stringify(payload)}:{})});
      const result=await response.json();
      assert.ok(response.ok,result.message);
      return result;
    };
    const source=(await request('/api/state')).projects[0];
    const url='/api/projects/'+source.id;
    const first=await request(url,'PUT',{...source,sections:[{id:'hero',kind:'hero',title:'第一版标题',body:'活动首版介绍'}]});
    const rendered=await request(url+'/render','POST');
    assert.equal(rendered.website.version,1);
    const old=rendered.website.id;
    await request(url,'PUT',{...first,style:'green',sections:[{id:'hero',kind:'hero',title:'第二版标题',body:'修改后的介绍'}]});
    const second=await request(url+'/render','POST');
    assert.equal(second.website.version,2);
    const records=await request(url+'/website-versions');
    assert.deepEqual(records.map(item=>item.version),[2,1]);
    assert.equal(records[1].id,old);
    const restored=await request(url+'/website-versions/'+old+'/restore','POST',{expectedUpdatedAt:second.updatedAt});
    assert.equal(restored.sections[0].title,'第一版标题');
    assert.equal(restored.style,first.style);
    assert.equal(restored.website.version,1);
    assert.equal(restored.websiteVersion,2);
    assert.equal((await request(url+'/render','POST')).website.version,3);
  }finally{await workspace.close();await rm(data,{recursive:true,force:true});}
});
