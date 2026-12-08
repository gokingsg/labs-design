import {useId} from 'react';
import {chooseVariant,getModule,moduleSlots,rootOptions,titleSlot,copySlot} from '../../../packages/modules/catalog.mjs';
import type {ModuleSection,SlotDefinition,SlotDefinitions} from '../../../packages/modules/catalog.mjs';
import type {Image} from './types';

type Values=Record<string,unknown>;
const fieldNames:Record<string,string>={headline:'主标题',heading:'标题',title:'标题',eyebrow:'眉题',body:'正文',description:'描述',
  summary:'摘要',intro:'引言',caption:'说明',label:'标签',tag:'标签',primary:'主按钮',secondary:'次按钮',action:'操作',
  link:'链接',links:'链接',media:'媒体',image:'图片',poster:'封面',icon:'图标',logo:'标志',logos:'标志组',items:'条目',
  steps:'步骤',metrics:'指标',plans:'方案',price:'价格',period:'周期',periods:'周期',quote:'引语',attribution:'署名',
  name:'名称',value:'数值',unit:'单位',brand:'品牌',copyright:'版权',groups:'分组',detail:'详情',paragraphs:'段落',
  variants:'变体',options:'选项',fields:'字段',routes:'路线',filters:'筛选',chapters:'章节',services:'服务',instructions:'说明'};
const hints:Record<string,string>={photo:'图片',diagram:'图示',logo:'标志','3d':'图像',video:'视频封面'};
const record=(value:unknown):Values=>value&&typeof value==='object'&&!Array.isArray(value)?value as Values:{};
const text=(value:unknown)=>typeof value==='string'?value:'';
const labelFor=(name:string)=>fieldNames[name]??'属性 · '+name;

function Field({name,slot,value,assets,change}:{name:string;slot:SlotDefinition;value:unknown;assets:Image[];change:(value:unknown)=>void}) {
  const id=useId();
  const label=labelFor(name);
  const optional=slot.required===false;
  if(slot.type==='link'||slot.type==='media'){
    const entry=record(value);
    return <fieldset className="website-slot-group">
      <legend>{label}{optional&&<small>可选</small>}</legend>
      {slot.type==='link'?<>
        <label htmlFor={id+'-label'}>链接文字</label><input id={id+'-label'} value={text(entry.label)} maxLength={160}
          onChange={event=>change({...entry,label:event.currentTarget.value})}/>
        <label htmlFor={id+'-href'}>链接地址</label><input id={id+'-href'} value={text(entry.href)} maxLength={2048}
          placeholder="https:// 或页面锚点" onChange={event=>change({...entry,href:event.currentTarget.value})}/>
      </>:<>
        <label htmlFor={id+'-asset'}>素材</label><select id={id+'-asset'} value={text(entry.asset)} onChange={event=>change({...entry,asset:event.currentTarget.value})}>
          <option value="">选择{hints[slot.kind??'']??'素材'}</option>
          {assets.map(asset=><option value={'asset:'+asset.id} key={asset.id}>{asset.name}</option>)}
        </select>
        <label htmlFor={id+'-alt'}>替代文本</label><input id={id+'-alt'} value={text(entry.alt)} maxLength={320}
          onChange={event=>change({...entry,alt:event.currentTarget.value})}/>
      </>}
      {optional&&Boolean(value)&&<button className="quiet" type="button" onClick={()=>change(undefined)}>清除{label}</button>}
    </fieldset>;
  }
  if(slot.type==='list'){
    const rows=Array.isArray(value)?value:[];
    return <fieldset className="website-slot-group">
      <legend>{label} <small>{rows.length} / {slot.max}</small></legend>
      {rows.map((row,index)=><div className="website-option-row" key={index}>
        <div className="website-option-row-head"><strong>{label} {index+1}</strong>
          <button className="quiet" type="button" aria-label={`移除${label} ${index+1}`} onClick={()=>change(rows.filter((_,position)=>position!==index))}>移除</button>
        </div>
        <Fields slots={slot.item} values={record(row)} assets={assets}
          change={updated=>change(rows.map((entry,position)=>position===index?updated:entry))}/>
      </div>)}
      <button type="button" disabled={rows.length>=slot.max} onClick={()=>change([...rows,{}])}>＋ 添加{label}</button>
    </fieldset>;
  }
  return <label className="website-slot">
    <span>{label}{optional&&<small>可选</small>}</span>
    {slot.type==='richText'?<textarea rows={3} maxLength={6500} value={text(value)} onChange={event=>change(event.currentTarget.value)}/>
      :<input maxLength={6500} value={text(value)} onChange={event=>change(event.currentTarget.value)}/>}
  </label>;
}

function Fields({slots,values,assets,change}:{slots:SlotDefinitions;values:Values;assets:Image[];change:(value:Values)=>void}){
  return <div className="website-fields">{Object.entries(slots).map(([name,slot])=><Field name={name} slot={slot} key={name}
    assets={assets} value={values[name]} change={value=>{
      const next={...values};
      if(value===undefined)delete next[name];
      else next[name]=value;
      change(next);
    }}/>)}</div>;
}

export function WebsiteOptions({section,assets,update}:{section:ModuleSection;assets:Image[];update:(partial:Partial<ModuleSection>)=>void}){
  const module=getModule(section.kind);
  if(!module)return null;
  const variant=chooseVariant(module,section.variant);
  const slots=moduleSlots(module,variant);
  const values=rootOptions(section,module,variant);
  const title=titleSlot(slots);
  const copy=copySlot(slots);
  return <div className="website-options">
    <h2>{module.name}内容</h2>
    <label>画布区块名称<input value={section.title} maxLength={160} onChange={event=>update({title:event.currentTarget.value})}/></label>
    {section.kind!==module.id&&<label>区块正文<textarea rows={4} maxLength={6500} value={section.body}
      onChange={event=>update({body:event.currentTarget.value})}/></label>}
    <Fields slots={slots} values={values} assets={assets} change={options=>update({
      options,...(title&&typeof options[title]==='string'&&options[title].trim()?{title:options[title].slice(0,160)}:{}),
      ...(copy&&section.kind===module.id?{body:text(options[copy])}:{})
    })}/>
  </div>;
}
