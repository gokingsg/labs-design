import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp,readFile,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {chromium} from 'playwright';
import {startWorkspace} from '../apps/server/src/server.mjs';

const routes = {
  projects:'项目与工作区',calendar:'工作日历',project:'设计开放日',tasks:'任务记录',
  inspiration:'灵感与模板',capture:'网页捕获',assets:'项目素材',style:'风格库',
  result:'任务不可用',
  website:'白模编排',documents:'项目文档',export:'交付与导出',service:'服务连接',
  settings:'工作区设置',account:'账号与授权'
};

test('网页入口、风格应用、文档保存、双窗口日历、通知与本地交接文件', {timeout:90000},async()=>{
  const root=await mkdtemp(join(tmpdir(),'labs-web-surfaces-'));
  let browser,service;
  try{
    service=await startWorkspace({root,renderer:resolve('apps/renderer/dist')});
    const base='http://127.0.0.1:'+service.port;
    browser=await chromium.launch();
    const context=await browser.newContext({permissions:['clipboard-read','clipboard-write']});
    const page=await context.newPage(),errors=[];
    page.setDefaultTimeout(6000);
    page.on('pageerror',error=>errors.push(error.message));
    const button=name=>page.getByRole('button',{name,exact:true});
    const heading=name=>page.getByRole('heading',{name,exact:true}).waitFor();
    const show=async route=>{await page.goto(base+'/#'+route);await heading(routes[route]);};
    const state=async()=>(await fetch(base+'/api/state')).json();

    for(const route of Object.keys(routes))await show(route);
    // T38：应用库由原 Studio 在同源 iframe 中承载。
    await page.goto(base+'/#apps');
    await page.frameLocator('iframe.node-canvas-frame').getByRole('heading',{name:'应用库',exact:true}).waitFor();
    await show('documents');
    await page.getByLabel('文档正文').fill('本机验收用设计说明');
    await button('保存文档').click();
    await page.getByText('项目文档已保存。').waitFor();
    await button('对照当前设计').click();
    await heading('设计对照');
    await page.reload();
    await heading('项目文档');
    assert.equal(await page.getByLabel('文档正文').inputValue(),'本机验收用设计说明');

    await show('style');
    assert.equal(await page.locator('.visual-style-card img').count(),50);
    await page.locator('.visual-style-card img').evaluateAll(images=>Promise.all(images.map(image=>image.decode())));
    await button('移动应用').click();
    assert.ok(await page.locator('.visual-style-card').count()>0);
    await button('全部').click();
    await page.getByRole('searchbox',{name:'搜索风格'}).fill('Apple');
    const card=page.locator('.visual-style-card').first();
    await card.getByRole('button',{name:/^收藏 /}).click();
    await button('收藏').click();
    await card.getByRole('button',{name:/^查看 /}).click();
    await button('风格规则').click();
    await heading('使用规则');
    await button('DESIGN.md').click();
    await button('复制给 Agent').click();
    const source=await readFile(resolve('apps/renderer/public/styles/apple-gallery-web.md'),'utf8');
    assert.equal(await page.locator('.style-source-sheet pre').innerText(),source);
    assert.equal(await page.evaluate(()=>navigator.clipboard.readText()),source);
    await button('应用到当前项目').click();
    await heading('白模编排');
    assert.equal((await state()).projects[0].style,'apple-gallery-web');

    await show('inspiration');
    assert.equal(await page.locator('.visual-reference-card').count(),27);
    await page.getByRole('searchbox',{name:'搜索参考或模板'}).fill('Apple');
    await button('查看参考要点').first().click();
    await page.getByRole('dialog').waitFor();
    await button('关闭').click();
    await page.getByRole('searchbox',{name:'搜索参考或模板'}).fill('');
    await button('项目模板').click();
    await page.locator('.visual-card-button').first().click();
    await button('添加到当前项目结构').click();
    await heading('白模编排');
    assert.ok((await state()).projects[0].sections.length>0);

    await show('settings');
    await button('数据').click();
    await button('复制目录路径').click();
    assert.equal(await page.evaluate(()=>navigator.clipboard.readText()),root);
    await show('service');
    // 专业工作台使用的 Alpha 项目，写入画板同源存储。
    await page.getByRole('combobox',{name:/Alpha 项目/}).selectOption('4336');
    await page.getByText(/专业工作台将使用/).waitFor();
    assert.equal(await page.evaluate(()=>localStorage.getItem('sea-flow-alpha-project')),'4336');
    await button('服务诊断').click();
    await button('检查本机服务').click();
    await page.getByText('本机服务正常。').waitFor();

    await show('calendar');
    await button('使用本机日历').click();
    const other=await context.newPage();
    await other.goto(base+'/#calendar');
    await other.getByRole('button',{name:'周会演示'}).waitFor();
    await button('登记外部项目').click();
    await page.getByLabel('项目名称').fill('本机测试评审');
    await page.getByLabel('项目链接').fill('https://www.figma.com/');
    await page.getByLabel('项目介绍').fill('本机双窗口会议演示');
    await page.getByLabel('日历类型').selectOption('meeting');
    await page.getByLabel('主次').selectOption('secondary');
    await page.getByLabel('自定义颜色').fill('#ddeeff');
    await page.getByPlaceholder('@ 成员姓名').fill('测试成员');
    await button('添加').click();
    await button('保存排期').click();
    await other.getByRole('button',{name:'测试成员的日历'}).click();
    const otherCard=other.getByRole('button',{name:/本机测试评审/}).first();
    await otherCard.waitFor();
    assert.match(await otherCard.innerText(),/次排/);
    assert.match(await otherCard.innerText(),/参与的会议/);
    const [event]=(await state()).events;
    assert.equal(event.color,'#ddeeff');
    await button('通知').click();
    await page.getByRole('dialog').getByText('本机测试评审已保存到本机日历').waitFor();
    await button('全部标为已读').click();
    await button('全部标为已读').waitFor({state:'hidden'});
    assert.ok((await state()).notices.every(item=>item.read));
    await button('关闭通知').click();
    await other.close();

    // T39：旧编辑器地址统一进入专业工作台；Alpha 在线交接由画板「封装为应用 → Alpha 在线前端」完成。
    for(const legacy of ['canvas?workflow=presentation','canvas/presentation','canvas?workflow=fusion']){
      await page.goto(base+'/#'+legacy);
      await page.waitForFunction(()=>location.hash==='#canvas');
      await page.frameLocator('iframe.node-canvas-frame').locator('.react-flow__node').first().waitFor({timeout:20000});
    }
    for(const removed of ['/api/graphs/x/fusion','/api/studio','/api/runs','/api/handoff'])
      assert.equal((await fetch(base+removed,{method:'POST',headers:{origin:base,'content-type':'application/json'},body:'{}'})).status,404,removed);
    assert.deepEqual(errors,[]);
  }finally{await browser?.close();await service?.close();await rm(root,{recursive:true,force:true});}
});
