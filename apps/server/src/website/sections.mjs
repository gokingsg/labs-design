import {chooseVariant,getModule,moduleSlots,rootOptions} from '../../../../packages/modules/catalog.mjs';
import {readItem,validLink,mediaValueSchema} from '../../../../packages/modules/src/values.mjs';

const bad=message=>Object.assign(new Error(message),{status:422});
const text=(value,max,required=false)=>{
  if(typeof value!=='string'||value.length>max||(required&&!value.trim()))throw bad('请检查区块必填字段或内容长度。');
  return value.trim();
};

function normalizeOptions(slots, candidate, depth=0) {
  if(depth>6)throw bad('模块内容层级过深。');
  const options=readItem(candidate);
  return Object.fromEntries(Object.entries(slots).flatMap(([name,slot])=>{
    const value=options[name];
    if (value===undefined || value===null || value==='') return [];
    if(slot.type==='text'||slot.type==='richText')return [[name,text(value,6500)]];
    if(slot.type==='link'){
      const label=text(readItem(value).label??'',160);
      const href=text(readItem(value).href??'',2048);
      if(href&&!validLink(href))throw bad('请填写有效的链接地址。');
      return [[name,{label,href}]];
    }
    if(slot.type==='media'){
      const asset=text(readItem(value).asset??'',110);
      const alt=text(readItem(value).alt??'',320);
      if(asset&&!mediaValueSchema.safeParse({asset,alt}).success)throw bad('素材引用无效。');
      return [[name,{asset,alt}]];
    }
    if(slot.type==='list'){
      if(!Array.isArray(value)||value.length>slot.max)throw bad('模块条目数量超过允许的上限。');
      return [[name,value.map(row=>normalizeOptions(slot.item,row,depth+1))]];
    }
    return [];
  }));
}

export function normalizeSections(sections) {
  if(!Array.isArray(sections)||sections.length>32)throw bad('页面最多支持 32 个区块。');
  const seen=new Set();
  return sections.map(section=>{
    const module=getModule(section?.kind);
    if(!module||typeof section.id!=='string'||!/^[a-z0-9-]{1,60}$/i.test(section.id)||seen.has(section.id))throw bad('页面区块无效。');
    seen.add(section.id);
    const variant=chooseVariant(module,section.variant);
    const title=text(section.title,160,true);
    const body=text(section.body??'',6500);
    const action=text(section.action??'',80);
    const href=text(section.href??'',2048);
    if(href&&!validLink(href))throw bad('区块按钮链接无效。');
    const options=normalizeOptions(moduleSlots(module,variant),section.options);
    return {id:section.id,kind:section.kind,title,body,action,href,variant,options};
  });
}

export function sectionIssues(section, availableAssets) {
  const module=getModule(section.kind);
  if(!module)return [{path:section.kind,message:'找不到原始模块。'}];
  const variant=chooseVariant(module,section.variant);
  const slots=moduleSlots(module,variant);
  const options=rootOptions(section,module,variant);
  const issues=[];
  const legacy=section.kind!==module.id||!section.options||Object.keys(section.options).length===0;

  function scan(definitions, content, parent='') {
    for(const [name,slot] of Object.entries(definitions)){
      const path=parent?`${parent}.${name}`:name;
      const value=content?.[name];
      const blank=value===undefined||value===null||value===''||
        (slot.type==='link'&&!value.label&&!value.href)||(slot.type==='media'&&!value.asset);
      if(blank){
        if(!legacy&&slot.required!==false)issues.push({path,message:'该项为必填。'});
        continue;
      }
      if(slot.type==='list'){
        if(!legacy&&value.length<slot.min)issues.push({path,message:`至少需要 ${slot.min} 项。`});
        value.forEach((item,index)=>scan(slot.item,item,`${path}[${index+1}]`));
      }
      if(slot.type==='link'&&(!value.label||!validLink(value.href)))issues.push({path,message:'请补齐链接文字与有效地址。'});
      if(slot.type==='media'&&!availableAssets.has(value.asset))issues.push({path,message:'请选用当前项目中已登记的素材。'});
    }
  }
  scan(slots,options);
  return issues;
}
