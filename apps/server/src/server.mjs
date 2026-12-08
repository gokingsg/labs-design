import {createTeam} from './team/client.mjs';
import {createNodeCanvas} from './node-canvas.mjs';
import {createServer} from 'node:http';
import {createReadStream} from 'node:fs';
import {mkdir, stat, rm} from 'node:fs/promises';
import {join, resolve, sep, extname} from 'node:path';
import {capturePage, captureUrl} from '../../../packages/capture/capture.mjs';
import {renderWebsite, styles, websiteZip} from '../../../packages/render/site.mjs';
import {readCapture,writeFigmaBundle} from '../../../packages/capture/figma-bundle.mjs';
import {normalizeSections} from './website/sections.mjs';
import {createWebAccount} from './alpha/web-account.mjs';
import {createAlphaSession} from './alpha/alpha-session.js';
import {imagePath, imageType, saveImage} from './studio.mjs';
import {now, openStore, problem, uid} from './store.mjs';

const originHost = /^127\.0\.0\.1:(?:460[0-9]|4610)$/;
const browserUrl = 'http://127.0.0.1:5173';
const date = value => /^\d{4}-\d{2}-\d{2}$/.test(value) && Number.isFinite(Date.parse(value)) && new Date(value).toISOString().slice(0,10) === value;
const text = (value, max, needed = false) => {
  if (typeof value !== 'string' || value.length > max || (needed && !value.trim())) throw problem(422,'请检查必填字段或内容长度。');
  return value.trim();
};
const external = value => {
  try {
    const url = new URL(value);
    if (['http:','https:'].includes(url.protocol) && !url.username && !url.password) return url.href;
  } catch {}
  throw problem(422,'请输入有效的 HTTP 或 HTTPS 链接。');
};

export function projectPatch(body) {
  const checked = normalizeSections(body.sections);
  if (!Object.hasOwn(styles,body.style)) throw problem(422,'风格不存在。');
  return {name:text(body.name,120,true), brief:text(body.brief,4000), notes:text(body.notes,18000), style:body.style, sections:checked};
}

export function eventPatch(body, owner) {
  if (!date(body.start) || !date(body.end) || body.start > body.end) throw problem(422,'请选择有效的开始与结束日期。');
  if (!['design','meeting'].includes(body.type) || !['primary','secondary'].includes(body.priority)) throw problem(422,'请选择排期类型和主次。');
  if (!/^#[a-f0-9]{6}$/i.test(body.color)) throw problem(422,'请选择有效颜色。');
  const validTime = value => /^([01]\d|2[0-3]):[0-5]\d$/.test(value);
  if (body.type === 'meeting' && (!validTime(body.fromTime) || !validTime(body.toTime) || body.fromTime >= body.toTime)) throw problem(422,'会议结束时间需要晚于开始时间。');
  const participants = [...new Set((Array.isArray(body.participants) ? body.participants : []).map(name => text(name,80,true)))].filter(name => name !== owner).slice(0,30);
  return {title:text(body.title,120,true),url:external(text(body.url,2048)),description:text(body.description,1200),
    start:body.start, end:body.end, type:body.type, priority:body.priority, color:body.color, owner, participants,
    fromTime:body.type==='meeting' ? body.fromTime : '',toTime:body.type==='meeting' ? body.toTime : ''};
}

function json(response, status, value) {
  response.writeHead(status,{'content-type':'application/json; charset=utf-8','cache-control':'no-store'});
  response.end(JSON.stringify(value));
}
async function body(request, limit = 1024 * 1024) {
  const parts = [];
  let size = 0;
  for await (const bytes of request) {
    size += bytes.length;
    if (size > limit) throw problem(413,'提交内容太大。');
    parts.push(bytes);
  }
  return Buffer.concat(parts);
}
async function input(request) {
  try {
    const parsed = JSON.parse((await body(request)).toString('utf8'));
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) throw new Error();
    return parsed;
  } catch (error) { throw error.status ? error : problem(400,'提交的数据格式无效。'); }
}
const contentTypes = {'.html':'text/html; charset=utf-8','.js':'text/javascript; charset=utf-8','.css':'text/css; charset=utf-8','.svg':'image/svg+xml','.png':'image/png','.jpg':'image/jpeg','.webp':'image/webp','.zip':'application/zip','.json':'application/json'};
async function serve(request,response,path,headers = {}) {
  const info = await stat(path).catch(() => null);
  if (!info?.isFile()) throw problem(404,'找不到文件。');
  response.writeHead(200,{'content-type':contentTypes[extname(path)] || 'application/octet-stream','content-length':info.size,...headers});
  if (request.method === 'HEAD') return response.end();
  const stream = createReadStream(path);
  stream.on('error',() => response.destroy());
  response.on('close',() => stream.destroy());
  stream.pipe(response);
}

