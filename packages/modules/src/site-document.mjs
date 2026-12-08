import {createElement as h,useEffect} from 'react';
import {getModule,chooseVariant,moduleSlots,rootOptions,titleSlot,copySlot} from '../catalog.mjs';
import {ModuleView} from './registry.mjs';

function PlainLegacy({section}) {
  return h('div',{className:'site-legacy'},
    h(section.kind==='hero'?'h1':'h2',null,section.title),
    section.body&&h('p',null,section.body),
    section.action&&section.href&&h('a',{className:'dc-button',href:section.href},section.action));
}

export function SiteDocument({project,assets}) {
  useEffect(()=>{document.documentElement.dataset.labsSiteReady='true';},[]);
  const resolveAsset=key=>assets[key];
  return h('main',{id:'content'},project.sections.map((section,index)=>{
    const module=getModule(section.kind);
    if(!module)return null;
    const variant=chooseVariant(module,section.variant);
    const slots=moduleSlots(module,variant);
    const content=rootOptions(section,module,variant);
    const isLegacy=section.kind!==module.id && !Object.keys(section.options??{}).length;
    const rawTitle=titleSlot(slots);
    const contentTitle=rawTitle && content[rawTitle];
    const extraBody=section.body&&!copySlot(slots);
    const extraLink=section.action&&section.href&&!Object.values(content).some(value=>value?.href===section.href);
    return h('section',{key:section.id??index,id:`section-${section.id??index}`,className:'site-section','data-site-section':section.id??String(index)},
      isLegacy ? h(PlainLegacy,{section}) : h('div',{className:'site-module'},
        !contentTitle&&h('h2',{className:'site-module-title'},section.title),
        h(ModuleView,{section,resolveAsset}),
        extraBody&&h('p',{className:'site-module-copy'},section.body),
        extraLink&&h('a',{className:'dc-button site-module-copy',href:section.href},section.action)));
  }));
}
