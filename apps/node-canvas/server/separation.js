import {DEFAULT_FOREGROUND} from '../shared/separation.js';
export function createSeparationService({credential,readImage,upload,call,archive}) {
 return async function separate(payload={}) {
  const bad=message=>{throw Object.assign(Error(message),{status:400})};
  const source=payload.image;
  if(!(typeof source==='string'?/^data:image\/(png|jpeg|webp);base64,/.test(source):source&&typeof source==='object'&&!Array.isArray(source)&&(source.fileId||source.assetId||(source.historyId&&source.file))))bad('请选择原图。');
  const subjects=payload.subjects??DEFAULT_FOREGROUND;
  if(typeof subjects!=='string'||subjects.length>1000)bad('前景描述最多 1000 字。');
  const cred={workflowId:credential.workflowId,token:credential.token};
  if(!cred.workflowId||!cred.token)bad('当前项目尚未配置前景背景分离工作流，请更新应用。');
  const image=await readImage(source);
  const data=await call({image:await upload(image,cred),subjects:subjects.trim()||DEFAULT_FOREGROUND},cred);
  if(data.status!=='succeeded')throw Error('前景背景分离失败：'+(data.error?.message||data.status||'服务未返回成功状态'));
  const candidates=['foreground','background'].map(role=>{
   const files=data.outputs?.[role];if(!Array.isArray(files)||files.length!==1||!files[0]?.id)throw Error('分离未返回完整的前景图和背景图，请重试。');
   const f=files[0];return {id:f.id,mime:f.mime_type,name:f.file_name,size:f.size,workflowId:cred.workflowId,role};
  });
  return archive({result:{workflowId:cred.workflowId,titles:['前景图（纯白底）','补全背景'],prompt:subjects.trim()||DEFAULT_FOREGROUND,candidates,elapsedMs:data.elapsed_time_ms,usage:data.usage,requestId:data.request_id},image,credential:cred});
 };
}
