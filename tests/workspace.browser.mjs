import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp,mkdir,rm,readFile} from 'node:fs/promises';
import {join,resolve} from 'node:path';
import {tmpdir} from 'node:os';
import {chromium} from 'playwright';
import {startWorkspace} from '../apps/server/src/server.mjs';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';

const evidence=process.env.LABS_EVIDENCE_DIR;
async function snapshot(page,name) {
  if(!evidence)return;
  await mkdir(evidence,{recursive:true});
  await page.screenshot({path:join(evidence,name+'.png'),animations:'disabled',fullPage:true});
}
const clicked=(page,name)=>page.getByRole('button',{name,exact:true}).click();
const seen=(page,name)=>page.getByRole('heading',{name,exact:true}).waitFor();
const set=(page,name,value)=>page.getByLabel(name,{exact:true}).fill(value);

test('专业工作台入口、本机日历与网站交付', {timeout:110000}, async () => {
  const root=await mkdtemp(join(tmpdir(),'labs-workspace-'));
  let service,browser;
  try {
    service=await startWorkspace({root,renderer:resolve('apps/renderer/dist')});
    browser=await chromium.launch();
    const page=await browser.newPage({viewport:{width:1440,height:816},acceptDownloads:true});
    const failures=[];
    page.on('pageerror',error=>failures.push(error.message));
    await page.goto(`http://127.0.0.1:${service.port}`);
    await seen(page,'项目与工作区');
    // T39：专业工作台即原 node-canvas 画板（联动见 T37-node-canvas.browser.mjs）。
    await clicked(page,'专业工作台');
    await page.frameLocator('iframe.node-canvas-frame').locator('.react-flow__node').first().waitFor({timeout:20000});
    await snapshot(page,'专业画布');

    await clicked(page,'工作日历');
    await clicked(page,'使用本机日历');
    await clicked(page,'登记外部项目');
    await set(page,'项目名称','设计评审');
    await set(page,'项目链接','https://example.org/design');
    await set(page,'项目介绍','项目走查');
    await page.getByPlaceholder('@ 成员姓名').fill('周宁');
    await clicked(page,'添加');
    await clicked(page,'保存排期');
    await page.getByRole('button',{name:/设计评审/}).first().waitFor();
    await snapshot(page,'工作日历');
    await clicked(page,'周宁的日历');
    await page.getByRole('button',{name:/设计评审/}).first().click();
    await seen(page,'设计评审');
    assert.equal(await page.getByText('本机用户、周宁',{exact:true}).count(),1);
    await clicked(page,'关闭详情');
    await clicked(page,'月历');
    await clicked(page,'我的日历');
    assert.equal(await page.locator('.month-grid').count(),1);
    await clicked(page,'周会演示');
    await seen(page,'周会演示');
    await snapshot(page,'周会演示');
    await clicked(page,'退出演示');

    await clicked(page,'我的项目');
    await seen(page,'我的项目');
    await snapshot(page,'我的项目');
    await clicked(page,'新建项目');
    await set(page,'项目名称','年度设计展');
    await set(page,'项目需求','邀请大家参观年度作品展示。');
    await clicked(page,'创建项目');
    await seen(page,'年度设计展');
    await clicked(page,'继续网站设计');
    await clicked(page,'使用基础白模');
    await clicked(page,'确认白模，填写内容');
    await seen(page,'内容编辑');
    await clicked(page,'确认网站生成计划');
    await clicked(page,'生成并检查');
    await seen(page,'设计预览');
    await page.getByText('6 项通过',{exact:false}).waitFor();
    await page.getByRole('img',{name:'1440 像素渲染证据'}).waitFor();
    await snapshot(page,'网站设计预览');
    await clicked(page,'查看 375 px');
    await page.getByRole('img',{name:'375 像素渲染证据'}).waitFor();
    await clicked(page,'查看检查报告');
    await seen(page,'页面检查报告');
    await page.frameLocator('iframe.sandbox-preview').getByRole('heading',{name:'年度设计展',exact:true}).waitFor();
    assert.equal(await page.frameLocator('iframe.sandbox-preview').locator('body').evaluate(body=>getComputedStyle(body).margin),'0px');
    await clicked(page,'关闭');
    await clicked(page,'前往交付与导出');
    const download=page.waitForEvent('download');
    await clicked(page,'导出网站 ZIP');
    const archive=await download;
    const path=await archive.path();
    const unzip=promisify(execFile);
    const entries=await unzip('/usr/bin/unzip',['-Z','-1',path]);
    for(const filename of ['index.html','css/site.css','preview-desktop.png','preview-mobile.png','manifest.json'])assert.ok(entries.stdout.includes(filename));
    const manifest=await unzip('/usr/bin/unzip',['-p',path,'manifest.json']);
    assert.deepEqual(JSON.parse(manifest.stdout).widths,[1440,375]);
    assert.deepEqual(failures,[]);
    const persisted=JSON.parse(await readFile(join(root,'workspace.json'),'utf8'));
    assert.equal(persisted.events[0].title,'设计评审');
    assert.equal(persisted.exports[0].status,'ok');
    await snapshot(page,'网站导出');
  } finally {await browser?.close();await service?.close();await rm(root,{recursive:true,force:true});}
});
