// 离线黄金样例：直接导入 node-canvas 源函数；不调用平台。
import {writeFileSync, mkdirSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {dirname, join} from 'node:path';
import {pageDocument,pageAssetKeys,validateSlideStyleRequest} from '../../../../apps/node-canvas/shared/slide-style.js';
import {validateDeckRequest} from '../../../../apps/node-canvas/shared/deck.js';
import {pickStyles,specFromFields,pageSkeletons} from '../../../../apps/node-canvas/server/slide-style.js';
import layouts from '../../../../apps/node-canvas/shared/deck-layouts.json' with {type:'json'};
const dir=join(dirname(fileURLToPath(import.meta.url)),'golden');
mkdirSync(dir,{recursive:true});
const pages=[
 {themeCss:'[data-page="cover"]{background:var(--asset-hero)}[data-page="toc"]{background:var(--asset-other)}',html:'<section class="slide">测试</section>',title:'封面 <&"',assets:{hero:'data:image/png;base64,AA==',other:'data:image/png;base64,BB=='},pageId:'cover'},
 {themeCss:'.slide{background:var(--asset-hero)}',html:'<section class="slide">内容</section>',title:'第二页',assets:{hero:'data:image/png;base64,AA=='},pageId:'kpi'},
 {themeCss:'',html:'<p>无素材</p>',title:'空页',assets:{hero:'data:image/png;base64,AA=='},pageId:'toc'}
].map(input=>({input,keys:pageAssetKeys(input.themeCss,input.html,input.pageId,Object.keys(input.assets)),output:pageDocument(input)}));
const specs=[{}, {name:'中文',palette:'#aabbcc主色背景\n#112233accent：强调'}, {name:123,keywords:['明亮','科技'],philosophy:{},palette:null,heading_font:123,body_font:['Inter','sans-serif'],font_note:true}, {name:'示例',keywords:'克制，明亮、科技,稳定',philosophy:'秩序',palette:'#aabbcc primary：主色\n#112233 background 底色\n#abc 无效\n#A0B0C0 something 内容',heading_font:'"Inter", sans-serif',body_font:"'Noto Sans', sans-serif",font_note:'标题'}].map(input=>({input,output:specFromFields(input)}));
const random=[0.9,0.1,0.5],library=['a','b','c','d','e'];let i=0;
const selection={library,random,output:pickStyles(library,3,()=>random[i++])};
const capture=fn=>input=>{try{return {input,output:fn(input)}}catch(error){return {input,error:error.message}}};
const style=[{brief:'文字',refs:[],palette:0},{brief:'文字',refs:[],palette:''},{brief:'  品牌  ',refs:[],palette:null},{brief:'',refs:[]},{brief:'风格',refs:[1,2,3,4,5]},{brief:'风格',refs:[],palette:{colors:[{hex:'#abcd12',role:'primary',other:1}]}}].map(capture(validateSlideStyleRequest));
const deck=[{brief:'内容',pageCount:'0xA',style:{historyId:'slidestyle-x',direction:'auto-1'},logo:0,attachments:[]},{brief:'内容',pageCount:[10],style:{historyId:'slidestyle-x',direction:'auto-1'},attachments:[]},{brief:'  内容 ',pageCount:10,style:{historyId:'slidestyle-ab-c',direction:'x.ai'},attachments:[]},{brief:'',pageCount:2,style:null,attachments:[]},{brief:'内容',pageCount:1,style:null,attachments:[]},{brief:'内容',pageCount:10,style:{historyId:'../x',direction:'x'},attachments:[]}].map(capture(validateDeckRequest));
const large=[1899970,1900000].map(count=>{const input={themeCss:'.slide{background:var(--asset-hero)}',html:'<div class="slide"></div>',title:'大图',assets:{hero:'data:image/png;base64,'+'A'.repeat(count)},pageId:'cover'};const output=pageDocument(input);return {count,sha256:createHash('sha256').update(output).digest('hex'),length:output.length,hasVariable:output.includes(':root{')};});
writeFileSync(join(dir,'pure.json'),JSON.stringify({notes:'手写样例，不是真实平台输出',pages,specs,selection,style,deck,skeletons:pageSkeletons(),layouts:layouts.layouts.map(({id,example})=>({id,example})),large},null,2)+'\n');
