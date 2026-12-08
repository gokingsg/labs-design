import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp,readdir,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {chromium} from 'playwright';
import {startWorkspace} from '../apps/server/src/server.mjs';

// T37：专业工作台使用原 node-canvas 画板。测试不读真实凭证，不调用 Alpha。
test('专业工作台嵌入原画板：Labs 构型界面、按项目保存、任务登记、模板与素材联动、发布到应用库',{timeout:120000},async()=>{
  const root=await mkdtemp(join(tmpdir(),'labs-node-canvas-'));
  process.env.LABS_NODE_CANVAS_SOURCE_ENV=join(root,'no-credentials.env');
  let service,browser;
  try{
    service=await startWorkspace({root,renderer:resolve('apps/renderer/dist'),webAccount:false});
    const base='http://127.0.0.1:'+service.port;

    // 页面嵌入策略：只有画板页允许被同源嵌入。
    const framePolicy=async path=>(await fetch(base+path)).headers.get('content-security-policy');
    assert.match(await framePolicy('/node-canvas.html'),/frame-ancestors 'self'/);
    assert.match(await framePolicy('/'),/frame-ancestors 'none'/);

    // 后台由 Labs 拉起并代理；跨站请求在 Labs 这一层就被拒绝。
    const runtime=await (await fetch(base+'/node-canvas/api/runtime')).json();
    assert.equal(runtime.service,'sea-flow-canvas');
    assert.equal((await fetch(base+'/node-canvas/api/runtime',{headers:{origin:'http://evil.test'}})).status,403);

    browser=await chromium.launch();
    const page=await browser.newPage({viewport:{width:1440,height:900}});
    const errors=[];
    page.on('pageerror',error=>errors.push(error.message));
    const nav=name=>page.getByRole('navigation',{name:'工作区导航'}).getByRole('button',{name,exact:true});
    const state=async()=>(await fetch(base+'/api/state')).json();
    const post=(path,body)=>fetch(base+path,{method:'POST',headers:{'content-type':'application/json',origin:base},body:JSON.stringify(body)});
    const first=(await state()).projects[0];
    const second=await (await post('/api/projects',{name:'第二个项目',brief:''})).json();
    const png=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==','base64');
    await fetch(base+'/api/assets',{method:'POST',headers:{'content-type':'image/png','x-project-id':first.id,'x-file-name':encodeURIComponent('展台参考'),origin:base},body:png});
    await page.goto(base);
    await page.getByRole('button',{name:'打开项目 '+first.name,exact:true}).click();
    await nav('专业工作台').click();
    const canvas=page.frameLocator('iframe.node-canvas-frame');
    await canvas.locator('.react-flow__node').first().waitFor({timeout:20000});
    assert.equal(await canvas.locator('.react-flow__node').count(),3);
    assert.equal(await canvas.locator('.react-flow__edge').count(),2);

    // T38：按 Figma 专业画布构型——工具栏、常驻节点库、节点属性；去掉状态栏、语言切换与「工作室」入口。
    await canvas.getByRole('heading',{name:'专业工作台',exact:true}).waitFor();
    for(const name of ['模拟试跑','运行历史','更多','封装为应用'])await canvas.getByRole('button',{name:new RegExp(name)}).first().waitFor();
    await canvas.getByRole('complementary',{name:'节点库'}).waitFor();
    await canvas.getByRole('complementary',{name:'节点属性'}).waitFor();
    assert.equal(await canvas.locator('.statusbar:visible, .lang-toggle:visible').count(),0);
    assert.equal(await canvas.getByRole('link',{name:'工作室'}).count(),0);
    await canvas.getByText(first.name,{exact:false}).first().waitFor();

    // 节点内可直接编辑；草稿按 Labs 项目分别保存，切换项目再回来内容仍在。
    const brief=canvas.locator('.react-flow__node textarea').first();
    await brief.fill('验收：节点内直接填写需求');
    await page.waitForTimeout(800);
    await nav('我的项目').click();
    await page.getByRole('button',{name:'打开项目 第二个项目',exact:true}).click();
    await nav('专业工作台').click();
    await canvas.locator('.react-flow__node textarea').first().waitFor();
    assert.equal(await canvas.locator('.react-flow__node textarea').first().inputValue(),'');
    await nav('我的项目').click();
    await page.getByRole('button',{name:'打开项目 '+first.name,exact:true}).click();
    await nav('专业工作台').click();
    await canvas.locator('.react-flow__node textarea').first().waitFor();
    assert.equal(await canvas.locator('.react-flow__node textarea').first().inputValue(),'验收：节点内直接填写需求');
    await page.reload();
    await canvas.locator('.react-flow__node textarea').first().waitFor();
    assert.equal(await canvas.locator('.react-flow__node textarea').first().inputValue(),'验收：节点内直接填写需求');

    // 真实生成登记到「任务记录」。没有凭证时任务记为中断，并给出原因。
    await canvas.getByRole('button',{name:/生成本节点/}).click();
    await page.waitForFunction(()=>/真实执行失败/.test(document.querySelector('iframe.node-canvas-frame')?.contentDocument?.body.innerText??''),null,{timeout:30000});
    let job;
    for(let attempt=0;attempt<20&&job?.status!=='interrupted';attempt++){await page.waitForTimeout(300);job=(await state()).jobs.find(item=>item.source==='canvas');}
    assert.equal(job.projectId,first.id);
    assert.equal(job.status,'interrupted');
    assert.match(job.error,/真实执行失败|凭证|登录|授权/);
    assert.ok((await readdir(join(root,'node-canvas'))).includes('history'));

    // 灵感与模板 → 工作流模板：在专业工作台插入整条链；输入节点可从项目素材选图。
    await nav('灵感与模板').click();
    await page.getByRole('button',{name:'工作流模板',exact:true}).click();
    await page.getByRole('button',{name:'在专业工作台插入主视觉融合与强化',exact:true}).click();
    await page.waitForFunction(()=>document.querySelector('iframe.node-canvas-frame')?.contentDocument?.querySelectorAll('.react-flow__node').length===8,null,{timeout:10000});
    await canvas.locator('.inspector').getByRole('button',{name:'从项目素材选择'}).click();
    await canvas.getByRole('dialog',{name:'从项目素材选择'}).getByRole('button',{name:/展台参考/}).click();
    await canvas.locator('.inspector .lab-thumb').first().waitFor();

    // 封装为应用 → 发布到本机 → 在应用库中打开，功能列表标记为「画板发布」。发布不调用 Alpha。
    await canvas.locator('.react-flow__node').filter({hasText:'前景背景融合'}).first().click({position:{x:40,y:12}});
    await canvas.getByRole('button',{name:'封装为应用',exact:true}).click();
    await canvas.getByRole('button',{name:/发布到本机 Studio/}).click();
    await canvas.getByText('版本 1 已发布').waitFor();
    await canvas.getByRole('link',{name:'在应用库中打开'}).click();
    await page.waitForFunction(()=>location.hash==='#apps');
    assert.equal(await nav('应用库').getAttribute('aria-current'),'page');
    await canvas.getByRole('heading',{name:'应用库',exact:true}).waitFor();
    await canvas.locator('.labs-function-grid button').filter({hasText:'画板发布'}).first().waitFor();
    await canvas.getByRole('button',{name:/开始创作/}).first().click();
    await canvas.getByRole('button',{name:/生成三个方向/}).waitFor();
    await nav('专业工作台').click();
    await canvas.locator('.react-flow__node').first().waitFor();
    assert.equal(await canvas.locator('.react-flow__node').count(),8);
    assert.deepEqual(errors,[]);
  }finally{
    await browser?.close();
    await service?.close();
    delete process.env.LABS_NODE_CANVAS_SOURCE_ENV;
    await rm(root,{recursive:true,force:true});
  }
});
