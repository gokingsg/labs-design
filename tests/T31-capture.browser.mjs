import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp,mkdir,rm} from 'node:fs/promises';
import {join,resolve} from 'node:path';
import {tmpdir} from 'node:os';
import {chromium} from 'playwright';
import {startWorkspace} from '../apps/server/src/server.mjs';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';

test('公开网页双宽抓取至真实图层包和项目素材',{skip:process.env.LABS_LIVE_CAPTURE!=='1',timeout:95000},async()=>{
  const data=await mkdtemp(join(tmpdir(),'labs-capture-browser-'));
  const workspace=await startWorkspace({root:data,renderer:resolve('apps/renderer/dist')});
  const browser=await chromium.launch();
  try{
    const page=await browser.newPage({viewport:{width:1400,height:920},acceptDownloads:true});
    await page.goto(`http://127.0.0.1:${workspace.port}/#capture`);
    await page.getByRole('heading',{name:'网页捕获',exact:true}).waitFor();
    await page.getByLabel('网页地址',{exact:true}).fill('https://www.iana.org/help/example-domains');
    await page.getByRole('button',{name:'开始捕获',exact:true}).click();
    await page.getByRole('heading',{name:/桌面 · 1440/}).waitFor({timeout:68000});
    await page.getByRole('button',{name:'移动端',exact:true}).click();
    await page.getByRole('heading',{name:/移动端 · 375/}).waitFor();
    await page.locator('.capture-layer-list li').first().waitFor();
    const evidence=process.env.LABS_EVIDENCE_DIR;
    if(evidence){await mkdir(evidence,{recursive:true});await page.screenshot({path:join(evidence,'网页捕获与图层.png'),fullPage:true});}
    await page.getByRole('button',{name:'归档素材',exact:true}).click();
    await page.getByRole('button',{name:'添加为项目素材',exact:true}).click();
    await page.getByRole('status').filter({hasText:'已导入 1 项素材'}).waitFor();
    await page.getByRole('button',{name:'导出可编辑 Figma 图层',exact:true}).click();
    await page.getByRole('heading',{name:'Figma 图层包已生成'}).waitFor();
    const download=page.waitForEvent('download');
    await page.getByRole('link',{name:'下载图层包 ZIP'}).click();
    const file=await (await download).path();
    const entries=await promisify(execFile)('/usr/bin/unzip',['-Z','-1',file]);
    for(const entry of ['figma-import.json','figma-importer/manifest.json','pc.png','mobile.png'])assert.ok(entries.stdout.includes(entry));
    const json=JSON.parse((await promisify(execFile)('/usr/bin/unzip',['-p',file,'figma-import.json'])).stdout);
    assert.equal(json.views.pc.dom.page.width,1440);
    assert.equal(json.views.mobile.dom.page.width,375);
    assert.ok(json.views.mobile.dom.stats.texts>40);
    assert.ok(Object.keys(json.views.mobile.assets).length>0);
  }finally{await browser.close();await workspace.close();await rm(data,{recursive:true,force:true});}
});
