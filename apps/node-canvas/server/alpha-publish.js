import {compileAlphaPublish,alphaPublishTask,alphaPublishLaunchText} from '../shared/alpha-publish.js';

const DEPENDENCIES={
 slideSkeletons:'六个 PPT 关键页的结构骨架；若接口要求由前端传入，从项目已有实现取得。',
 styleLibrary:'PPT 风格库及其许可；沿用线上或项目已有资源，不导出文档正文。',
 keyLayouts:'关键页与整套版式的对应关系；从目标工作流或项目已有实现读取。',
 slideDocument:'预览及离线 HTML 的组装规则；按工作流实际返回结构实现。',
 palette:'浏览器本地五色取色逻辑；只交接能力定义，不携带当前图片或色板结果。'
};
function recipes(manifest){
 const has=id=>manifest.nodes.some(n=>n.defId===id);
 const result={
  graph:'manifest.edges 的 from/fromPort/to/toPort 是真实连线。相同输出供多个下游共享，不能重复运行共享上游。',
  inputs:'文字、参考图、Logo、附件等由网站用户在运行时填写或上传，不使用画布里已有的内容作为默认值。文件分别上传到实际调用的目标 workflow，不假定跨 workflow 文件权限通用。',
  auth:'通过 Alpha 链接读取最新发布信息。使用用户 Web App 接口及登录态（webapp=true、credentials:include）；检查运行权限用 /webapi/app/workflows/<id>，不用管理接口。403 WORKFLOW_APP_DISABLED 与无权限分别处理。'
 };
 if(has('prompt.creative'))result.creative={
  inputs:'brief 取实际 brief 连线的运行时输入，refs 取实际图片连线；design_mode 取 params.designMode。网站自行管理本用户创意历史，不继承画布旧历史。',
  outputs:'prompt 端口对应 Alpha 的 m1_prompt。同一次优化的相同结果原样传给所有相连的 brief。用户主动选择换个切入点时才重新运行。'
 };
 if(has('design.slideStyle')||has('design.slideStyleAuto'))result.slideStyle={
  inputs:'brief、refs、palette_json 来自对应端口。skel_*、style_* 等实际接口以线上最新发布定义为准；资源正文不在本框架中，按 resourceDependencies 从已有来源接入。',
  outputs:'展示工作流返回的方向、关键页预览和配色，等待用户明确选用；选用本身不自动触发整套生成。'
 };
 if(has('design.presentation'))result.deck={
  inputs:'brief 取实际连线；page_count 默认取 params.pageCount；style 取用户本轮选用的上游方向。把 DESIGN.md、theme_css、page_notes、示范页、素材声明按最新线上接口传入。只在整套阶段同步转换示范页与 CSS 的 data-page/data-kind。',
  outputs:'按线上输出展示最终页、审查意见及初稿对比。plan/review 兼容对象或 JSON 字符串；预览、下载时绑定本次真实素材。',
  html:'960×540；预览用隔离 iframe，下载为包含本次页面、样式及用到图片的自包含 HTML。不得用画布旧结果作网站展示数据。'
 };
 if(has('design.palette'))result.palette='浏览器本地提取五色，支持编辑主辅色；图片及色板值均在网站使用时产生，不包含在框架中。';
 return result;
}
export function createAlphaPublishService({getProject}){
 return function prepare(payload={}){
  const manifest=compileAlphaPublish({...payload,project:getProject()});
  const taskText=alphaPublishTask(manifest),launchText=alphaPublishLaunchText(manifest);
  const kit={format:'sea-alpha-frontend-framework/1',delivery:'upload-json-file',createdAt:new Date().toISOString(),task:taskText,manifest,
   recipes:recipes(manifest),resourceDependencies:manifest.resourceKeys.map(key=>({key,included:false,description:DEPENDENCIES[key]}))};
  return {ok:true,taskText,launchText,assistantUrl:manifest.project.assistantUrl,filename:'alpha-frontend-framework.json',kit};
 };
}
