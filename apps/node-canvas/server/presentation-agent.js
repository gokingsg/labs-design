// Agent-designed HTML is active, untrusted content, not a deterministic runtime.
// This envelope check is NOT an HTML/CSS sanitizer or a browser layout review.
// The host must keep the existing unique-origin sandbox for every preview.
export const AGENT_PRESENTATION_KIND='ppt_agent_v1';
const fail=message=>{throw Object.assign(new Error(message),{status:502});};
const object=value=>value!==null&&typeof value==='object'&&!Array.isArray(value);

export function compactPresentationQuery(p,imageCount=Number(Boolean(p.logo))+p.attachments.length){
 return JSON.stringify({brief:p.brief,pageCount:p.pageCount,allowedTemplateIds:p.structures,imageCount});
}

export function parseAgentPresentationPackage(text,p){
 let pack;try{pack=JSON.parse(text);}catch{fail('演示 Agent 返回的 JSON 包无效。');}
 if(!object(pack)||pack.kind!==AGENT_PRESENTATION_KIND||!object(pack.report))fail('演示 Agent 返回了无效的设计包。');
 const {report,html}=pack;
 if(report.status==='blocked'||report.delivery_allowed!==true){
  const details=Array.isArray(report.issues)?report.issues.filter(x=>typeof x==='string').slice(0,3).map(x=>x.replace(/[\u0000-\u001f\u007f]/g,' ').slice(0,240)).join('；'):'';
  const error=Object.assign(new Error('演示 Agent 设计校验未通过'+(details?'：'+details:'，未生成可交付文件。')),{status:422,code:report.error_code||'PRESENTATION_DESIGN_BLOCKED',report});throw error;
 }
 if(report.status!=='agent_designed_needs_browser_review'||!Array.isArray(report.issues)||report.issues.length)fail('演示 Agent 设计报告无效或校验未通过。');
 if(typeof html!=='string'||!/^\s*<!doctype html\s*>\s*<html\b/i.test(html)||!/<head\b[^>]*>[\s\S]*<\/head\s*>/i.test(html)||!/<body\b[^>]*>[\s\S]*<\/body\s*>\s*<\/html\s*>\s*$/i.test(html))fail('演示 Agent 未返回完整的 HTML 文档。');
 if(!/\bdata-structure-kit\s*=\s*(["'])neutral-17-v1\1/i.test(html))fail('演示 Agent HTML 缺少基础结构 kit 标记。');
 if(!Number.isInteger(report.page_count)||report.page_count!==p.pageCount)fail('演示 Agent 页数报告与请求不一致。');
 if(report.style_pack!==p.style||!Array.isArray(report.template_ids)||report.template_ids.length!==p.pageCount||report.template_ids.some(id=>typeof id!=='string'||!p.structures.includes(id)))fail('演示 Agent 报告与允许的风格或模板不一致。');
 if(typeof report.design_notes!=='string'||report.structure_version!=='neutral-17-v1'||report.style_source!=='agent_authored_css_from_independent_prompt')fail('演示 Agent 设计来源报告无效。');
 const imageCount=Number(Boolean(p.logo))+p.attachments.length;
 if(!Number.isInteger(report.asset_count)||report.asset_count!==imageCount)fail('演示 Agent 图片数量报告与请求不一致。');
 return {html,report};
}
