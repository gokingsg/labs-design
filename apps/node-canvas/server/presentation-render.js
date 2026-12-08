import {randomUUID} from 'node:crypto';

export const PRESENTATION_RENDER_LIMITS=Object.freeze({maxHtmlBytes:32*1024*1024,maxResultBytes:20*1024*1024,maxPages:30});
const error=(message,code='PRESENTATION_RENDER_FAILED',status=502)=>Object.assign(new Error(message),{code,status});
export function validateRenderRequest({html,pageCount}={}){
 if(typeof html!=='string'||!html.trim()||Buffer.byteLength(html)>PRESENTATION_RENDER_LIMITS.maxHtmlBytes)throw error('演示 HTML 为空或超过 32 MiB。','PRESENTATION_RENDER_INPUT',400);
 if(!Number.isInteger(pageCount)||pageCount<1||pageCount>30)throw error('浏览器渲染页数必须为 1–30。','PRESENTATION_RENDER_INPUT',400);
 return {html,pageCount};
}
export function validateRenderResult(value,pageCount){
 if(!value||value.rendered!==true||!Array.isArray(value.pages)||value.pages.length!==pageCount||!value.diagnostics||typeof value.diagnostics!=='object')throw error('浏览器没有返回完整的真实页面截图。');
 let bytes=0;
 const check=(p)=>{
  if(!p||!Number.isInteger(p.width)||p.width<640||p.width>1920||!Number.isInteger(p.height)||p.height<360||p.height>3600||typeof p.png!=='string'||p.png.length%4||!/^[A-Za-z0-9+/]+={0,2}$/.test(p.png))throw error('浏览器截图格式无效。');
  bytes+=p.png.length;if(bytes>PRESENTATION_RENDER_LIMITS.maxResultBytes)throw error('浏览器截图超过 20 MiB 传输预算。');
  const png=Buffer.from(p.png,'base64');
  if(png.length<24||!png.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10]))||png.readUInt32BE(16)!==p.width||png.readUInt32BE(20)!==p.height)throw error('浏览器截图不是匹配尺寸的 PNG。');
 };
 value.pages.forEach((p,i)=>{if(p.page!==i+1)throw error('浏览器截图顺序无效。');check(p);});
 if(value.contactSheets!==undefined){if(!Array.isArray(value.contactSheets)||value.contactSheets.length>6)throw error('浏览器联系表数量无效。');value.contactSheets.forEach(check);}
 return value;
}
/** A single-flight bounded queue. renderer is a trusted DI browser adapter, never
 * model code. No IPC/browser means explicit failure, not a simulated review.
 * Call close() during server shutdown. Returned screenshots are evidence for a
 * visual Agent; diagnostics alone never mean that a human/Agent saw the pages. */
export function createPresentationRenderBroker({transport=process,renderer,timeoutMs=90000,maxQueue=2}={}){
 if(renderer!==undefined&&typeof renderer!=='function')throw new TypeError('renderer must be a function');
 if(!Number.isFinite(timeoutMs)||timeoutMs<1||!Number.isInteger(maxQueue)||maxQueue<0||maxQueue>10)throw new TypeError('Invalid renderer queue options');
 let closed=false,active=null;const queue=[];
 const available=()=>typeof transport?.send==='function'&&transport.connected!==false;
 const finish=(job,err,result)=>{
  if(active!==job)return;clearTimeout(job.timer);active=null;
  err?job.reject(err):job.resolve(result);pump();
 };
 const pump=()=>{
  if(closed||active||!queue.length)return;const job=active=queue.shift();
  job.timer=setTimeout(()=>{
   if(!renderer&&available())try{transport.send({type:'presentation-render-cancel',id:job.id});}catch{}
   finish(job,error('浏览器截图超时；未完成视觉复核。','PRESENTATION_RENDER_TIMEOUT',504));
  },timeoutMs);
  if(renderer){Promise.resolve().then(()=>renderer(job.request)).then(result=>{try{finish(job,null,validateRenderResult(result,job.request.pageCount));}catch(e){finish(job,e);}},e=>finish(job,e));return;}
  if(!available()){finish(job,error('没有可用的 Electron 浏览器截图通道；未执行视觉复核。','PRESENTATION_RENDER_UNAVAILABLE',503));return;}
  try{transport.send({type:'presentation-render',id:job.id,...job.request},err=>{if(err)finish(job,error('浏览器 IPC 发送失败。'));});}catch(e){finish(job,error('浏览器 IPC 发送失败：'+e.message));}
 };
 const onMessage=message=>{
  if(!message||message.type!=='presentation-render-result'||!active||message.id!==active.id)return;
  const job=active;
  if(message.error){finish(job,error(String(message.error.message||'浏览器截图失败。').slice(0,1000),String(message.error.code||'PRESENTATION_RENDER_FAILED')));return;}
  try{finish(job,null,validateRenderResult(message.result,job.request.pageCount));}catch(e){finish(job,e);}
 };
 const close=()=>{if(closed)return;closed=true;transport?.removeListener?.('message',onMessage);transport?.removeListener?.('disconnect',close);const err=error('浏览器截图通道已关闭。','PRESENTATION_RENDER_UNAVAILABLE',503);if(active){clearTimeout(active.timer);active.reject(err);active=null;}for(const job of queue.splice(0))job.reject(err);};
 if(!renderer){transport?.on?.('message',onMessage);transport?.once?.('disconnect',close);}
 return {render(request){let checked;try{checked=validateRenderRequest(request);}catch(e){return Promise.reject(e);}if(closed)return Promise.reject(error('浏览器截图通道已关闭。','PRESENTATION_RENDER_UNAVAILABLE',503));if(active&&queue.length>=maxQueue)return Promise.reject(error('浏览器截图队列已满，请稍后重试。','PRESENTATION_RENDER_BUSY',429));return new Promise((resolve,reject)=>{queue.push({id:randomUUID(),request:checked,resolve,reject});pump();});},close};
}
