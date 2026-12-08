import contracts from './presentation-contracts.json' with {type:'json'};
// The 17-page showcase is three cover alternatives plus fourteen content structures.
export const PRESENTATION_ID='design.presentation';
export const SLIDE_STRUCTURES=[
 ['cover_1','封面 · 主构图','cover'],['cover_2','封面 · 文字构图','cover'],['cover_3','封面 · 留白构图','cover'],
 ['agenda','目录','agenda'],['section','章节过渡','section'],['key_message','结论与论据','key_message'],
 ['two_column','双栏并列','two_column'],['three_column','三栏并列','three_column'],['comparison','方案对比','comparison'],
 ['kpi','关键指标','kpi'],['trend','趋势图','trend'],['linear_process','线性流程','linear_process'],
 ['timeline','时间线','timeline'],['roadmap','路线图','roadmap'],['data_table','数据表','data_table'],
 ['pricing_tiers','套餐定价','pricing_tiers'],['closing','总结与行动','closing']
].map(([id,label,contract])=>({id,label,contract}));
export const PRESENTATION_STYLES=[['sea_corporate','Sea Corporate'],['editorial_minimal','Editorial Minimal'],['dark_technical','Dark Technical'],['neon_proposal','Neon Proposal'],['architectural_report','Architectural Report'],['monochrome_swiss','Monochrome Swiss'],['soft_serif_blue','Soft Serif Blue']].map(([id,label])=>({id,label}));
export function validatePresentationRequest(p={}){
 const bad=m=>{throw new Error(m);};
 if(typeof p.brief!=='string'||!p.brief.trim()||p.brief.length>30000)bad('请填写整套演示内容（最多 30000 字）。');
 if(!PRESENTATION_STYLES.some(s=>s.id===p.style))bad('请选择有效的演示风格。');
 if(!Number.isInteger(p.pageCount)||p.pageCount<2||p.pageCount>30)bad('整套幻灯片页数须为 2–30。');
 if(!Array.isArray(p.structures)||!p.structures.length||p.structures.some(id=>!SLIDE_STRUCTURES.some(s=>s.id===id))||new Set(p.structures).size!==p.structures.length)bad('请选择有效的基础模板结构。');
 if(!Array.isArray(p.attachments)||p.attachments.length>6)bad('图片附件最多 6 张。');
 if(p.palette){const c=p.palette.colors;if(!Array.isArray(c)||c.length!==5||c.some(c=>!/^#[0-9a-f]{6}$/i.test(c.hex)||!['primary','secondary'].includes(c.role))||!c.some(c=>c.role==='primary')||!c.some(c=>c.role==='secondary'))bad('色板必须包含五个有效 HEX 色，且区分主色和辅助色。');}
 return {...p,brief:p.brief.trim()};
}
export function presentationPrompt(p){
 return ['生成完整演示文稿，而不是单页示意图。',`目标页数：${p.pageCount}。风格：${p.style}。`,
 '以下结构来自 Alpha Slide Style Lab library 2.5.0 的 17 页示例（3 个封面变体 + 14 个内容页）。按叙事需要选用，不必把三个封面都放入最终演示。',
 '真实模板契约与几何（仅作为此 chatflow 的生成约束参考，不代表已运行原 workflow 29021 的渲染器）：'+JSON.stringify({version:contracts.version,canvas:contracts.canvas,structures:contracts.structures.filter(s=>p.structures.includes(s.id)),style:{...contracts.styles[p.style],variants:contracts.styles[p.style].variants.filter(v=>p.structures.includes(v.structure))}}),
 '允许的结构：'+p.structures.map(id=>{const s=SLIDE_STRUCTURES.find(s=>s.id===id);return `${s.label} (${s.contract})`;}).join('、'),
 p.palette?'品牌色板：'+JSON.stringify(p.palette.colors)+'。主色用于品牌与关键层级，辅助色用于图表和次级信息；保证文字对比度。':'未指定色板，采用所选风格默认配色。',
 p.logo?'第一张上传图片为品牌 Logo：保持原始比例、形状和颜色，不重绘文字。':'未提供品牌 Logo，不要虚构。',
 p.attachments.length?`另有 ${p.attachments.length} 张图片附件，按上传顺序作为内容或视觉参考；不得将附件误认成 Logo。`:'没有图片附件。',
 '保持事实、数据、单位和来源；信息不足时明确缺口，不编造。输出整套幻灯片及平台支持的下载/预览结果。',
 '演示内容与要求：\n'+p.brief].join('\n\n');
}
