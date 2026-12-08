import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp,mkdir,readFile,rm,writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {chromium} from 'playwright';
import {startWorkspace} from '../apps/server/src/server.mjs';
import {figmaStyles} from '../packages/render/figma-styles.mjs';

const routes=['projects','new-project','project','calendar','tasks','inspiration','capture','assets','style','canvas','apps','result','website','documents','export','service','settings','account'];
const evidence=process.env.LABS_T33_EVIDENCE;

test('正式组件、导航历史、封装来源、原始规范与两种屏宽', {timeout:120000},async()=>{
  const root=await mkdtemp(join(tmpdir(),'labs-component-review-'));
  let server,browser;
  try{
    server=await startWorkspace({root,renderer:resolve('apps/renderer/dist')});
    const base='http://127.0.0.1:'+server.port;
    browser=await chromium.launch();
    const context=await browser.newContext({viewport:{width:1380,height:918},permissions:['clipboard-read','clipboard-write']});
    const page=await context.newPage(),errors=[],layout=[];
    page.setDefaultTimeout(6000);
    page.on('pageerror',error=>errors.push(error.message));
    const button=name=>page.getByRole('button',{name,exact:true});
    const at=route=>page.locator('.main-pane[data-page="'+route+'"]').waitFor();
    const open=async route=>{await page.goto(base+'/#'+route);await at(route);};
    const nav=page.getByRole('navigation',{name:'工作区导航'});
    const navButton=name=>nav.getByRole('button',{name,exact:true});
    const snap=async(name)=>{
      if(!evidence)return;
      await page.evaluate(async()=>{
        await document.fonts.ready;
        const visible=[...document.images].filter(img=>img.getBoundingClientRect().top<innerHeight);
        await Promise.all(visible.map(img=>img.decode()));
      });
      await mkdir(evidence,{recursive:true});
      await page.screenshot({path:join(evidence,name+'.png'),animations:'disabled'});
    };
    await page.goto(base);
    await at('projects');
    assert.deepEqual(await nav.locator('section').first().getByRole('button').allTextContents(),['工作日历','我的项目','任务记录']);
    assert.equal(await navButton('我的项目').getAttribute('aria-current'),'page');
    await snap('projects');

    await button('使用品牌发布模板').click();
    await at('new-project');
    assert.equal(Math.round((await page.locator('.studio-create-form').boundingBox()).width),764);
    await page.getByLabel('项目名称',{exact:true}).fill('验收项目 · 品牌发布');
    await snap('new-project');
    await button('创建项目').click();
    await at('website');
    await navButton('项目文档').click();
    await page.getByRole('heading',{name:'设计对照'}).waitFor();
    assert.equal(await page.locator('.doc-comparison section').count(),3);
    await page.getByLabel('文档正文').fill('本周确认品牌发布页的首屏、产品亮点与行动入口。\n\n评审时请逐项核对右侧的设计结构。');
    await button('保存文档').click();
    await page.getByText('项目文档已保存。').waitFor();
    await button('关闭提示').click();
    await snap('documents');

    await navButton('应用库').click();
    await navButton('专业工作台').click();
    await at('canvas');
    // T37：专业工作台是原 node-canvas 画板，以同源 iframe 打开。
    await page.frameLocator('iframe.node-canvas-frame').locator('.react-flow').waitFor();
    await snap('canvas');
    assert.equal(await navButton('演示画布').count(),0);
    assert.equal(await navButton('图像画布').count(),0);
    assert.equal(await navButton('专业工作台').getAttribute('aria-current'),'page');
    // T38：工作流模板插入专业工作台（原画板）。
    const canvasFrame=page.frameLocator('iframe.node-canvas-frame');
    const canvasNodes=()=>page.evaluate(()=>document.querySelector('iframe.node-canvas-frame')?.contentDocument?.querySelectorAll('.react-flow__node').length??0);
    const before=await canvasNodes();
    await navButton('灵感与模板').click();
    await button('工作流模板').click();
    await button('在专业工作台插入品牌演示').click();
    await at('canvas');
    await page.waitForFunction(count=>document.querySelector('iframe.node-canvas-frame')?.contentDocument?.querySelectorAll('.react-flow__node').length===count+4,before);
    await page.goBack();
    await at('inspiration');
    // 应用库由原 Studio 承载（同一 iframe 的 #studio）。
    await navButton('应用库').click();
    await at('apps');
    await canvasFrame.getByRole('heading',{name:'应用库',exact:true}).waitFor();
    await snap('apps');
    await navButton('网站工作台').click();
    await at('website');

    await navButton('风格库').click();
    const thumbs=page.locator('.style-index .studio-preview img');
    assert.equal(await thumbs.count(),50);
    await thumbs.evaluateAll(images=>Promise.all(images.map(img=>img.decode())));
    const first=await page.locator('.style-index .studio-preview').first().boundingBox();
    assert.deepEqual([first.x,first.y,first.width,first.height].map(Math.round),[214,94,260,163]);
    for(const [index,y] of [[4,350],[8,606]]){
      assert.equal(Math.round((await page.locator('.style-index .studio-preview').nth(index).boundingBox()).y),y);
    }
    await snap('style');
    await button('查看 Apple 影廊极简官网').click();
    await button('复制给 Agent').waitFor();
    await page.waitForFunction(()=>!document.querySelector('.style-detail-bar button[disabled]'));
    await snap('style-detail');
    await button('风格规则').click();
    await page.getByText('布局　影廊极简官网').waitFor();
    assert.equal(await page.locator('.role-swatches>div').count(),13);
    await snap('style-rules');
    await button('DESIGN.md').click();
    await page.locator('.style-source-sheet pre').waitFor();
    await snap('style-source');
    await button('‹ 全部风格').click();
    const later=page.locator('.visual-style-card .studio-preview-card').nth(35);
    await later.scrollIntoViewIfNeeded();
    const oldOffset=await page.evaluate(()=>scrollY);
    assert.ok(oldOffset>500);
    await later.click();
    await page.locator('.style-detail-bar').waitFor();
    assert.equal(await page.evaluate(()=>scrollY),0);
    await button('‹ 全部风格').click();
    await page.locator('.style-index').waitFor();
    assert.ok(Math.abs(await page.evaluate(()=>scrollY)-oldOffset)<=1);
    assert.ok(await later.evaluate(el=>el===document.activeElement));
    for(const item of figmaStyles){
      const res=await page.request.get(base+'/styles/'+item.id+'.md');
      assert.equal(res.status(),200);
      const raw=await readFile(resolve('apps/renderer/public/styles',item.id+'.md'),'utf8');
      assert.ok(raw.startsWith('---\nversion: alpha'),'规范原文 '+item.id);
      assert.equal(await res.text(),raw);
    }

    await navButton('项目素材').click();
    await page.getByLabel('导入图片',{exact:true}).setInputFiles(resolve('apps/renderer/public/styles/apple-gallery-web.jpg'));
    await page.locator('.asset-preview-stage img').waitFor();
    await button('‹ 全部素材').click();
    await page.getByRole('searchbox',{name:'搜索素材'}).fill('apple-gallery');
    await button('apple-gallery-web.jpg').click();
    await page.locator('.asset-preview-stage img').waitFor();
    await navButton('工作日历').click();
    await snap('calendar-signin');
    await button('使用本机日历').click();
    await button('月历').click();
    await button('周历').click();
    for(const width of [1380,390]){
      await page.setViewportSize({width,height:width===1380?918:844});
      for(const route of routes){
        await open(route);
        const sizes=await page.evaluate(()=>{
          const pane=document.querySelector('.main-pane');
          return {window:innerWidth,document:document.documentElement.scrollWidth,pane:pane.clientWidth,content:pane.scrollWidth};
        });
        assert.ok(sizes.document<=width+1&&sizes.content<=sizes.pane+1,route+' '+JSON.stringify(sizes));
        assert.equal(await navButton('专业工作台').count(),1);
        layout.push({route,...sizes});
      }
    }
    await navButton('专业工作台').click();
    await at('canvas');
    assert.equal(await navButton('演示画布').count(),0);
    assert.equal(await navButton('图像画布').count(),0);
    await navButton('我的项目').click();
    await snap('projects-mobile');
    if(evidence)await writeFile(join(evidence,'页面宽度.json'),JSON.stringify(layout,null,2)+'\n');
    assert.deepEqual(errors,[]);
  }finally{await browser?.close();await server?.close();await rm(root,{recursive:true,force:true});}
});
