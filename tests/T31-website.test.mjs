import test from 'node:test';
import assert from 'node:assert/strict';
import {access,mkdtemp,writeFile,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {moduleDefinitions,getModule,moduleSlots,chooseVariant} from '../packages/modules/catalog.mjs';
import {normalizeSections,sectionIssues} from '../apps/server/src/website/sections.mjs';
import {suggestWebsiteContent} from '../apps/server/src/website/pi.mjs';
import {siteFiles} from '../packages/render/site.mjs';

const section={id:'faq-section',kind:'accordion',title:'展览预约',body:'',variant:'stacked-disclosures',
  options:{headline:'常见问题',items:[{label:'如何预约',description:'通过现场工作人员预约。'}]}};
const answer=(sections)=>JSON.stringify({type:'message_end',message:{role:'assistant',model:'test-model',content:[{type:'text',text:JSON.stringify({sections})}]}});
test('34 个原模块与其变体全部有本地定义和站点渲染入口',()=>{
  assert.equal(Object.keys(moduleDefinitions).length,34);
  assert.equal(getModule('agenda').id,'process-timeline');
  for(const module of Object.values(moduleDefinitions)){
    assert.ok(chooseVariant(module));
    assert.ok(moduleSlots(module,chooseVariant(module)));
    const {html}=siteFiles({name:'测试',style:'editorial',sections:[{id:module.id,kind:module.id,title:module.name,body:''}]});
    assert.match(html,new RegExp(`data-site-section="${module.id}"`));
  }
});
test('原模块支持嵌套选项、旧区块与安全链接的真实校验',()=>{
  assert.equal(normalizeSections([section])[0].options.items[0].description,'通过现场工作人员预约。');
  assert.deepEqual(sectionIssues(normalizeSections([section])[0],new Set()),[]);
  assert.throws(()=>normalizeSections([{...section,href:'javascript:test'}]),/无效/);
  assert.throws(()=>normalizeSections([{...section,options:{items:Array(21).fill({label:'条目'})}}]),/上限/);
  assert.deepEqual(sectionIssues(normalizeSections([{...section,options:{headline:'标题',items:[]}}])[0],new Set()),[{path:'items',message:'至少需要 1 项。'}]);
});
test('Pi 委托使用禁用工具的实际调用契约，建议只覆盖现有区块的字段',async()=>{
  const project={name:'展览',brief:'介绍当代插画展。',style:'editorial',sections:[section]};
  let temporary;
  const result=await suggestWebsiteContent(project,{instructions:'校对',binaryPath:'/test/pi',runner:async(binary,args,prompt,cwd)=>{
    temporary=cwd;
    assert.equal(binary,'/test/pi');
    for(const flag of ['--no-session','--no-tools','--no-mcp','--no-extensions','--no-skills','--no-prompt-templates','--no-context-files'])assert.ok(args.includes(flag));
    assert.ok(!args.join(' ').includes('当代插画展'));
    assert.equal(JSON.parse(prompt).sections[0].fields.items.type,'list');
    return answer([{id:section.id,options:{headline:'预约须知',unregistered:'即使模型添加也不保存'}},{id:'invented',options:{headline:'错误'}}]);
  }});
  assert.equal(result.model,'test-model');
  assert.equal(result.sections[0].options.headline,'预约须知');
  assert.equal(result.sections[0].options.unregistered,undefined);
  assert.equal(result.sections[0].kind,section.kind);
  assert.equal(result.sections[0].variant,section.variant);
  assert.equal(project.sections[0].options.headline,'常见问题');
  await assert.rejects(access(temporary));
});

test('本机 Pi 适配器通过真实子进程从标准输入发送内容，不传命令行数据',async()=>{
  const root=await mkdtemp(join(tmpdir(),'labs-pi-test-'));
  const binary=join(root,'pi-controlled');
  try{
    const content=answer([{id:section.id,options:{headline:'受控子进程结果'}}]);
    const fixture=`#!${process.execPath}
import {readFileSync} from 'node:fs';
const prompt=JSON.parse(readFileSync(0,'utf8'));
if(process.argv.some(arg=>arg.includes(prompt.project.brief))||!process.argv.includes('--no-mcp'))process.exit(1);
process.stdout.write(${JSON.stringify(content)});
`;
    await writeFile(binary,fixture,{mode:0o700});
    const project={name:'展览',brief:'使用标准输入测试',style:'editorial',sections:[section]};
    const result=await suggestWebsiteContent(project,{binaryPath:binary});
    assert.equal(result.sections[0].options.headline,'受控子进程结果');
  }finally{await rm(root,{recursive:true,force:true});}
});
