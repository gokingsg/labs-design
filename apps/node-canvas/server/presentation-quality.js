import {validatePresentationRequest} from '../shared/presentation.js';
import {resolvePresentationAssets} from './presentation-fast.js';
import {parseAgentPresentationPackage} from './presentation-agent.js';
import {parsePresentationResponse} from './presentation.js';

const object=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
const validId=x=>typeof x==='string'&&/^[A-Za-z0-9_-]{1,200}$/.test(x);
const fail=(message,status=502,code='PRESENTATION_VISUAL_REVIEW_FAILED')=>{throw Object.assign(new Error(message),{status,code});};
const ms=n=>Math.round(n);
const missingVision=/missing[_ -]?vision|vision[_ -]?(?:unavailable|unsupported)|(?:cannot|unable to|can't)\s+(?:see|view|access|inspect)\s+(?:the\s+)?(?:images?|screenshots?)|(?:无法|不能|未能)(?:直接)?(?:查看|看到|访问|读取|识别)(?:到)?(?:上传的|实际的?|这些|任何|原始|渲染)?(?:图片|图像|截图)|(?:未|没有)(?:收到|提供)(?:图片|图像|截图)|不支持(?:视觉|图像)/i;

function editableDesign(value){
 if(!object(value)||typeof value.theme_css!=='string'||typeof value.design_notes!=='string')fail('演示设计缺少可编辑源数据，无法进行视觉修正。');
 let deck=value.deck_json;
 if(typeof deck==='string'){
  if(Buffer.byteLength(deck)>16*1024*1024)fail('演示可编辑源数据过大。');
  try{deck=JSON.parse(deck);}catch{fail('演示可编辑 deck_json 不是有效 JSON。');}
 }
 if(!(object(deck)||Array.isArray(deck)))fail('演示可编辑 deck_json 必须是对象或数组。');
 return {deck_json:deck,theme_css:value.theme_css,design_notes:value.design_notes};
}
function visualReview(value,pageCount){
 if(!object(value)||!['approved','needs_revision'].includes(value.verdict)||!Array.isArray(value.issues)||['brand_assessment','logo_assessment','summary'].some(k=>typeof value[k]!=='string'||!value[k].trim()))fail('视觉审查结果格式无效。');
 for(const issue of value.issues){
  if(!object(issue)||!Number.isInteger(issue.page)||issue.page<1||issue.page>pageCount||!['critical','major','minor','error','warning','info','high','medium','low'].includes(issue.severity)||typeof issue.category!=='string'||!issue.category.trim()||typeof issue.detail!=='string'||!issue.detail.trim())fail('视觉审查问题列表格式无效。');
 }
 if(missingVision.test(JSON.stringify(value)))fail('视觉模型未能查看实际图片，不能标记审查通过。',502,'PRESENTATION_VISION_UNAVAILABLE');
 if(value.verdict==='approved'&&value.issues.some(i=>['critical','major','error','high'].includes(i.severity)))fail('视觉审查通过结论与严重问题矛盾。');
 return {verdict:value.verdict,issues:value.issues,brand_assessment:value.brand_assessment,logo_assessment:value.logo_assessment,summary:value.summary};
}
function renderedPages(result,pageCount){
 if(!result||result.rendered!==true||!Array.isArray(result.pages)||result.pages.length!==pageCount)fail('浏览器未完整渲染全部幻灯片，无法视觉复核。',503,'PRESENTATION_RENDER_INCOMPLETE');
 return result.pages.map((page,index)=>{
  if(page.page!==index+1||!Number.isInteger(page.width)||page.width<1||!Number.isInteger(page.height)||page.height<1||typeof page.png!=='string'||!page.png.length)fail('幻灯片截图页码、尺寸或 PNG 缺失。',502,'PRESENTATION_RENDER_INVALID');
  const encoded=page.png.replace(/^data:image\/png;base64,/, '');
  if(!/^[A-Za-z0-9+/]+={0,2}$/.test(encoded)||encoded.length%4!==0)fail('幻灯片 PNG 截图编码无效。');
  const buf=Buffer.from(encoded,'base64');
  if(buf.length<24||!buf.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10])))fail('幻灯片截图不是真实 PNG。');
  return {buf,mime:'image/png',name:`slide-${String(index+1).padStart(2,'0')}.png`};
 });
}
function uploadedId(result){
 const id=typeof result==='string'?result:result?.id||result?.data?.id||result?.file?.id;
 if(!validId(id))fail('截图上传未返回有效的真实文件 ID。');
 return id;
}

/** Bounded visual-quality orchestrator: one design, one review, at most one revision
 * and one final review. renderDeck must produce every complete slide (max 30).
 * qualityContext: {assets:{logo,attachments},sourceFiles:[{id,role,index}]}.
 * Original IDs are reused, never uploaded again. fileIndex is zero based.
 * editable and qualityContext are deliberately never returned to the client.
 */
