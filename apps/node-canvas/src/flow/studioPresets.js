export const formats = [
 {id:'keyvisual',name:'活动主视觉',hint:'品牌活动 · 发布会',direction:'活动主视觉，主体突出，保留活动标题和信息的清晰层级'},
 {id:'poster',name:'宣传海报',hint:'活动宣传 · 招募',direction:'宣传海报，竖向构图倾向，醒目标题，主次清晰'},
 {id:'social',name:'社交配图',hint:'内容分享 · 社区',direction:'社交媒体配图，方形构图倾向，小屏浏览也易于辨识'},
 {id:'banner',name:'横幅封面',hint:'专题封面 · 横幅',direction:'横幅封面，横向构图倾向，为标题预留空间'},
];
export const styles = [
 {id:'auto',name:'自由创作',tag:'跟随你的想法',category:'全部',colors:['#eee8fd','#685087','#9b7ada'],title:'YOUR\nNEXT IDEA',subtitle:'无限可能，由你开启',direction:''},
 {id:'editorial',name:'极简编辑',tag:'留白 · 精致排版',category:'简约',colors:['#ebe7de','#282e2b','#a8ae9c'],title:'LESS,\nBUT BETTER.',subtitle:'THE EDITORIAL COLLECTION',direction:'极简杂志编辑风格，大面积留白、克制的细线、严谨网格和精致字体层级，低饱和中性色，避免装饰堆砌'},
 {id:'electric',name:'未来光谱',tag:'渐变 · 科技感',category:'科技',colors:['#161935','#b4f4f0','#9e90fa'],title:'BEYOND\nTOMORROW',subtitle:'EXPLORE NEW POSSIBILITIES',direction:'未来科技风格，深靛蓝背景，青紫光谱渐变，通透的发光几何体，利落排版，克制且高级'},
 {id:'natural',name:'自然呼吸',tag:'有机 · 温暖质感',category:'自然',colors:['#e8eedb','#315947','#b5c390'],title:'GROW\nTOGETHER',subtitle:'MAKE ROOM FOR SOMETHING GOOD',direction:'自然有机风格，鼠尾草绿和奶油白，柔和自然光、植物轮廓与纸张质感，舒展构图，温暖可信'},
 {id:'bold',name:'大胆撞色',tag:'高对比 · 醒目',category:'活力',colors:['#ef7756','#44237a','#f5e875'],title:'MAKE\nSOME NOISE',subtitle:'IDEAS THAT STAND OUT',direction:'大胆现代平面风格，橙紫撞色配亮黄，超大标题、鲜明几何图形，强对比与有节奏的布局'},
 {id:'luxury',name:'鎏金典藏',tag:'深色 · 细腻光泽',category:'质感',colors:['#262722','#debe7e','#8b7955'],title:'A MOMENT\nTO REMEMBER',subtitle:'THE SIGNATURE EDITION',direction:'典雅高端风格，炭黑与香槟金，细腻金属光泽、精致材质和柔和聚光，庄重的留白和标题层级'},
];
export function composeBrief(brief,{format='keyvisual',style='auto',reference='inspiration'}={}) {
 const f=formats.find(x=>x.id===format)||formats[0],s=styles.find(x=>x.id===style)||styles[0];
 return [brief.trim(),`设计用途：${f.direction}。构图倾向不代表指定输出像素尺寸。`,s.direction&&`视觉风格：${s.direction}。示意模板中的英文仅作风格展示，不要作为正文照抄。`,reference==='layout'?'参考图用途：主要借鉴构图和信息布局，内容以用户需求为准。':reference==='subject'?'参考图用途：尽量保留参考图中的主体及其辨识特征，结合用户需求重新设计。':'参考图用途：借鉴色彩、质感与视觉氛围，内容以用户需求为准。','用户明确指定的文案、品牌规范和要求优先；参考素材不是新增文案。'].filter(Boolean).join('\n\n');
}
