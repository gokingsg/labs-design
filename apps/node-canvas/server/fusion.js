import {fusionProvenance} from '../shared/provenance.js';
// Keep role validation ahead of uploads so incomplete requests never consume a generation.
export function createFusionService({ credential, readImage, upload, call, archive, resolveProvenance=()=>null }) {
  return async function fuse(payload = {}) {
    const bad = message => { throw Object.assign(new Error(message), {status:400}); };
    const valid = v => typeof v === 'string' ? /^data:image\/(png|jpeg|webp);base64,/.test(v)
      : v && typeof v === 'object' && !Array.isArray(v) && (v.fileId || v.assetId || (v.historyId && v.file));
    if (!valid(payload.background)) bad('请选择一张背景图。');
    if (!valid(payload.foreground)) bad('请选择一张前景图。');
    const instruction = payload.instruction ?? '';
    if (typeof instruction !== 'string' || instruction.length > 2000) bad('融合要求最多 2000 字。');
    const cred = {workflowId:credential.workflowId, token:credential.token};
    if (!cred.workflowId || !cred.token) bad('当前项目尚未配置图像融合工作流，请打开更新后的应用。');
    const background = await readImage(payload.background);
    const foreground = await readImage(payload.foreground);
    const input = {background:await upload(background,cred), foreground:await upload(foreground,cred), instruction:instruction.trim()};
    const data = await call(input,cred);
    if (data.status !== 'succeeded') throw new Error('图像融合失败：'+(data.error?.message || data.status || '服务未返回成功状态'));
    const images = data.outputs?.image;
    if (!Array.isArray(images) || images.length !== 1 || !images[0]?.id) throw new Error('图像融合未返回一张有效图片，请重试。');
    const result = {workflowId:cred.workflowId, titles:['融合结果'], prompt:instruction.trim(), candidates:images.map(f=>({id:f.id,mime:f.mime_type,name:f.file_name,size:f.size,workflowId:cred.workflowId,provenance:fusionProvenance(resolveProvenance(payload.background),resolveProvenance(payload.foreground),instruction.trim())})), elapsedMs:data.elapsed_time_ms, usage:data.usage, requestId:data.request_id};
    return archive({result,background,foreground,credential:cred});
  };
}
