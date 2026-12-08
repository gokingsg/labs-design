import {spawn} from 'node:child_process';
import {constants} from 'node:fs';
import {access,mkdtemp,readdir,rm} from 'node:fs/promises';
import {homedir,tmpdir} from 'node:os';
import {dirname,delimiter,isAbsolute,join} from 'node:path';
import {chooseVariant,getModule,moduleSlots,rootOptions} from '../../../../packages/modules/catalog.mjs';
import {styles} from '../../../../packages/render/catalog.mjs';
import {normalizeSections} from './sections.mjs';

const fail=(status,message)=>Object.assign(new Error(message),{status});
const flags=['--print','--mode','json','--no-session','--no-tools','--no-extensions','--no-skills','--no-mcp',
  '--no-prompt-templates','--no-context-files','--no-themes','--no-approve','--offline','--thinking','off'];
const system='你是 Labs Design 的网站内容编辑。只返回一个 JSON 对象，格式为 {"sections":[{"id":"原始区块ID","options":{}}]}。根据简述填充已给的字段。保留原始模块、变体及顺序。不得捏造组织、评价、数字、联系方式、价格、链接与缺失的素材。语言与项目一致。不要返回代码、Markdown 或解释。';

export async function resolvePi() {
  const versionRoot=join(process.env.NVM_DIR||join(homedir(),'.nvm'),'versions','node');
  const nvm=(await readdir(versionRoot,{withFileTypes:true}).catch(()=>[]))
    .filter(entry=>entry.isDirectory()&&/^v\d+\.\d+\.\d+$/.test(entry.name))
    .map(entry=>entry.name).sort((a,b)=>b.localeCompare(a,'en',{numeric:true})).map(name=>join(versionRoot,name,'bin','pi'));
  const configured=process.env.LABS_PI_BINARY;
  const candidates=configured?[configured]:[
    ...String(process.env.PATH??'').split(delimiter).filter(isAbsolute).map(dir=>join(dir,'pi')),
    join(homedir(),'.local/bin/pi'),'/opt/homebrew/bin/pi','/usr/local/bin/pi',...nvm
  ];
  for(const candidate of new Set(candidates)) {
    if(!isAbsolute(candidate))continue;
    if(await access(candidate,constants.X_OK).then(()=>true,()=>false))return candidate;
  }
  throw fail(503,'没有找到本机 Pi。请先安装并登录 Pi，或为 Labs Design 配置 LABS_PI_BINARY。');
}

function execute(binary,args,prompt,cwd){
  return new Promise((resolve,reject)=>{
    const path=[dirname(binary),process.env.PATH,'/usr/bin','/bin'].filter(Boolean).join(delimiter);
    const child=spawn(binary,args,{cwd,env:{...process.env,PATH:path},stdio:['pipe','pipe','pipe']});
    let output='',errors='',closed=false;
    const timer=setTimeout(()=>end(fail(504,'Pi 生成超时。请检查模型连接后重试。')),90000);
    function end(error){
      if(closed)return;
      closed=true;
      clearTimeout(timer);
      if(error){if(child.exitCode===null)child.kill('SIGTERM');reject(error);}
      else resolve(output);
    }
    child.stdout.setEncoding('utf8');
    child.stderr.setEncoding('utf8');
    child.stdout.on('data',text=>{
      output+=text;
      if(output.length>2_000_000)end(fail(502,'Pi 返回内容太多，已停止本次生成。'));
    });
    child.stderr.on('data',text=>{errors=(errors+text).slice(-8000);});
    child.stdin.on('error',()=>{});
    child.on('error',()=>end(fail(503,'无法启动本机 Pi。请检查 Pi 与 Node.js 的安装。')));
    child.on('close',code=>{
      if(code===0)return end();
      if(/no (?:models?|api key)|credentials|\b401\b|authentication|unauthorized/i.test(errors+output)){
        return end(fail(503,'Pi 尚无可用模型或登录已失效。请先在 Pi 中配置模型并登录。'));
      }
      end(fail(502,'Pi 未完成内容建议。请检查所选模型和网络连接。'));
    });
    child.stdin.end(prompt);
  });
}

function assistantResult(output){
  const events=output.split(/\r?\n/).flatMap(line=>{
    try {return [JSON.parse(line)];}catch{return [];}
  });
  const answer=events.reverse().find(event=>event?.type==='message_end'&&event.message?.role==='assistant')?.message;
  if(answer?.stopReason==='error'||answer?.errorMessage){
    if(/no (?:models?|api key)|credentials|\b401\b|authentication|unauthorized/i.test(answer.errorMessage??'')){
      throw fail(503,'Pi 尚无可用模型或登录已失效。请先在 Pi 中配置模型并登录。');
    }
    throw fail(502,'Pi 未完成内容建议。请检查所选模型和网络连接。');
  }
  const text=answer?.content?.filter(part=>part.type==='text').map(part=>part.text).join('\n').trim();
  if(!text)throw fail(502,'Pi 没有返回可读取的内容建议。');
  let data;
  try{data=JSON.parse(text.startsWith('```')?text.replace(/^```(?:json)?\s*/i,'').replace(/\s*```$/,''):text);}catch{throw fail(502,'Pi 的建议格式无效，请重试。');}
  if(!Array.isArray(data?.sections))throw fail(502,'Pi 的建议缺少区块。');
  return {data,model:typeof answer.model==='string'?answer.model:undefined};
}

export async function suggestWebsiteContent(project,{instructions='',model='',runner=execute,binaryPath}={}) {
  if(!project.sections.length)throw fail(422,'先选择页面模块，再生成内容建议。');
  if(typeof instructions!=='string'||instructions.length>2000)throw fail(422,'补充要求最多 2000 字。');
  if(typeof model!=='string'||model.length>180||(model&&!/^[\w.:/-]+$/.test(model)))throw fail(422,'模型名称无效。');
  const binary=binaryPath??await resolvePi();
  const valid=normalizeSections(project.sections);
  const sections=valid.map(section=>{
    const module=getModule(section.kind);
    const variant=chooseVariant(module,section.variant);
    return {id:section.id,name:section.title,module:module.id,variant,
      options:rootOptions(section,module,variant),fields:moduleSlots(module,variant)};
  });
  const style=styles[project.style];
  const prompt=JSON.stringify({
    project:{name:project.name,brief:project.brief},
    style:style&&{name:style.name,description:style.description,rules:style.rules},
    instructions,
    sections
  });
  const args=[...flags,'--system-prompt',system,...(model?['--model',model]:[])];
  const cwd=await mkdtemp(join(tmpdir(),'labs-pi-'));
  try{
    const output=await runner(binary,args,prompt,cwd);
    const result=assistantResult(output);
    const suggestions=Object.fromEntries(result.data.sections.filter(value=>value&&typeof value.id==='string'&&
      value.options&&typeof value.options==='object'&&!Array.isArray(value.options)).map(value=>[value.id,value.options]));
    if(!valid.some(section=>Object.hasOwn(suggestions,section.id)))throw fail(502,'Pi 没有返回当前页面的内容建议。');
    const updated=valid.map(section=>Object.hasOwn(suggestions,section.id)?{...section,options:{...section.options,...suggestions[section.id]}}:section);
    try{
      return {sections:normalizeSections(updated),model:result.model??model??'Pi'};
    }catch{throw fail(502,'Pi 返回的建议有不符合模块规则的字段，请缩小范围后重试。');}
  }finally{await rm(cwd,{recursive:true,force:true});}
}
