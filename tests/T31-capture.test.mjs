import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp,readFile,rm,writeFile} from 'node:fs/promises';
import {join,resolve} from 'node:path';
import {tmpdir} from 'node:os';
import {createHash} from 'node:crypto';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import {chromium} from 'playwright';
import serializer from '../packages/capture/upstream/dom-serializer.cjs';
import {archiveDom} from '../packages/capture/archive.mjs';
import {writeFigmaBundle} from '../packages/capture/figma-bundle.mjs';

const content='<main style="display:flex;flex-direction:column;gap:15px"><h1>网站设计资料</h1><p>保持文字为可编辑文本</p><svg viewBox="0 0 10 10" width="38" height="38" onclick="void(0)"><path d="M0 10h10V0z" fill="red"/></svg></main>';
function flatten(value) {
  if(!value)return [];
  return [value,...(value.children??[]).flatMap(flatten)];
}
test('源项目 DOM 序列化、矢量清理、图像归档及可移植 Figma 插件 ZIP',async()=>{
  const root=await mkdtemp(join(tmpdir(),'labs-layer-test-'));
  const browser=await chromium.launch();
  try{
    const page=await browser.newPage({viewport:{width:1440,height:900}});
    const png=await page.screenshot({type:'png',clip:{x:0,y:0,width:12,height:12}});
    await page.setContent(content+`<img alt="可编辑图片" width="12" height="12" src="data:image/png;base64,${png.toString('base64')}">`);
    const dom=await page.evaluate(serializer.serializeDOM,{externalAssets:true});
    const nodes=flatten(dom.root);
    assert.ok(nodes.some(node=>node.type==='text'&&node.text==='网站设计资料'));
    assert.ok(nodes.some(node=>node.layout?.mode==='vertical'||node.layout?.direction==='column'||node.layout?.mode==='VERTICAL'));
    const vector=nodes.find(node=>node.type==='svg');
    assert.match(vector.svg,/<path/);
    assert.doesNotMatch(vector.svg,/onclick/i);
    const assets=await archiveDom(page,dom,{responses:new Map(),converter:page});
    assert.equal(Object.keys(assets).length,1);
    const item=Object.values(assets)[0];
    assert.equal(createHash('sha256').update(Buffer.from(item.data,'base64')).digest('hex'),item.sha256);
    assert.match(nodes.find(node=>node.type==='image').src,/^\/web-assets\/[a-f0-9]{64}\.png$/);
    await writeFile(join(root,'figma-import.json'),JSON.stringify({format:'labs-figma-capture/1',title:'网站设计资料',views:{pc:{dom,assets}}}));
    await writeFile(join(root,'pc.png'),png);
    const archive=join(root,'layers.zip');
    await writeFigmaBundle(root,resolve('apps/renderer/dist'),archive);
    const manifest=JSON.parse((await promisify(execFile)('/usr/bin/unzip',['-p',archive,'figma-importer/manifest.json'])).stdout);
    assert.deepEqual(manifest.networkAccess.allowedDomains,['none']);
    const code=(await promisify(execFile)('/usr/bin/unzip',['-p',archive,'figma-importer/code.js'])).stdout;
    assert.match(code,/figma\.createText/);
    assert.match(code,/figma\.createNodeFromSvg/);
    assert.doesNotMatch(code,/\bfetch\(/);
    assert.ok((await readFile(archive)).length>1024);
  }finally{await browser.close();await rm(root,{recursive:true,force:true});}
});
