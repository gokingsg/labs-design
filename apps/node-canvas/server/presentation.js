import {validatePresentationRequest} from '../shared/presentation.js';
import {resolvePresentationAssets} from './presentation-fast.js';
import {compactPresentationQuery,parseAgentPresentationPackage} from './presentation-agent.js';

export const PRESENTATION_CHATFLOW_ID='29458';
export const PRESENTATION_VERSION='4.0';
const MAX_STREAM_BYTES=32*1024*1024;
const fail=(message,status=502)=>{throw Object.assign(new Error(message),{status});};
const validId=value=>typeof value==='string'&&/^[A-Za-z0-9_-]{1,200}$/.test(value);

function fileMetadata(file){
 if(!file||!validId(file.id))return null;
 const name=String(file.file_name||file.name||'presentation-file').replace(/[\x00-\x1f\x7f]/g,'').slice(0,240);
 const mime=typeof file.mime_type==='string'?file.mime_type:typeof file.mime==='string'?file.mime:'application/octet-stream';
 const type=/\.html?$/i.test(name)||/^text\/html\b/i.test(mime)?'html':/\.pptx$/i.test(name)||mime==='application/vnd.openxmlformats-officedocument.presentationml.presentation'?'pptx':/\.pdf$/i.test(name)||mime==='application/pdf'?'pdf':/^image\//i.test(mime)?'image':'file';
 return {id:file.id,name,mime,type,...(Number.isFinite(file.size)&&file.size>=0?{size:file.size}:{})};
}

/** Parse the public Alpha chatflow SSE protocol, never tool results or reasoning.
 * Requires a real terminal message.end. Incomplete/aborted streams cannot succeed.
 * Only explicit top-level message(type=file) events create downloadable files.
 */
export async function parsePresentationResponse(response){
 if(!response||typeof response.status!=='number'||typeof response.headers?.get!=='function')fail('演示服务响应无效。');
 if(!response.ok){
  let code='',detail='';
  try{const body=await response.json();code=typeof body?.error?.code==='string'?body.error.code:'';detail=typeof body?.error?.message==='string'?body.error.message:typeof body?.message==='string'?body.message:'';if(Array.isArray(body?.fields)){const fields=body.fields.slice(0,4).filter(f=>typeof f?.field==='string'&&typeof f?.error==='string').map(f=>`${f.field}: ${f.error}`);if(fields.length)detail+=' ['+fields.join('; ')+']';}}catch{}
  const safe=value=>value.replace(/[\x00-\x1f\x7f]/g,' ').replace(/Bearer\s+\S+|(?:sk|sess|token)[-_][A-Za-z0-9_-]{12,}/gi,'[redacted]').slice(0,320);
  throw Object.assign(new Error(`演示服务请求失败（HTTP ${response.status}）${detail?'：'+safe(detail):'。'}`),{status:502,code:code?safe(code):'PRESENTATION_UPSTREAM_HTTP',upstreamStatus:response.status});
 }
 if(!/^text\/event-stream\b/i.test(response.headers.get('content-type')||''))fail('演示服务没有返回预期的事件流。');
 if(!response.body)fail('演示服务返回了空事件流。');
 let buffer='',eventName='',dataLines=[],text='',terminal=null,conversationId='',requestId='',bytes=0;
 const files=new Map();
 const frame=()=>{
  const event=eventName||'message',raw=dataLines.join('\n');eventName='';dataLines=[];
  if(!raw)return;
  if(raw==='[DONE]')return; // Transport sentinel is not execution confirmation.
  let payload;try{payload=JSON.parse(raw);}catch{fail('演示服务事件数据损坏。');}
  if(!payload||typeof payload!=='object')fail('演示服务事件格式无效。');
  const data=payload.data&&typeof payload.data==='object'?payload.data:payload;
  if(terminal)fail('演示服务在结束后仍返回了数据。');
  if(payload.error||data.error||/(?:^|\.)(?:error|aborted|failed)$/.test(event)||event==='input.required'||event.startsWith('auth.'))fail('演示服务执行失败或需要额外授权，请稍后重试。');
  if(event==='message.end'){
   const status=data.status||payload.status;
   if(status&&!['succeeded','completed'].includes(status))fail('演示服务未成功完成。');
   const nodes=data.executed_nodes||payload.executed_nodes||[];
   if(Array.isArray(nodes)&&nodes.some(n=>n?.error||['aborted','failed','error'].includes(n?.status)))fail('演示服务节点执行失败。');
   terminal=data;conversationId=data.conversation_id||payload.conversation_id||conversationId;requestId=data.request_id||payload.request_id||requestId;return;
  }
  if(event!=='message')return;
  const message=data.message&&typeof data.message==='object'?data.message:data;
  if(data.sub_agent_call_id||payload.sub_agent_call_id||message.sub_agent_call_id)return;
  conversationId=data.conversation_id||payload.conversation_id||conversationId;
  if(message.type==='text'&&typeof message.text==='string')text+=message.text;
  if(message.type==='file'){
   const file=fileMetadata(message.file);
   if(!file)fail('演示服务返回了无效的文件引用。');
   files.set(file.id,file);
  }
 };
 const line=value=>{
  if(value===''){frame();return;}
  if(value.startsWith(':'))return;
  const colon=value.indexOf(':'),field=colon<0?value:value.slice(0,colon);
  let v=colon<0?'':value.slice(colon+1);if(v.startsWith(' '))v=v.slice(1);
  if(field==='event')eventName=v;else if(field==='data')dataLines.push(v);
 };
 const reader=response.body.getReader(),decoder=new TextDecoder();
 let complete=false;
 try{
  while(true){
   const {done,value}=await reader.read();if(done)break;
   bytes+=value.byteLength;if(bytes>MAX_STREAM_BYTES)fail('演示服务响应过大。');
   buffer+=decoder.decode(value,{stream:true});
   // CRLF can be split across network chunks; wait for the following LF.
   let match;while((match=/\r\n|\n|\r(?!$)/.exec(buffer))){const end=match.index;line(buffer.slice(0,end));buffer=buffer.slice(end+match[0].length);}
  }
  buffer+=decoder.decode();if(buffer.endsWith('\r'))buffer=buffer.slice(0,-1);
  if(buffer)line(buffer);if(dataLines.length)frame();
  if(!terminal)fail('演示服务连接提前结束，未确认生成完成。');
  if(!text.trim()&&!files.size)fail('演示服务完成但没有返回内容或文件。');
  complete=true;
  return {text,files:[...files.values()],conversationId,requestId,...(Number.isFinite(terminal.elapsed_time_ms)?{elapsedMs:terminal.elapsed_time_ms}:{}),status:'completed'};
 }finally{
  if(!complete)await reader.cancel().catch(()=>{});
  reader.releaseLock();
 }
}

