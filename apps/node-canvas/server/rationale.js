import {provenanceMode} from '../shared/provenance.js';
export function createRationaleService({credential,readImage,upload,resolveProvenance,call}) {
  return async function describe(payload={}) {
    const bad=message=>{throw Object.assign(new Error(message),{status:400});};
    const image=payload.image;
    if(!(typeof image==='string'&&/^data:image\/(png|jpeg|webp);base64,/.test(image))&&!(image&&typeof image==='object'&&!Array.isArray(image)&&(image.fileId||image.assetId||(image.historyId&&image.file))))bad('请选择一张图片或连接已生成的图像。');
    const context=payload.context??'';
    if(typeof context!=='string'||context.length>2000)bad('补充背景最多 2000 字。');
    const cred={workflowId:credential.workflowId,token:credential.token};
    if(!cred.workflowId||!cred.token)bad('当前项目尚未配置英文设计说明，请打开新版应用。');
    const provenance=resolveProvenance(image),sourceMode=provenanceMode(provenance);
    const origin_context=sourceMode==='image_only'?'':JSON.stringify(provenance);
    if(origin_context.length>60000)bad('图片来源信息过长，请使用上传图片模式并补充必要背景。');
    const file=await upload(await readImage(image),cred);
    const result=await call({image:file,origin_context,context:context.trim()},cred);
    if(result.status!=='succeeded')throw Error('设计说明生成失败：'+(result.error?.message||result.status||'未返回成功状态'));
    const text=result.outputs?.description?.trim();
    if(!text)throw Error('工作流未返回英文设计说明，请重试。');
    return {ok:true,text,sourceMode,provenance,workflowId:cred.workflowId,elapsedMs:result.elapsed_time_ms};
  };
}
