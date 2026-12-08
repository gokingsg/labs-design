import type {CSSProperties} from 'react';

export type SlotDefinition = {
  type:'text'|'richText'|'media'|'link'; required?:boolean; maxWords?:number; kind?:string
} | {
  type:'list'; required?:boolean; min:number; max:number; item:SlotDefinitions
};
export type SlotDefinitions=Record<string,SlotDefinition>;
export type ModuleDefinition={id:string;name:string;category:string;summary:string;variants:string[];slots:SlotDefinitions;
  variantSlots?:Record<string,SlotDefinitions>; example?:{variant:string;content:Record<string,unknown>}};
export type ModuleSection={id:string;kind:string;title:string;body:string;action?:string;href?:string;variant?:string;options?:Record<string,unknown>};
export const categoryNames:Record<string,string>;
export const moduleDefinitions:Record<string,ModuleDefinition>;
export const moduleNames:Record<string,string>;
export function getModule(id:string):ModuleDefinition|undefined;
export function chooseVariant(module:ModuleDefinition,variant?:string):string;
export function moduleSlots(module:ModuleDefinition,variant:string):SlotDefinitions;
export function rootOptions(section:ModuleSection,module:ModuleDefinition,variant:string):Record<string,unknown>;
export function titleSlot(slots:SlotDefinitions):string|undefined;
export function copySlot(slots:SlotDefinitions):string|undefined;
export function moduleProperties(style?:unknown,wireframe?:boolean):CSSProperties;
