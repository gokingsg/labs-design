import {mkdir,writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {openChromium} from '../render/chromium.mjs';
import {archiveDom} from './archive.mjs';
import {captureUrl,publicDownloader} from './public-network.mjs';
import serializer from './upstream/dom-serializer.cjs';
import captureState from './upstream/capture-state.cjs';

export {captureUrl};
const {serializeDOM}=serializer;
const {installCaptureClock,freezePage,expandPageScrollers}=captureState;
const sizes={pc:{width:1440,height:900},mobile:{width:375,height:812}};
const allowed=new Set(['document','stylesheet','font','image','script','fetch','xhr']);

async function scrollForCapture(page) {
  await page.evaluate(async()=>{
    const pending=Array.from(document.images).slice(0,200);
    for(const image of pending)if(image.loading==='lazy')image.loading='eager';
    const height=Math.min(document.documentElement.scrollHeight,12000);
    for(let top=0;top<height;top+=Math.max(600,innerHeight*.9)) {
      window.scrollTo({top,behavior:'instant'});
      await new Promise(resolve=>setTimeout(resolve,45));
    }
    window.scrollTo({top:0,left:0,behavior:'instant'});
    await Promise.race([document.fonts.ready,new Promise(resolve=>setTimeout(resolve,800))]);
  });
}

async function collectView(page, key, output, resources, converter, signal) {
  const headings = await page.locator('h1,h2,h3').allTextContents();
  const title = await page.title();
  const dom = await page.evaluate(serializeDOM,{externalAssets:true,mode:'absolute'});
  if (!dom.root) throw new Error('浏览器没有捕获到可用页面内容。');
  const clippedHeight = Math.min(dom.page.height,9000);
  const clippedWidth = Math.min(dom.page.width,Math.max(sizes[key].width,2500));
  const screenshot = key+'.png';
  await page.screenshot({path:join(output,screenshot),clip:{x:0,y:0,width:clippedWidth,height:clippedHeight},timeout:8000});
  if(clippedHeight<dom.page.height || clippedWidth<dom.page.width)dom.warnings.push('截图已到尺寸上限，结构仍保留可读取的网页图层。');
  const assets=await archiveDom(page,dom,{responses:resources,converter,signal});
  return {dom,assets,screenshot,headings:headings.map(value=>value.trim()).filter(Boolean).slice(0,32),title};
}

// The screenshot and Figma tree are produced from the same rendered browser frame.
export async function capturePage(value, output, browserPath, {size='all', scripts=true}={}) {
  const url=captureUrl(value);
  if (size!=='all'&&!Object.hasOwn(sizes,size)) throw new Error('请选择桌面、移动端或两个版本。');
  await mkdir(output,{recursive:true,mode:0o700});
  const browser=await openChromium(browserPath);
  const signal=AbortSignal.timeout(52000);
  const stop=()=>void browser.close().catch(()=>{});
  signal.addEventListener('abort',stop,{once:true});
  const download=publicDownloader(signal);
  try {
    const entry=await download(url.href);
    if(entry.result.status<200||entry.result.status>=300)throw new Error(`网页无法读取（HTTP ${entry.result.status}）。`);
    const mime=entry.result.headers['content-type']||'';
    if(!/^text\/html\b|^application\/xhtml\+xml\b/i.test(mime))throw new Error('网址没有返回 HTML 页面。');
    const conversionContext=await browser.newContext({offline:true,serviceWorkers:'block'});
    const converter=await conversionContext.newPage();
    const result={format:'labs-figma-capture/1',url:entry.url.href,title:entry.url.hostname,views:{}};
    const summary={};
    for(const key of size==='all'?['pc','mobile']:[size]){
      signal.throwIfAborted();
      const context=await browser.newContext({viewport:sizes[key],deviceScaleFactor:1,isMobile:key==='mobile',hasTouch:key==='mobile',
        javaScriptEnabled:scripts,serviceWorkers:'block',acceptDownloads:false,reducedMotion:'reduce'});
      const page=await context.newPage();
      const resources=new Map();
      try {
        if(scripts)await context.addInitScript(installCaptureClock);
        await context.routeWebSocket('**/*',socket=>void socket.close({code:1008,reason:'Capture'}));
        await context.route('**/*',async route=>{
          try {
            const request=route.request();
            if(request.method()!=='GET'||!allowed.has(request.resourceType())){await route.abort();return;}
            const target=captureUrl(request.url());
            const {result:data}=target.href===entry.url.href ? entry : await download(target.href,request.headers());
            if (request.resourceType()==='image' || request.resourceType()==='font') resources.set(target.href,data);
            await route.fulfill(data);
          } catch {await route.abort().catch(()=>{});}
        });
        await page.goto(entry.url.href,{waitUntil:'domcontentloaded',timeout:15000});
        await page.waitForLoadState('load',{timeout:2800}).catch(()=>{});
        await expandPageScrollers(page).catch(()=>{});
        await scrollForCapture(page).catch(()=>{});
        await freezePage(page,{pauseTimers:scripts}).catch(()=>{});
        const view=await collectView(page,key,output,resources,converter,signal);
        result.views[key]={dom:view.dom,assets:view.assets};
        if(key==='pc'||!result.headings){
          result.headings=view.headings;
          result.title=view.title?.trim()||entry.url.hostname;
        }
        summary[key]={width:view.dom.page.width,height:view.dom.page.height,screenshot:view.screenshot,
          stats:view.dom.stats,fonts:view.dom.fonts,assetCount:Object.keys(view.assets).length,
          warnings:view.dom.warnings};
      } finally {await context.close().catch(()=>{});}
    }
    await writeFile(join(output,'figma-import.json'),JSON.stringify(result),{flag:'wx',mode:0o600});
    return {url:result.url,title:result.title,headings:result.headings||[],views:summary,
      notes:scripts?'匿名浏览器快照，保留实际页面结构、字体与素材。需登录的内容需先公开访问。':'静态捕获，脚本在本次抓取中关闭。'};
  } finally {
    signal.removeEventListener('abort',stop);
    await browser.close().catch(()=>{});
  }
}
