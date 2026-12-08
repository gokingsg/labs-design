import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdir,mkdtemp,readFile,readdir,rm,writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {chromium} from 'playwright';
import {renderWebsite} from '../packages/render/site.mjs';
import {getModule} from '../packages/modules/catalog.mjs';

// T36：签名模块的交互运行时与 3D 画廊迁自 design-canvas，验证它们进入渲染与离线文件并实际挂载。
// 示例内容引用源项目素材，验收换成一张本机登记的测试图片。
const withAsset=value=>Array.isArray(value)?value.map(withAsset):value&&typeof value==='object'?
  ('asset' in value?{...value,asset:'asset:fixture'}:Object.fromEntries(Object.entries(value).map(([key,item])=>[key,withAsset(item)]))):value;
const png=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==','base64');
const kinds=['masthead','compute-tour','model-services','infra-topology','inside-sea','workflow'];

test('签名模块运行时在双宽渲染中挂载，3D 画廊随站点文件交付',{timeout:180000},async()=>{
  const root=await mkdtemp(join(tmpdir(),'labs-signature-'));
  let browser;
  try{
    const project={id:'signature',name:'签名模块验收',style:'editorial',websiteVersion:0,
      sections:kinds.map(kind=>({id:kind,kind,title:'',body:'',variant:getModule(kind).example.variant,options:withAsset(getModule(kind).example.content)}))};
    const media=join(root,'media');await mkdir(media);await writeFile(join(media,'fixture.png'),png);
    const result=await renderWebsite(project,root,undefined,{assets:[{id:'fixture',mime:'image/png'}],assetDirectory:media});
    assert.deepEqual(result.checks.filter(check=>!check.passed),[],JSON.stringify(result.checks));
    const files=await readdir(join(root,result.id));
    assert.ok(files.includes('site-runtime.js'));
    assert.ok(files.includes('site-inside.js'),'3D 画廊运行时应随含产品展示的站点交付');

    browser=await chromium.launch();
    const page=await browser.newPage({viewport:{width:1440,height:900}});
    const errors=[];
    page.on('pageerror',error=>errors.push(error.message));
    const dir=join(root,result.id);
    await page.route('**/*',async route=>{
      const path=new URL(route.request().url()).pathname.replace(/^\//,'')||'index.html';
      const type=path.endsWith('.js')?'text/javascript':path.endsWith('.css')?'text/css':path.endsWith('.png')?'image/png':'text/html';
      try{return route.fulfill({body:await readFile(join(dir,path)),contentType:type});}catch{return route.abort();}
    });
    await page.goto('https://labs.invalid/index.html',{waitUntil:'load'});
    await page.locator('html[data-sc-render-ready=true]').waitFor({timeout:8000});
    // 拓扑与模型服务是迁入运行时绘制的 SVG，挂载前为空。
    const topology=page.locator('.topology-map');
    await topology.scrollIntoViewIfNeeded();
    await page.waitForFunction(()=>document.querySelector('.topology-map')?.querySelectorAll('[data-device]').length>0,null,{timeout:8000});
    const gallery=page.locator('#inside-sea');
    await gallery.scrollIntoViewIfNeeded();
    // 画廊接近视口后按需请求 3D 运行时。
    await page.waitForFunction(()=>Boolean(globalThis.SeaCloudInsideRuntime)||!window.WebGL2RenderingContext,null,{timeout:10000});
    assert.deepEqual(errors,[]);
  }finally{
    await browser?.close();
    await rm(root,{recursive:true,force:true});
  }
});

test('网站白模区块可用 dnd-kit 键盘排序，顺序写回草稿',{timeout:120000},async()=>{
  const {startWorkspace}=await import('../apps/server/src/server.mjs');
  const {resolve}=await import('node:path');
  const root=await mkdtemp(join(tmpdir(),'labs-sort-'));
  let server,browser;
  try{
    server=await startWorkspace({root,renderer:resolve('apps/renderer/dist')});
    browser=await chromium.launch();
    const page=await browser.newPage({viewport:{width:1440,height:900}});
    page.setDefaultTimeout(8000);
    await page.goto('http://127.0.0.1:'+server.port+'/#website');
    await page.getByRole('button',{name:'使用基础白模',exact:true}).click();
    const names=()=>page.locator('.website-canvas-section .website-section-name strong').allTextContents();
    const before=await names();
    assert.ok(before.length>=2);
    const handle=page.locator('.website-canvas-section-label').first();
    await handle.focus();
    await page.keyboard.press('Space');
    await page.locator('[data-sorting]').waitFor();
    // dnd-kit 在激活后的下一帧测量可放置区，过早按方向键会被忽略。
    await page.waitForTimeout(300);
    await page.keyboard.press('ArrowDown');
    await page.waitForTimeout(250);
    await page.keyboard.press('Space');
    await page.waitForFunction(first=>document.querySelector('.website-canvas-section .website-section-name strong')?.textContent!==first,before[0]);
    const after=await names();
    assert.deepEqual(after.slice(0,2),[before[1],before[0]]);
  }finally{
    await browser?.close();
    await server?.close?.();
    await rm(root,{recursive:true,force:true});
  }
});
