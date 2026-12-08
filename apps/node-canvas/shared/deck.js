// Full deck: the canvas, the local service and Alpha share this contract.
// Style comes from the upstream PPT style node; structure from the 52 Sea template layouts.
export const DECK_LIMITS=Object.freeze({brief:30000,minPages:2,maxPages:30,attachments:6});
const HEX=/^#[0-9a-f]{6}$/i;
// Library style ids can contain dots (together.ai, x.ai); '..' and slashes stay out of history file names.
const fail=message=>{throw Object.assign(new Error(message),{status:400});};

export function validateDeckRequest(p={}){
 const brief=typeof p.brief==='string'?p.brief.trim():'';
 if(!brief||brief.length>DECK_LIMITS.brief)fail(`请填写整套演示内容（最多 ${DECK_LIMITS.brief} 字）。`);
 const pageCount=Number(p.pageCount);
 if(!Number.isInteger(pageCount)||pageCount<DECK_LIMITS.minPages||pageCount>DECK_LIMITS.maxPages)fail(`整套幻灯片页数须为 ${DECK_LIMITS.minPages}–${DECK_LIMITS.maxPages}。`);
 const s=p.style;
 if(!s||typeof s.historyId!=='string'||!/^slidestyle-[\w-]+$/.test(s.historyId)||typeof s.direction!=='string'||!/^[\w-]+(?:\.[\w-]+)*$/.test(s.direction))fail('请连接 PPT 样式节点并选用一个风格。');
 if(!Array.isArray(p.attachments)||p.attachments.length>DECK_LIMITS.attachments)fail(`图片附件最多 ${DECK_LIMITS.attachments} 张。`);
 if(p.palette){const c=p.palette.colors;if(!Array.isArray(c)||!c.length||c.some(x=>!HEX.test(x?.hex)))fail('色板格式无效，请重新生成色板。');}
 return {brief,pageCount,style:{historyId:s.historyId,direction:s.direction},logo:p.logo||null,attachments:p.attachments,
  palette:p.palette?{colors:p.palette.colors.map(({hex,role})=>({hex,role}))}:null};
}
