import type {ButtonHTMLAttributes,ReactNode} from 'react';

type ButtonProps=ButtonHTMLAttributes<HTMLButtonElement>;

// SpaceDesign 控件原件 20:310、20:326、20:338、20:343。
export function StudioButton({primary=false,className='',type='button',...props}:ButtonProps&{primary?:boolean}){
  return <button {...props} type={type} data-component="20:310" className={`studio-button ${primary?'primary':''} ${className}`}/>;
}

export function ChoiceGroup<T extends string>({label,options,value,onChange,variant='filter'}:{
  label:string;options:readonly (readonly [T,string])[];value:T;onChange:(value:T)=>void;variant?:'filter'|'segment'
}){
  return <div className={'studio-choices '+variant} role="group" aria-label={label} data-component={variant==='filter'?'20:338':'20:326'}>
    {options.map(([id,name])=><button type="button" key={id} aria-pressed={id===value} onClick={()=>onChange(id)}>{name}</button>)}
  </div>;
}

export function SearchField({label,value,onChange}:{label:string;value:string;onChange:(value:string)=>void}){
  return <input className="studio-search" data-component="20:331" type="search" aria-label={label}
    placeholder={label+'…'} value={value} onChange={event=>onChange(event.target.value)}/>;
}

export function StudioTag({children,tone}:{children:ReactNode;tone?:'ok'|'warn'|'error'|'accent'}){
  return <span className={'studio-tag'+(tone?' is-'+tone:'')} data-component="20:343">{children}</span>;
}

// 20:562 支持替换预览及文案。整个预览与标题共用一个可聚焦的点击区。
export function PreviewCard({name,description,label,src,preview,onClick,selected=false}:{
  name:string;description:string;label?:string;src?:string;preview?:ReactNode;onClick:()=>void;selected?:boolean
}){
  return <button type="button" className="studio-preview-card visual-card-button quiet" data-component="20:562"
    data-selected={selected||undefined} aria-label={label??name} onClick={onClick}>
    <span className="studio-preview home-cover">{src?<img src={src} alt="" loading="lazy"/>:preview}</span>
    <strong className="studio-card-name">{name}</strong><small className="studio-card-description" title={description}>{description}</small>
  </button>;
}