export function createQualityPresentationService({design,readImage,uploadFile,runChatflow,renderDeck,deliverOnReviewFailure=false}={}){
 if(typeof design!=='function'||typeof runChatflow!=='function'||typeof uploadFile!=='function')throw new TypeError('design, uploadFile and runChatflow are required');
 return async function qualityPresentation(payload){
  const started=performance.now(),timings={},stats={chatflowCalls:0,reviewCalls:0,renderCalls:0,screenshotUploads:0};
  let stage='validation',p,result,current;
  const timed=async(name,fn)=>{const t=performance.now();try{return await fn();}finally{timings[name]=(timings[name]||0)+ms(performance.now()-t);}};
  try{
   try{p=validatePresentationRequest(payload);}catch(error){throw Object.assign(error,{status:400});}
   stage='renderer_preflight';
   if(typeof renderDeck!=='function'||renderDeck.isAvailable===false||(typeof renderDeck.isAvailable==='function'&&!await renderDeck.isAvailable()))fail('浏览器渲染服务不可用，无法进行视觉复核。',503,'PRESENTATION_RENDERER_UNAVAILABLE');
   stage='design';stats.chatflowCalls++;
   result=await timed('designMs',()=>design(p));
   if(!result?.ok)fail('首轮演示设计未成功。');
   current={...parseAgentPresentationPackage(JSON.stringify({kind:'ppt_agent_v1',html:result.html,report:result.report}),p),editable:editableDesign(result.editable)};
   stage='quality_context';
   const context=result.qualityContext||{};
   const assets=context.assets||await timed('readQualityAssetsMs',async()=>(await resolvePresentationAssets(p,readImage)).assets);
   const imageCount=Number(Boolean(p.logo))+p.attachments.length;
   const sourceFiles=context.sourceFiles||[];
   if(!Array.isArray(sourceFiles)||sourceFiles.length!==imageCount||sourceFiles.some((f,i)=>!validId(f?.id)||f.role!==(p.logo&&i===0?'logo':'attachment'))||new Set(sourceFiles.map(f=>f.id)).size!==sourceFiles.length)fail('视觉复核缺少首轮真实原图文件引用（Logo 必须在首位）。');
   if(!object(assets)||typeof assets.logo!=='string'||!Array.isArray(assets.attachments)||assets.attachments.length!==p.attachments.length||Boolean(assets.logo)!==Boolean(p.logo))fail('视觉复核原图上下文无效。');
   const rounds=[];
   for(let round=1;round<=2;round++){
    stage=`render_${round}`;stats.renderCalls++;
    const rendered=await timed('renderMs',()=>renderDeck({html:current.html,pageCount:p.pageCount}));
    let reviewSources=sourceFiles;
     let screenshots=renderedPages(rendered,p.pageCount);
     let screenshotPages=screenshots.map((_,i)=>[i+1]);
     if(sourceFiles.length+screenshots.length>10){
      const sheets=rendered.contactSheets;
      if(Array.isArray(sheets)&&reviewSources.length+sheets.length>10)reviewSources=sourceFiles.filter(f=>f.role==='logo');
      if(!Array.isArray(sheets)||!sheets.length||reviewSources.length+sheets.length>10)fail('完整截图超过平台10个附件限制，缺少可用的逐页联系表。',503,'PRESENTATION_CONTACT_SHEETS_REQUIRED');
      const coverage=[];screenshots=sheets.map((sheet,i)=>{
       if(!Number.isInteger(sheet.firstPage)||!Number.isInteger(sheet.lastPage)||sheet.firstPage<1||sheet.lastPage>p.pageCount||sheet.lastPage<sheet.firstPage||sheet.lastPage-sheet.firstPage>=5)fail('截图联系表页码无效。');
       const pages=Array.from({length:sheet.lastPage-sheet.firstPage+1},(_,n)=>sheet.firstPage+n);coverage.push(...pages);
       return {...renderedPages({rendered:true,pages:[{...sheet,page:1}]},1)[0],name:`slides-${sheet.firstPage}-${sheet.lastPage}.png`};
      });
      if(coverage.length!==p.pageCount||coverage.some((n,i)=>n!==i+1))fail('截图联系表没有完整覆盖每一页。');
      screenshotPages=sheets.map(s=>Array.from({length:s.lastPage-s.firstPage+1},(_,i)=>s.firstPage+i));
     }
    stage=`upload_screenshots_${round}`;
    const screenshotIDs=[];
    await timed('uploadScreenshotsMs',async()=>{for(const screenshot of screenshots){screenshotIDs.push(uploadedId(await uploadFile(screenshot)));stats.screenshotUploads++;}});
    if(new Set([...reviewSources.map(f=>f.id),...screenshotIDs]).size!==reviewSources.length+screenshots.length)fail('截图上传返回了重复文件 ID，无法核对完整页。');
    const files=[...reviewSources.map(f=>f.id),...screenshotIDs];
    const filesManifest=[...reviewSources.map((f,fileIndex)=>({fileIndex,role:f.role==='logo'?'original_logo':f.role,index:f.index??fileIndex})),...screenshots.map((_,i)=>({fileIndex:reviewSources.length+i,role:screenshotPages[i].length===1?'rendered_slide':'rendered_contact_sheet',page:screenshotPages[i][0],pages:screenshotPages[i],readingOrder:'top_to_bottom'}))];
    const query={mode:round===1?'review':'review_final',brief:p.brief,pageCount:p.pageCount,allowedTemplateIds:p.structures,reviewRound:round,maxRevisions:1,revisionAllowed:round===1,currentDesign:current.editable,renderDiagnostics:rendered.diagnostics??{},filesManifest,imageCount,reviewInstructions:round===1?'Visually inspect all real rendered slides and original brand images. Return ppt_visual_review_v1, or one corrected ppt_agent_v1 with editable and visual_review. Do not claim approval without seeing images.':'Final visual assessment only. Return ppt_visual_review_v1. Do not modify HTML or editable design; do not initiate another revision.'};
    query.reviewInstructions+=' Screenshots may be rendered_contact_sheet files: each is a full-width vertical stack of complete slides in manifest.pages order, top to bottom; inspect EVERY listed page, not just the first. Some original attachment references may be omitted to stay within the platform maximum of 10 files; they were seen during initial design and their rendered appearance is present in screenshots. Do not claim you compared an omitted original file.';
     const input={query:JSON.stringify(query),files,style_pack:p.style,palette_json:p.palette?JSON.stringify(p.palette):'',assets_json:JSON.stringify(assets)};
    stage=`review_${round}`;stats.chatflowCalls++;stats.reviewCalls++;
    const response=await timed('reviewMs',()=>runChatflow(input));
    const parsed=await timed('reviewParseMs',()=>parsePresentationResponse(response));
    let pack;try{pack=JSON.parse(parsed.text);}catch{fail('视觉审查 Agent 返回的 JSON 无效。');}
    if(!object(pack))fail('视觉审查 Agent 返回的结果无效。');
    if(missingVision.test(JSON.stringify(pack.report||{}))||pack.error||pack.report?.error_code||pack.report?.status==='blocked')fail('视觉审查模型不可用或未能查看实际图片。',502,'PRESENTATION_VISION_UNAVAILABLE');
    if(pack.kind==='ppt_visual_review_v1'){
     if('html' in pack||'editable' in pack)fail('纯视觉审查结果不得隐含修改设计。');
     const review=visualReview(pack.review,p.pageCount);
     rounds.push({round,mode:query.mode,...review,renderDiagnostics:rendered.diagnostics??{}});
     break;
    }
    if(pack.kind!=='ppt_agent_v1')fail('视觉审查 Agent 返回了未知结果类型。');
    if(round===2)fail('最终视觉审查禁止再次修改设计。',502,'PRESENTATION_FINAL_REVIEW_REVISED');
    const review=visualReview(pack.visual_review,p.pageCount);
    if(review.verdict!=='needs_revision')fail('修正设计包缺少真实 needs_revision 审查结论。');
    current={...parseAgentPresentationPackage(parsed.text,p),editable:editableDesign(pack.editable)};
    rounds.push({round,mode:query.mode,...review,revised:true,renderDiagnostics:rendered.diagnostics??{}});
   }
   const approved=rounds.at(-1)?.verdict==='approved';
   timings.totalMs=ms(performance.now()-started);
   const report={...current.report,visual_review:{status:approved?'reviewed_approved':'needs_manual_review',rounds,summary:rounds.at(-1).summary}};
   // Explicit whitelist: never accidentally serialize hidden sources, model text,
   // editable JSON, large data URLs, screenshot IDs or the design context.
   return {ok:true,type:'presentation',html:current.html,report,files:[],text:approved?`生成${p.pageCount}页，视觉审查通过`:`生成${p.pageCount}页，视觉审查仍有问题，待人工复核`,...(result.chatflowId?{chatflowId:result.chatflowId}:{}),...(result.version?{version:result.version}:{}),...(result.conversationId?{conversationId:result.conversationId}:{}),...(result.requestId?{requestId:result.requestId}:{}),timings:{...result.timings,...timings},stats:{...result.stats,...stats}};
  }catch(error){
   timings.totalMs=ms(performance.now()-started);
   if(!(error instanceof Error))error=new Error(String(error));
   if(deliverOnReviewFailure&&current?.html){
     const detail=String(error.message||error).replace(/[\x00-\x1f\x7f]/g,' ').slice(0,500);
     const report={...current.report,visual_review:{status:'needs_manual_review',completed:false,failed_stage:stage,issues:[{stage,detail}],summary:'设计已生成，但截图视觉复核未完成；请人工检查。'}};
     return {ok:true,type:'presentation',html:current.html,report,files:[],text:`已生成${p.pageCount}页，可下载离线ZIP；视觉复核未完成：${detail}`,chatflowId:result.chatflowId,version:result.version,timings:{...result.timings,...timings},stats:{...result.stats,...stats}};
    }
    error.status=error.status||(stage==='renderer_preflight'||/^render_\d$/.test(stage)?503:502);error.stage=stage;error.timings={...result?.timings,...timings};error.stats={...result?.stats,...stats,...(stage==='design'&&Number.isInteger(error.stats?.chatflowCalls)?{chatflowCalls:error.stats.chatflowCalls}:{})};
   throw error;
  }
 };
}
