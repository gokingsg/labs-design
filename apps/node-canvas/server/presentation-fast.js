// Trusted output contract of the pinned 29458 v2 -> deterministic 29461 renderer.
// This is not an HTML sanitizer: only the server's fixed chatflow endpoint may
// supply this package. User text, legacy file events and arbitrary URLs cannot.
export const FAST_PRESENTATION_KIND='ppt_fast_v1';
export const MAX_PRESENTATION_IMAGE_BYTES=3*1024*1024;
export const MAX_PRESENTATION_TOTAL_IMAGE_BYTES=8*1024*1024;
const fail=(message,status=502)=>{throw Object.assign(new Error(message),{status});};
const object=value=>value!==null&&typeof value==='object'&&!Array.isArray(value);

export function compactPresentationQuery(p){
 return JSON.stringify({brief:p.brief,pageCount:p.pageCount,allowedTemplateIds:p.structures,attachmentPolicy:'append_after_content_pages; display_only_no_visual_understanding'});
}

export function parseFastPresentationPackage(text,p){
 let pack;try{pack=JSON.parse(text);}catch{fail('演示模板服务返回的 JSON 包无效。');}
 if(!object(pack)||pack.kind!==FAST_PRESENTATION_KIND||!object(pack.report))fail('演示模板服务返回了不可信的渲染包。');
 const {report,html}=pack;
 if(report.status==='blocked'||report.delivery_allowed!==true)fail('演示模板渲染校验未通过，未生成可交付文件。');
 if(report.status!=='html_generated_needs_browser_review'||!Array.isArray(report.issues)||report.issues.length)fail('演示模板渲染报告无效或校验未通过。');
 if(typeof html!=='string'||!/^\s*<!doctype html\s*>\s*<html\b/i.test(html)||!/<head\b[^>]*>[\s\S]*<\/head\s*>/i.test(html)||!/<body\b[^>]*>[\s\S]*<\/body\s*>\s*<\/html\s*>\s*$/i.test(html))fail('演示模板服务未返回完整的 HTML 文档。');
 if(!Number.isInteger(report.page_count)||report.page_count<1||report.page_count>36||report.input_page_count!==p.pageCount||report.attachment_page_count!==p.attachments.length||report.page_count!==p.pageCount+p.attachments.length)fail('演示模板页数报告与请求不一致。');
 if(report.style_pack!==p.style||!Array.isArray(report.template_ids)||report.template_ids.length!==report.page_count||report.template_ids.slice(0,p.pageCount).some(id=>!p.structures.includes(id))||report.template_ids.slice(p.pageCount).some(id=>id!=='attachment_image'))fail('演示模板报告与允许的风格或模板不一致。');
 return {html,report};
}

function validRasterBytes(image){
 const bytes=Buffer.from(image.buf),mime=image.mime.toLowerCase();
 if(mime==='image/png')return bytes.length>=24&&bytes.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10]));
 if(mime==='image/jpeg')return bytes.length>=5&&bytes[0]===255&&bytes[1]===216&&bytes[2]===255&&bytes[bytes.length-2]===255&&bytes[bytes.length-1]===217;
 if(mime==='image/webp')return bytes.length>=16&&bytes.toString('ascii',0,4)==='RIFF'&&bytes.toString('ascii',8,12)==='WEBP';
 return false;
}

export async function resolvePresentationAssets(p,readImage){
 const sources=[...(p.logo?[p.logo]:[]),...p.attachments];
 const images=[];let totalBytes=0;
 for(const source of sources){
  if(typeof readImage!=='function')fail('演示图片读取服务尚未配置。',503);
  const image=await readImage(source);
  if(!image||!(image.buf instanceof Uint8Array)||!image.buf.byteLength||!/^image\/(png|jpeg|webp)$/i.test(image.mime||'')||!validRasterBytes(image))fail('Logo 和附件须为有效的 PNG、JPEG 或 WebP 图片，且文件签名须与类型一致。',400);
  if(image.buf.byteLength>MAX_PRESENTATION_IMAGE_BYTES)fail('Logo 和附件每张不得超过 3 MB；不会截断图片。',400);
  totalBytes+=image.buf.byteLength;
  if(totalBytes>MAX_PRESENTATION_TOTAL_IMAGE_BYTES)fail('Logo 和附件合计不得超过 8 MB；不会截断图片。',400);
  images.push(`data:${image.mime.toLowerCase()};base64,${Buffer.from(image.buf).toString('base64')}`);
 }
 return {assets:{logo:p.logo?images[0]:'',attachments:images.slice(p.logo?1:0)},imageCount:images.length,totalBytes};
}