/** DI contract:
 * readImage(source) -> {buf:Buffer|Uint8Array,mime:string,name:string}
 * runChatflow({query,style_pack,palette_json,assets_json,conversation_id?})
 *   -> fetch Response (SSE), pinned by the host to 29458/run/4.0.
 * vision:true uploads original files for actual image understanding; bytes are
 * also bound unchanged downstream. Exactly one initial design invocation follows validation. The Agent authors
 * CSS around the neutral structure kit; its active HTML remains untrusted and
 * requires the host's unique-origin preview sandbox and browser review.
 */
export function createPresentationService({readImage,runChatflow,uploadFile,vision=false}={}){
 if(typeof runChatflow!=='function')throw new TypeError('runChatflow is required');
 return async function presentation(payload){
  const started=performance.now();
  let p;try{p=validatePresentationRequest(payload);}catch(error){fail(error.message,400);}
  const conversationId=p.conversationId??p.conversation_id;
  if(conversationId!==undefined&&!validId(conversationId))fail('演示会话编号无效。',400);
  const validated=performance.now();
  const {assets,imageCount,totalBytes}=await resolvePresentationAssets(p,readImage);
  const imagesRead=performance.now();
  const input={query:compactPresentationQuery(p,imageCount),style_pack:p.style,palette_json:p.palette?JSON.stringify({colors:p.palette.colors.map(({hex,role})=>({hex,role}))}):'',assets_json:JSON.stringify(assets),...(conversationId?{conversation_id:conversationId}:{})};
  const sourceFiles=[];
   if(vision){
    if(typeof uploadFile!=='function')fail('视觉设计素材上传服务不可用。',503);
    for(const [i,src] of [assets.logo,...assets.attachments].entries()){
     if(!src)continue;
     const [head,b64]=src.split(',');const mime=head.slice(5).split(';')[0];
     const uploaded=await uploadFile({buf:Buffer.from(b64,'base64'),mime,name:i===0?'brand-logo.png':`attachment-${i-1}.png`});
     const id=typeof uploaded==='string'?uploaded:uploaded?.id||uploaded?.file_id||uploaded?.data?.file_id||uploaded?.data?.id;
     if(!validId(id))fail('视觉设计素材上传未返回有效文件ID。');
     sourceFiles.push({id,role:i===0?'logo':'attachment',...(i?{index:i-1}:{})});
    }
    const query=JSON.parse(input.query);Object.assign(query,{mode:'design',attachmentCount:assets.attachments.length,hasLogo:Boolean(assets.logo),mediaIndexBase:0,filesManifest:sourceFiles.map((f,fileIndex)=>({...f,id:undefined,fileIndex,role:f.role==='logo'?'original_logo':'attachment'}))});
    input.query=JSON.stringify(query);if(sourceFiles.length)input.files=sourceFiles.map(f=>f.id);
   }
   const result=await parsePresentationResponse(await runChatflow(input));
  const pack=parseAgentPresentationPackage(result.text,p);
  const finished=performance.now();
  const ms=value=>Math.round(value);
  return {ok:true,type:'presentation',...result,...pack,...(vision?{editable:JSON.parse(result.text).editable,qualityContext:{assets,sourceFiles}}:{}),text:`生成${pack.report.page_count}页，Agent统一设计`,files:[],chatflowId:PRESENTATION_CHATFLOW_ID,version:PRESENTATION_VERSION,
   timings:{validationMs:ms(validated-started),readImagesMs:ms(imagesRead-validated),chatflowMs:ms(finished-imagesRead),totalMs:ms(finished-started)},
   stats:{chatflowCalls:1,imageCount,inputImageBytes:totalBytes,queryBytes:Buffer.byteLength(input.query),attachmentCount:p.attachments.length}};
 };
}
