import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {chromium} from 'playwright';
import {startWorkspace} from '../apps/server/src/server.mjs';

test('网页首页、真实模板新建、项目切换与浏览器授权入口', {timeout:65000},async()=>{
  const root=await mkdtemp(join(tmpdir(),'labs-web-home-'));
  let browser,service;
  try{
    service=await startWorkspace({root,renderer:resolve('apps/renderer/dist'),loginOptions:{
      pollInterval:20, fetchImpl:async url=>{
        if(url.endsWith('/signin/session'))return Response.json({token:'fixture-poll',oneTimeToken:'fixture-web-login'});
        return Response.json({state:'AUTHENTICATING'});
      }
    }});
    browser=await chromium.launch();
    const context=await browser.newContext({viewport:{width:1380,height:918}});
    await context.route('https://ai.insea.io/webapi/seaauth/login?**',route=>route.fulfill({contentType:'text/html',body:'<title>授权入口测试夹具</title>'}));
    const page=await context.newPage(),errors=[];
    page.on('pageerror',error=>errors.push(error.message));
    const base='http://127.0.0.1:'+service.port;
    const state=async()=> (await (await fetch(base+'/api/state')).json());
    const home=async()=>page.getByRole('heading',{name:'项目与工作区'}).waitFor();
    await page.goto(base);
    await home();
    assert.equal(await page.getByRole('button',{name:'我的项目',exact:true}).getAttribute('aria-current'),'page');
    assert.equal(await page.locator('.home-cover img').count(),4);
    await page.locator('.home-cover img').evaluateAll(images=>Promise.all(images.map(img=>img.decode())));
    await page.getByRole('button',{name:'使用品牌发布模板'}).click();
    await page.getByRole('button',{name:'取消',exact:true}).click();
    assert.equal((await state()).projects.length,1);
    await page.getByRole('button',{name:'使用品牌发布模板'}).click();
    await page.getByLabel('项目名称',{exact:true}).fill('展厅发布');
    await page.getByRole('button',{name:'创建项目',exact:true}).click();
    await page.getByRole('heading',{name:'白模编排',exact:true}).waitFor();
    const project=(await state()).projects.find(p=>p.name==='展厅发布');
    assert.equal(project.style,'apple-gallery-web');
    assert.deepEqual(project.sections.map(s=>s.kind),['hero','feature-section','cta']);
    assert.equal(project.mock,false);
    await page.getByRole('button',{name:'Labs Design',exact:true}).click();
    await home();
    await page.getByRole('searchbox',{name:'搜索项目'}).fill('展厅');
    assert.equal(await page.locator('.home-project-row').count(),1);
    await page.getByRole('button',{name:'打开项目 展厅发布'}).click();
    await page.getByRole('heading',{name:'展厅发布',exact:true}).waitFor();
    await page.reload();
    await page.getByRole('heading',{name:'展厅发布',exact:true}).waitFor();
    const nav=page.getByRole('navigation',{name:'工作区导航'});
    const sidebar=page.locator('.sidebar');
    assert.equal(await sidebar.getByRole('button',{name:/切换项目|当前项目/}).count(),0);
    const example=(await state()).projects.find(item=>item.id!==project.id);
    for(const current of [example,project]){
      await nav.getByRole('button',{name:'我的项目',exact:true}).click();
      await page.getByRole('button',{name:'打开项目 '+current.name,exact:true}).click();
      await nav.getByRole('button',{name:'项目文档',exact:true}).click();
      await page.getByRole('heading',{name:current.name,level:2,exact:true}).waitFor();
      // 专业工作台按项目加载各自的画板（iframe 地址带项目编号）。
      await nav.getByRole('button',{name:'专业工作台',exact:true}).click();
      await page.locator('iframe.node-canvas-frame[src*="project='+current.id+'"]').waitFor();
    }
    await page.getByRole('button',{name:'我的账号',exact:true}).click();
    const popup=context.waitForEvent('page');
    await page.getByRole('button',{name:'使用 Alpha 登录'}).click();
    const authTab=await popup;
    await authTab.waitForURL('https://ai.insea.io/webapi/seaauth/login?**');
    await authTab.close();
    await page.getByRole('button',{name:'取消登录'}).click();
    await page.getByRole('button',{name:'使用 Alpha 登录'}).waitFor();
    await page.goto(base+'/#canvas');
    await page.frameLocator('iframe.node-canvas-frame').locator('.react-flow').waitFor();
    await page.goto(base+'/#unknown');
    await home();
    assert.deepEqual(errors,[]);
  }finally{await browser?.close();await service?.close();await rm(root,{recursive:true,force:true});}
});