export async function startWorkspace({root, renderer, ports = Array.from({length:11},(_,i)=>4600+i), onExpired = () => {}, webAccount = true, loginOptions}) {
  const store = openStore(root);
  const paths = {assets:join(root,'assets'),renders:join(root,'website'),captures:join(root,'captures'),exports:join(root,'exports')};
  await Promise.all(Object.values(paths).map(directory => mkdir(directory,{recursive:true,mode:0o700})));
  let account = {status:'signedOut',profile:null};
  let browserLogin;
  const alpha = createAlphaSession({onExpired(revision) {
    browserLogin?.expired(revision);
    onExpired(revision);
  }});
  if (webAccount) browserLogin = createWebAccount((next, snapshot) => {
    account = next;
    alpha.update(snapshot);
  }, loginOptions);
  const rendering = new Set();
  let capturing = false;
  const importingCaptureAssets = new Set();
  const find = (list,id) => {
    const item = list.find(row => row.id === id);
    if (!item) throw problem(404,'找不到这条记录。');
    return item;
  };
  const project = id => find(store.read().projects,id);
  const localOwner = () => account.profile?.name || '本机用户';
  const notify = (state,text,target) => state.notices.unshift({id:uid(),text,target,read:false,at:now()});
  const team = createTeam({store,root,validate:eventPatch,owner:()=>localOwner()});
  const nodeCanvas = createNodeCanvas({root});
  await team.resume();

  async function route(request,response) {
    const method = request.method;
    const get = method === 'GET' || method === 'HEAD';
    const host = request.headers.host;
    const origin = request.headers.origin;
    const development = process.env.LABS_DEVELOPMENT === '1' && request.headers['x-labs-development'] === '1';
    if (!originHost.test(host ?? '') && !(development && host === '127.0.0.1:5173')) throw problem(403,'只允许本机连接。');
    const pathname = new URL(request.url,'http://127.0.0.1').pathname;
    response.setHeader('x-content-type-options','nosniff');
    response.setHeader('referrer-policy','no-referrer');
    if (get && (request.headers['sec-fetch-site'] === 'cross-site' || origin && origin !== `http://${host}` && !(development && origin === browserUrl))) {
      const allowedPreviewAsset = /^\/preview\/[a-z0-9-]+\/(?:css\/site\.css|site-runtime\.js|assets\/[a-z0-9-]+\.(?:png|jpg|webp))$/.test(pathname);
      if (!allowedPreviewAsset) throw problem(403,'只允许从 Labs Design 访问。');
    }
    if (!get && (origin !== `http://${host}` && !(development && origin === browserUrl) || request.headers['sec-fetch-site'] === 'cross-site')) throw problem(403,'只允许从 Labs Design 提交。');

    if (get && pathname === '/api/health') return json(response,200,{ok:true,port:request.socket.localPort});
    // T38：专业工作台（原画板）的节点真实执行登记到任务记录；完成时把候选图存为任务结果，由用户在结果页采用。
    if (method === 'POST' && pathname === '/api/canvas-jobs') {
      const data = await input(request);
      project(data.projectId);
      const node = {id:text(data.node?.id,80,true),title:text(data.node?.title,120,true)};
      const job = {id:uid(),name:text(data.name,120,true),projectId:data.projectId,version:null,status:'running',inputs:{},nodes:[node],currentNode:node.id,completed:[],createdAt:now(),source:'canvas'};
      store.update(state => {state.jobs.unshift(job);});
      return json(response,201,job);
    }
    const canvasJob = pathname.match(/^\/api\/canvas-jobs\/([a-z0-9-]+)$/);
    if (canvasJob && method === 'PUT') {
      const data = await input(request);
      const job = find(store.read().jobs,canvasJob[1]);
      if (job.source !== 'canvas' || job.status !== 'running') throw problem(409,'该任务已结束。');
      if (data.status === 'interrupted') {
        return json(response,200,store.update(state => Object.assign(find(state.jobs,job.id),{status:'interrupted',error:text(data.error??'节点执行失败。',500)||'节点执行失败。'})));
      }
      const candidates = [];
      for (const item of (Array.isArray(data.candidates) ? data.candidates : []).slice(0,8)) {
        const url = new URL(String(item?.url ?? ''),'http://labs.local');
        if (!url.pathname.startsWith('/node-canvas/api/')) continue;
        const {bytes,mime} = await nodeCanvas.fetchBytes(url.pathname.slice('/node-canvas'.length)+url.search);
        if (!imageType(mime)) continue;
        const title = text(item.title ?? job.name,120) || job.name;
        const image = await saveImage(store,paths.assets,{mime,name:title,bytes,projectId:job.projectId,source:'专业工作台 · '+job.name,jobId:job.id});
        candidates.push({id:image.id,title,role:'candidate'});
      }
      return json(response,200,store.update(state => {
        const record = find(state.jobs,job.id);
        Object.assign(record,{status:'done',completed:record.nodes.map(node=>node.id),candidates,...(candidates[0]?{result:candidates[0].id}:{result:'节点已完成，没有可入库的图片结果。'})});
        notify(state,`${record.name}已完成，可在任务记录采用结果`,'tasks');
        return record;
      }));
    }
    // 原画板（apps/node-canvas）的接口：通过上面的来源校验后转发给画板后台子进程。
    if (pathname.startsWith('/node-canvas/api/')) return nodeCanvas.proxy(request,response,request.url.slice('/node-canvas'.length));
    const loginAction = pathname.match(/^\/api\/account\/(login|cancel|logout)$/);
    if (method === 'POST' && loginAction && browserLogin) {
      return json(response,200,await browserLogin.handle(loginAction[1]));
    }
    if (get && pathname === '/api/state') {
      const {websiteVersions, team:teamSettings, ...workspace}=store.read();
      if (team.active()) await team.refresh();
      return json(response,200,{...workspace,events:team.active()?team.events():workspace.events,team:team.publicState(),account,port:request.socket.localPort,dataRoot:root});
    }
    if (method === 'POST' && pathname === '/api/projects') {
      const payload = await input(request);
      const item = {id:uid(),name:text(payload.name,120,true),brief:text(payload.brief ?? '',4000),notes:'',style:'editorial',
        sections:[],websiteVersion:0,website:null,updatedAt:now(),mock:false};
      if (payload.sections !== undefined || payload.style !== undefined) {
        Object.assign(item, projectPatch({...item,style:payload.style,sections:payload.sections}));
      }
      store.update(state => state.projects.unshift(item));
      return json(response,201,item);
    }
    let match = pathname.match(/^\/api\/projects\/([a-z0-9-]+)$/);
    if (match && method === 'PUT') {
      const patch = projectPatch(await input(request));
      project(match[1]);
      return json(response,200,store.update(state => {
        const item = find(state.projects,match[1]);
        if (item.name !== patch.name || item.style !== patch.style || JSON.stringify(item.sections)!==JSON.stringify(patch.sections)) item.website = null;
        Object.assign(item,patch,{updatedAt:now()});
        return item;
      }));
    }
    match=pathname.match(/^\/api\/projects\/([a-z0-9-]+)\/website-versions(?:\/([a-z0-9-]+)\/restore)?$/);
    if(match){
      const item=project(match[1]);
      if(get&&!match[2]){
        const records=(store.read().websiteVersions??[]).filter(version=>version.projectId===item.id);
        const versions=records.map(({projectId, snapshot, ...record})=>record);
        if(item.website&&!versions.some(record=>record.id===item.website.id)){
          versions.unshift({...item.website,name:item.name,sectionCount:item.sections.length,restorable:false});
        }
        return json(response,200,versions);
      }
      if(method==='POST'&&match[2]){
        if(rendering.has(item.id))throw problem(409,'正在渲染该项目，请等待这次渲染完成。');
        const {expectedUpdatedAt}=await input(request);
        const record=(store.read().websiteVersions??[]).find(version=>version.projectId===item.id&&version.id===match[2]);
        if(!record)throw problem(404,'找不到该项目的设计版本。');
        return json(response,200,store.update(state=>{
          const active=find(state.projects,item.id);
          if(active.updatedAt!==expectedUpdatedAt)throw problem(409,'当前项目已更新，请重新查看后再恢复。');
          const {snapshot,projectId,name,sectionCount,restorable,...website}=record;
          Object.assign(active,snapshot,{website,updatedAt:now()});
          return active;
        }));
      }
    }
    match = pathname.match(/^\/api\/projects\/([a-z0-9-]+)\/suggest-content$/);
    if (match && method==='POST') {
      const item=project(match[1]);
      const {instructions,model}=await input(request);
      const {suggestWebsiteContent}=await import('./website/pi.mjs');
      return json(response,200,await suggestWebsiteContent(item,{instructions,model}));
    }
    match = pathname.match(/^\/api\/projects\/([a-z0-9-]+)\/(render|export)$/);
    if (match && method === 'POST') {
      const item = project(match[1]);
      if (match[2] === 'render') {
        if (rendering.has(item.id)) throw problem(409,'正在检查该网站，请稍候。');
        rendering.add(item.id);
        try {
          const result = await renderWebsite(item,paths.renders,store.read().settings.browserPath,{
            assets:store.read().assets.filter(asset=>asset.projectId===item.id&&asset.adopted),assetDirectory:paths.assets
          });
          return json(response,201,store.update(state => {
            const active = find(state.projects,item.id);
            active.websiteVersion = result.version;
            const snapshot={name:item.name,brief:item.brief,style:item.style,sections:item.sections};
            (state.websiteVersions??=[]).unshift({...result,projectId:item.id,name:item.name,sectionCount:item.sections.length,restorable:true,snapshot});
            if (active.name === item.name && active.style === item.style && JSON.stringify(active.sections) === JSON.stringify(item.sections)) active.website = result;
            return active;
          }));
        } finally { rendering.delete(item.id); }
      }
      const record = {id:uid(),projectId:item.id,version:item.website?.version,at:now(),name:`${item.name}-v${item.website?.version ?? item.websiteVersion}.zip`};
      try {
        await websiteZip(item.website,paths.renders,paths.exports,record.id);
        record.status = 'ok';
      } catch (error) {
        record.status = 'failed';
        record.error = error.message;
        store.update(state => state.exports.unshift(record));
        throw error;
      }
      store.update(state => state.exports.unshift(record));
      return json(response,201,record);
    }
    match = pathname.match(/^\/api\/assets\/([a-z0-9-]+)\/adopt$/);
    if (match && method === 'POST') return json(response,200,store.update(state => {
      const image = find(state.assets,match[1]);
      image.adopted = true;
      return image;
    }));
    if (method === 'POST' && pathname === '/api/assets') {
      const id = request.headers['x-project-id'];
      const mime = request.headers['content-type'];
      project(id);
      if (!imageType(mime)) throw problem(422,'请选择 PNG、JPEG 或 WebP。');
      let name;
      try { name = decodeURIComponent(request.headers['x-file-name'] ?? '图片'); }
      catch { throw problem(422,'素材名称无效。'); }
      return json(response,201,await saveImage(store,paths.assets,{mime,name:text(name,200,true),bytes:await body(request,15*1024*1024),projectId:id,source:'用户导入'}));
    }
    if (method === 'POST' && pathname === '/api/captures') {
      if (capturing) throw problem(409,'已有网页正在捕获。');
      const {url,projectId,size='all',scripts=true} = await input(request);
      project(projectId);
      if (!['all','pc','mobile'].includes(size)||typeof scripts!=='boolean') throw problem(422,'请选择有效的捕获模式。');
      let address;
      try {address=captureUrl(text(url,2048,true)).href;} catch {throw problem(422,'请输入可公开访问的网页地址，需包含 http:// 或 https://。');}
      capturing = true;
      const id = uid();
      const directory = join(paths.captures,id);
      try {
        const capture = await capturePage(address,directory,store.read().settings.browserPath,{size,scripts});
        const record = {...capture,id,projectId,at:now()};
        store.update(state => state.captures.unshift(record));
        return json(response,201,record);
      } catch (error) {
        await rm(directory,{recursive:true,force:true});
        throw problem(422,error.message?.includes('HTTP ') ? error.message : '捕获未完成。请检查链接、网络和 Chromium，或关闭网页脚本后重试。');
      } finally { capturing = false; }
    }
    match=pathname.match(/^\/api\/captures\/([a-z0-9-]+)\/(layers|figma|assets)$/);
    if(match){
      const capture=find(store.read().captures,match[1]);
      if(!capture.views)throw problem(422,'此历史记录只有截图。请重新捕获以获取可编辑图层。');
      const source=join(paths.captures,capture.id);
      if(get&&match[2]==='layers'){
        const bundle=await readCapture(source);
        const size=new URL(request.url,'http://127.0.0.1').searchParams.get('size');
        const view=Object.hasOwn(bundle.views,size)?bundle.views[size]:Object.values(bundle.views)[0];
        const layers=[];
        function walk(node,depth){
          if(!node||layers.length>=100)return;
          layers.push({name:String(node.name??node.tag??node.type).slice(0,130),type:node.type,depth:Math.min(depth,8),
            text:typeof node.text==='string'?node.text.slice(0,160):undefined});
          for(const child of node.children??[])walk(child,depth+1);
        }
        walk(view.dom.root,0);
        return json(response,200,{layers,fonts:view.dom.fonts,stats:view.dom.stats,assets:Object.entries(view.assets).map(([id,asset])=>({id,mime:asset.mime,bytes:asset.bytes}))});
      }
      if(method==='POST'&&match[2]==='figma'){
        const id=uid();
        const name=`${capture.title.slice(0,90).replace(/[\\/:*?"<>|]/g,'-')}-Figma.zip`;
        const path=join(paths.exports,id+'.zip');
        await writeFigmaBundle(source,renderer,path);
        const record={id,name,projectId:capture.projectId,captureId:capture.id,target:'figma',status:'ok',at:now()};
        store.update(state=>state.exports.unshift(record));
        return json(response,201,record);
      }
      if(method==='POST'&&match[2]==='assets'){
        const {keys}=await input(request);
        if(!Array.isArray(keys)||!keys.length||keys.length>64||keys.some(key=>typeof key!=='string'||!/^[a-f0-9]{64}\.(?:png|gif|jpg)$/.test(key)))throw problem(422,'请选择有效素材。');
        const bundle=await readCapture(source);
        const items=Object.assign({},...Object.values(bundle.views).map(view=>view.assets));
        if(importingCaptureAssets.has(capture.id))throw problem(409,'正在将该快照的素材加入项目。');
        importingCaptureAssets.add(capture.id);
        try {
          let imported=0;
          const chosen=[...new Set(keys)].map(key=>[key,items[key]]).filter(([,item])=>item&&imageType(item.mime));
          for(const [key,item] of chosen){
            const tag='网页捕获 '+capture.id+' / '+key;
            if(store.read().assets.some(asset=>asset.projectId===capture.projectId&&asset.source===tag))continue;
            await saveImage(store,paths.assets,{mime:item.mime,name:capture.title.slice(0,60)+' · '+key.slice(0,8),bytes:Buffer.from(item.data,'base64'),projectId:capture.projectId,source:tag});
            imported++;
          }
          return json(response,201,{imported,existing:chosen.length-imported,omitted:new Set(keys).size-chosen.length});
        } finally {importingCaptureAssets.delete(capture.id);}
      }
    }
    if (method === 'POST' && pathname === '/api/team/host') return json(response,201,await team.host((await input(request)).name));
    if (method === 'POST' && pathname === '/api/team/join') {
      const {hubUrl,code,name} = await input(request);
      return json(response,201,await team.member(hubUrl,code,name));
    }
    if (method === 'POST' && pathname === '/api/team/leave') {await team.leave();return json(response,200,{mode:'off'});}
    if (method === 'POST' && pathname === '/api/team/code') return json(response,200,team.resetCode());
    match = pathname.match(/^\/api\/calendar(?:\/([a-z0-9-]+))?$/);
    if (match && team.active() && ['PUT','POST'].includes(method)) {
      const record = await team.save(match[1],await input(request));
      store.update(state => notify(state,`${record.title}已同步到团队日历`,'calendar'));
      return json(response,201,record);
    }
    if (match?.[1] && team.active() && method === 'DELETE') {await team.remove(match[1]);return json(response,200,{ok:true});}
    if (match && ['PUT','POST'].includes(method)) {
      const data = await input(request);
      const owner = localOwner();
      const change = eventPatch(data,owner);
      return json(response,201,store.update(state => {
        const existing = match[1] ? find(state.events,match[1]) : null;
        if (existing && existing.owner !== owner) throw problem(403,'只有主责人可以修改排期。');
        if (existing && existing.updatedAt !== data.updatedAt) throw problem(409,'排期已更新。请关闭编辑后重新打开。');
        const record = {id:existing?.id ?? uid(),...change,updatedAt:now()};
        if (existing) Object.assign(existing,record);
        else state.events.push(record);
        notify(state,`${record.title}已保存到本机日历`,'calendar');
        return record;
      }));
    }
    if (match?.[1] && method === 'DELETE') {
      store.update(state => {
        const event = find(state.events,match[1]);
        if (event.owner !== localOwner()) throw problem(403,'只有主责人可以移除排期。');
        state.events = state.events.filter(item => item.id !== event.id);
      });
      return json(response,200,{ok:true});
    }
    if (method === 'PUT' && pathname === '/api/settings') {
      const data = await input(request);
      const alphaProject = text(data.alphaProject,12);
      if (alphaProject && !/^\d+$/.test(alphaProject)) throw problem(422,'请输入数字项目编号。');
      const browserPath = text(data.browserPath,1024);
      return json(response,200,store.update(state => Object.assign(state.settings,{alphaProject,browserPath})));
    }
    if (method === 'POST' && pathname === '/api/notices/read') {
      store.update(state => state.notices.forEach(item => {item.read=true;}));
      return json(response,200,{ok:true});
    }
    if (method === 'POST' && pathname === '/api/styles/favorite') {
      const {id} = await input(request);
      if (!Object.hasOwn(styles,id)) throw problem(404,'风格不存在。');
      store.update(state => {
        state.favoriteStyles = state.favoriteStyles.includes(id) ? state.favoriteStyles.filter(item=>item!==id) : [...state.favoriteStyles,id];
      });
      return json(response,200,{ok:true});
    }

    if (!get || pathname.startsWith('/api/')) throw problem(404,'找不到这个入口。');
    match = pathname.match(/^\/preview\/([a-z0-9-]+)\/(index\.html|css\/site\.css|site-runtime\.js|assets\/[a-z0-9-]+\.(?:png|jpg|webp)|preview-(?:desktop|mobile)\.png)$/);
    if (match) {
      const policy = "default-src 'none'; style-src http://"+host+" 'unsafe-inline'; script-src http://"+host+"; img-src http://"+host+" data:; connect-src 'none'; form-action 'none'; base-uri 'none'; sandbox allow-scripts";
      return serve(request,response,join(paths.renders,match[1],match[2]),{'content-security-policy':policy,'cross-origin-resource-policy':'cross-origin'});
    }
    match=pathname.match(/^\/media\/capture-assets\/([a-z0-9-]+)\/([a-f0-9]{64}\.(?:png|gif|jpg))$/);
    if(match){
      const record=find(store.read().captures,match[1]);
      if(!record.views)throw problem(404,'找不到素材。');
      const bundle=await readCapture(join(paths.captures,record.id));
      const asset=Object.values(bundle.views).map(view=>view.assets[match[2]]).find(Boolean);
      if(!asset||!['image/png','image/jpeg','image/gif'].includes(asset.mime))throw problem(404,'找不到素材。');
      const bytes=Buffer.from(asset.data,'base64');
      response.writeHead(200,{'content-type':asset.mime,'content-length':bytes.length,'cache-control':'private, max-age=3600','content-security-policy':'sandbox'});
      return response.end(method==='HEAD'?undefined:bytes);
    }
    match = pathname.match(/^\/media\/(assets|captures)\/([a-z0-9-]+)$/);
    if (match) {
      const entry = find(store.read()[match[1]],match[2]);
      const size=new URL(request.url,'http://127.0.0.1').searchParams.get('size');
      const view=entry.views&&(Object.hasOwn(entry.views,size)?entry.views[size]:Object.values(entry.views)[0]);
      const capturePath=view ? join(paths.captures,entry.id,view.screenshot) : join(paths.captures,entry.id+'.png');
      return serve(request,response,match[1]==='assets' ? imagePath(paths.assets,entry) : capturePath);
    }
    match=pathname.match(/^\/download\/vector\/([a-z0-9-]+)\/(svg|report)$/);
    if(match){
      const asset=find(store.read().assets,match[1]);
      if(!asset.vector)throw problem(404,'此素材没有矢量成果。');
      const suffix=match[2]==='svg'?'.svg':'.vector.json';
      return serve(request,response,join(paths.assets,asset.id+suffix),{
        'content-disposition':'attachment; filename="labs-'+asset.id+suffix+'"',
        'content-security-policy':"default-src 'none'; sandbox"
      });
    }
    match = pathname.match(/^\/download\/([a-z0-9-]+)$/);
    if (match) {
      const entry = find(store.read().exports,match[1]);
      if (entry.status !== 'ok') throw problem(404,'这次导出没有生成文件。');
      return serve(request,response,join(paths.exports,entry.id+'.zip'),{'content-disposition':"attachment; filename*=UTF-8''"+encodeURIComponent(entry.name)});
    }
    const file = pathname==='/' ? join(renderer,'index.html') : resolve(renderer,'.'+decodeURIComponent(pathname));
    if (!file.startsWith(resolve(renderer)+sep)) throw problem(404,'找不到文件。');
    // 原画板页只允许被 Labs 自己（同源）嵌入，其余页面禁止被嵌入。
    const ancestors = file === join(renderer,'node-canvas.html') ? "'self'" : "'none'";
    return serve(request,response,file,{'content-security-policy':"default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; connect-src 'self'; frame-src 'self'; base-uri 'none'; object-src 'none'; form-action 'self'; frame-ancestors "+ancestors});
  }
  const server = createServer((request,response) => {
    route(request,response).catch(error => {
      if (response.headersSent) return response.destroy();
      const status = error.status ?? 500;
      if (status === 500) console.error(error.stack);
      json(response,status,{code:`LABS_${status}`,message:status === 500 ? '本机服务暂时无法完成该操作。' : error.message,retryable:status>=500});
    });
  });
  for (const port of ports) {
    try {
      await new Promise((ready,fail) => {
        const failed = error => {server.off('listening',listening);fail(error);};
        const listening = () => {server.off('error',failed);ready();};
        server.once('error',failed).once('listening',listening).listen(port,'127.0.0.1');
      });
      break;
    } catch (error) { if (error.code !== 'EADDRINUSE') throw error; }
  }
  if (!server.listening) throw new Error('本机服务端口 4600–4610 全部被占用。');
  return {port:server.address().port, close:async()=>{await nodeCanvas.close();await team.close();await browserLogin?.close();await new Promise((ready,fail)=>server.close(error=>error?fail(error):ready()));},
    setAccount(state,snapshot) {account=state; alpha.update(snapshot);}};
}
