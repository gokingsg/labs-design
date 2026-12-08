import {defaultSection} from './WebsiteCanvas';

export const projectTemplates = [
  {id:'editorial-warm-web',name:'设计开放日',brief:'为设计交流活动搭建一页网站。',sections:['hero','agenda','signup']},
  {id:'apple-gallery-web',name:'品牌发布',brief:'介绍品牌定位、产品亮点与发布信息。',sections:['hero','feature-section','cta']},
  {id:'figma-blocks-web',name:'展览与演示',brief:'编排展览主题、作品与参观信息。',sections:['hero','gallery','introduction']},
  {id:'superhuman-indigo-web',name:'设计作品集',brief:'展示精选作品、项目过程和创作者介绍。',sections:['hero','card-grid','editorial']}
];
export type ProjectTemplate = typeof projectTemplates[number];

export function templateSections(template:ProjectTemplate, name:string, brief:string) {
  return template.sections.map((kind,index)=>{
    const section = defaultSection(kind);
    return index===0 ? {...section,title:name,body:brief} : section;
  });
}
