import {execFile} from 'node:child_process';
import {randomUUID} from 'node:crypto';
import {copyFile, mkdir, mkdtemp, readFile, readdir, rename, rm, writeFile} from 'node:fs/promises';
import {readFileSync} from 'node:fs';
import {createElement} from 'react';
import {renderToString} from 'react-dom/server';
import {SiteDocument} from '../modules/src/site-document.mjs';
import {chooseVariant,copySlot,getModule,moduleProperties,moduleSlots,rootOptions,titleSlot} from '../modules/catalog.mjs';
import {sectionIssues} from '../../apps/server/src/website/sections.mjs';
import {join} from 'node:path';
import {promisify} from 'node:util';
import {openChromium} from './chromium.mjs';

import {styles} from './catalog.mjs';
export {modules,styles} from './catalog.mjs';
export const escape = value => String(value ?? '').replace(/[&<>"']/g, char => ({'&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;'}[char]));

const moduleCssUrl=new URL('../modules/src/styles.css',import.meta.url);
const cssText=url=>readFileSync(url,'utf8').replace(/@import\s+['"]([^'"]+)['"]\s*;/g,
  (_statement,path)=>cssText(new URL(path,url)));
const moduleCss=cssText(moduleCssUrl);
const runtimePath=new URL('../../apps/renderer/dist/site-runtime.js',import.meta.url);
const insidePath=new URL('../../apps/renderer/dist/site-inside.js',import.meta.url);
const usesInside=project=>project.sections.some(section=>section.kind==='inside-sea'||getModule(section.kind)?.id==='inside-sea');

export function siteFiles(project, resources={}, runtime=false) {
  const style=styles[project.style]||styles.editorial;
  const [ink,subtle,line,paper]=style.colors;
  const colors=style.palette??{};
  const content={name:project.name,sections:project.sections};
  const node=createElement(SiteDocument,{project:content,assets:resources});
  const body=renderToString(node);
  const data=JSON.stringify({project:content,assets:resources}).replace(/</g,'\\u003c');
  const script=runtime?`<script type="application/json" id="labs-site-data">${data}</script><script src="./site-runtime.js" defer></script>`:'';
  const html=`<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${escape(project.name)}</title><link rel="stylesheet" href="./css/site.css"></head><body><header class="site-top"><a href="#content">${escape(project.name)}</a></header><div data-labs-site>${body}</div><footer class="site-footer">${escape(project.name)}</footer>${script}</body></html>`;
  const variables=Object.entries(moduleProperties(style)).map(([name,value])=>`${name}:${value}`).join(';');
  const css = `
:root{${variables};color:${colors.text??ink};background:${colors.background??paper};font:16px/1.65 system-ui,sans-serif;--muted:${colors.textSecondary??subtle};--wash:${colors.border??line}}*{box-sizing:border-box}body{margin:0;overflow-wrap:anywhere}.site-top,.site-footer {padding:18px max(6vw,20px);border-bottom:1px solid var(--wash);font-weight:700}.site-top a{color:inherit;text-decoration:none}.site-footer{border-top:1px solid var(--wash);border-bottom:0;font-size:.85rem}.site-section{padding:clamp(12px,2.4vw,38px) max(5vw,12px)}.site-module-title,.site-module-copy,.site-legacy{width:min(100%,1280px);margin:12px auto}.site-module-copy,.site-legacy p{white-space:pre-line;color:var(--muted)}.site-section .dc-shell{border-color:var(--wash);line-height:1.55}.site-section .dc-button{color:var(--color-dc-button-text)}.site-section .sea-v6{height:auto}.site-section img{display:block;max-width:100%;height:auto}.site-section [inert]{display:none}.site-section .dc-nav-links{flex-wrap:wrap}.site-section .dc-lines{display:none}.site-section .module-compute,.site-section .module-detail-fallback{padding:clamp(16px,4vw,48px)}.module-detail-list{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,225px),1fr));gap:12px}.module-detail-item,.module-compute details{background:var(--color-dc-surface);border:1px solid var(--wash);padding:12px;border-radius:var(--radius-dc-6)}.module-compute details+details{margin-top:12px}.module-compute summary{cursor:pointer}.module-compute dd{margin:0}.module-compute dt{font-weight:700}
${moduleCss}
`;
  return {html, css};
}

function expectedCopy(section) {
  const module=getModule(section.kind);
  const original=[section.title,section.body].filter(Boolean);
  if(!module||section.kind!==module.id&&!Object.keys(section.options??{}).length)return original;
  const variant=chooseVariant(module,section.variant);
  const slots=moduleSlots(module,variant);
  const content=rootOptions(section,module,variant);
  return [content[titleSlot(slots)]||section.title,content[copySlot(slots)]||section.body].filter(Boolean);
}

async function renderResources(project, assets, assetDirectory, directory) {
  if(!assetDirectory||!assets?.length)return {};
  const files = Object.create(null);
  const types={'image/png':'png','image/jpeg':'jpg','image/webp':'webp'};
  const desired=new Set();
  function collect(node) {
    if(!node||typeof node!=='object')return;
    if(typeof node.asset==='string')desired.add(node.asset);
    Object.values(node).forEach(collect);
  }
  project.sections.forEach(section=>collect(section.options));
  if(!desired.size)return {};
  await mkdir(join(directory,'assets'));
  for(const asset of assets){
    if(!desired.has(`asset:${asset.id}`)||!/^[a-z0-9-]+$/i.test(asset.id)||!Object.hasOwn(types,asset.mime))continue;
    const filename=`${asset.id}.${types[asset.mime]}`;
    await copyFile(join(assetDirectory,filename),join(directory,'assets',filename));
    files[`asset:${asset.id}`]=`./assets/${filename}`;
  }
  return files;
}
export async function renderWebsite(project, directory, browserPath, {assets,assetDirectory}={}) {
  if (!project.sections.length) throw Object.assign(new Error('先添加至少一个页面区块。'), {status:422});
  const allowed=new Set((assets??[]).map(asset=>`asset:${asset.id}`));
  const issues=project.sections.flatMap(section=>sectionIssues(section,allowed).map(issue=>`${section.title} · ${issue.path}：${issue.message}`));
  if(issues.length)throw Object.assign(new Error(issues.slice(0,8).join('；')),{status:422});
  const version = project.websiteVersion + 1;
  const runId = randomUUID();
  const id = `${project.id}-v${version}-${runId}`;
  const work = await mkdtemp(join(directory, '.render-'));
  const browser = await openChromium(browserPath).catch(error => {
    throw Object.assign(new Error('无法启动检查浏览器。请在设置中选择 Chromium 或先安装浏览器。', {cause:error}), {status:503});
  }).catch(async error => { await rm(work,{recursive:true,force:true}); throw error; });
  try {
    const runtime=await readFile(runtimePath).catch(()=>null);
    const resources=await renderResources(project,assets,assetDirectory,work);
    const {html,css}=siteFiles(project,resources,Boolean(runtime));
    if(runtime)await writeFile(join(work,'site-runtime.js'),runtime);
    const inside=runtime&&usesInside(project)?await readFile(insidePath).catch(()=>null):null;
    if(inside)await writeFile(join(work,'site-inside.js'),inside);
    const checks = new Map();
    const record = (label, passed) => checks.set(label, (checks.get(label) ?? true) && passed);
    await mkdir(join(work, 'css'));
    await writeFile(join(work, 'index.html'), html);
    await writeFile(join(work, 'css', 'site.css'), css);
    for (const [width, name] of [[1440,'desktop'],[375,'mobile']]) {
      const page = await browser.newPage({viewport:{width, height:900}});
      const errors = [], broken = [];
      page.on('pageerror', error => errors.push(error.message));
      page.on('console', line=>{if(line.type()==='error')errors.push(line.text());});
      page.on('requestfailed', request => broken.push(request.url()));
      await page.route('**/*', async route => {
        const path = new URL(route.request().url()).pathname;
        if (path === '/index.html') return route.fulfill({body:html, contentType:'text/html'});
        if (path === '/css/site.css') return route.fulfill({body:css, contentType:'text/css'});
        if (path === '/site-runtime.js' && runtime) return route.fulfill({body:runtime,contentType:'text/javascript'});
        if (path === '/site-inside.js' && inside) return route.fulfill({body:inside,contentType:'text/javascript'});
        if (Object.values(resources).includes('.'+path)) return route.fulfill({path:join(work,path)});
        return route.abort();
      });
      await page.goto('https://labs.invalid/index.html', {waitUntil:'load'});
      if(runtime)await page.locator('html[data-labs-site-ready=true]').waitFor({timeout:5000})
        .catch(()=>errors.push('网站交互运行时未完成加载。'));
      // 懒加载的图片在整页截图前不会进入视口，先转为立即加载并等待解码，截图与资源检查才完整。
      await page.evaluate(async()=>{
        const images=[...document.images];
        for(const img of images)if(img.loading==='lazy')img.loading='eager';
        await Promise.all(images.map(img=>img.decode().catch(()=>{})));
      });
      await page.screenshot({path:join(work, `preview-${name}.png`), fullPage:true});
      const report = await page.evaluate(() => ({
        texts: Object.fromEntries([...document.querySelectorAll('main > [data-site-section]')].map(section=>[section.dataset.siteSection,section.textContent])),
        sections: document.querySelectorAll('main > [data-site-section]').length,
        overflow: document.documentElement.scrollWidth > innerWidth,
        broken: [...document.images].some(img => !img.complete || !img.naturalWidth),
        wireframe: Boolean(document.querySelector('[class^="wf-"], [class*=" wf-"]'))
      }));
      const compact = value => String(value).replace(/\s/gu, '');
      record('区块文案完整',project.sections.every(section => expectedCopy(section).every(value =>
        compact(report.texts[section.id]??'').includes(compact(value)))));
      record('所有区块已渲染',report.sections === project.sections.length);
      record('无运行错误',!errors.length);
      record('无横向溢出',!report.overflow);
      record('图片与页面资源可加载',!report.broken && !broken.length);
      record('无白模样式残留',!report.wireframe);
      await page.close();
    }
    const result = {id, version, runId, widths:[1440,375], createdAt:new Date().toISOString(), checks:[...checks].map(([label, passed]) => ({label,passed})), generatedBy:runtime?'模块设计引擎':'模块静态渲染'};
    await writeFile(join(work, 'manifest.json'), JSON.stringify(result, null, 2));
    await rename(work, join(directory,id));
    return result;
  } finally {
    await browser.close();
    await rm(work,{recursive:true,force:true});
  }
}

export async function websiteZip(website, directory, exportDirectory, exportId) {
  const missing = [1440,375].filter(width => !website?.widths.includes(width));
  if (missing.length || !website?.checks.length || website.checks.some(check => !check.passed)) {
    const issues = [...missing.map(width => `缺少 ${width} px 渲染`), ...(website?.checks.filter(check => !check.passed).map(check => check.label) ?? [])];
    throw Object.assign(new Error(`导出受阻：${issues.join('、') || '缺少检查报告'}。`),{status:422});
  }
  const source = join(directory, website.id);
  const entries = ['index.html','css','preview-desktop.png','preview-mobile.png','manifest.json'];
  const files = await readdir(source);
  if (entries.some(file => !files.includes(file))) throw Object.assign(new Error('渲染证据已丢失，请重新检查。'),{status:422});
  for(const optional of ['site-runtime.js','site-inside.js','assets'])if(files.includes(optional))entries.push(optional);
  const name = join(exportDirectory, `${exportId}.zip`);
  const temporary = join(exportDirectory, `.${exportId}.zip`);
  try {
    await promisify(execFile)('/usr/bin/zip',['-q','-r',temporary,...entries],{cwd:source});
    await rename(temporary,name);
  } finally { await rm(temporary,{force:true}); }
  return name;
}
