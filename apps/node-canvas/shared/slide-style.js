// PPT style lab: shared contract between the canvas, the local service and Alpha.
// Structure comes from the Sea template key pages; style is explored per direction.
export const SLIDE_STYLE_ID='design.slideStyle';
// Comparison node: the workflow proposes its own three styles instead of drawing them from the library.
export const SLIDE_STYLE_AUTO_ID='design.slideStyleAuto';
export const SLIDE_STYLE_PAGES=[
 ['cover','封面','01'],['toc','目录','02'],['section','章节页','04'],
 ['three','三栏内容','07'],['kpi','指标页','15'],['imageText','图文页','43']
].map(([id,label,source])=>({id,label,source}));
// Each run explores this many styles, drawn at random from the DESIGN.md library (shared/design-md).
export const SLIDE_STYLE_SLOTS=3;
// Only the cover uses a generated image; it reaches the page through this CSS variable.
export const SLIDE_STYLE_ASSETS=['hero'];
export const SLIDE_STYLE_LIMITS=Object.freeze({refs:4,brief:4000});

const fail=message=>{throw Object.assign(new Error(message),{status:400});};
const HEX=/^#[0-9a-f]{6}$/i;

export function validateSlideStyleRequest(p={}){
 const brief=typeof p.brief==='string'?p.brief.trim():'';
 if(brief.length>SLIDE_STYLE_LIMITS.brief)fail(`风格描述最多 ${SLIDE_STYLE_LIMITS.brief} 字。`);
 if(!Array.isArray(p.refs)||p.refs.length>SLIDE_STYLE_LIMITS.refs)fail(`参考图最多 ${SLIDE_STYLE_LIMITS.refs} 张。`);
 if(!brief&&!p.refs.length)fail('请至少提供一张参考图或一段风格描述。');
 if(p.palette){const c=p.palette.colors;if(!Array.isArray(c)||!c.length||c.some(x=>!HEX.test(x?.hex)))fail('色板格式无效，请重新生成色板。');}
 return {brief,refs:p.refs,palette:p.palette?{colors:p.palette.colors.map(({hex,role})=>({hex,role}))}:null};
}

// Assets a page actually needs: its own HTML, plus theme rules that are global or scoped to this page.
export function pageAssetKeys(themeCss,html,pageId,keys){
 const used=new Set(keys.filter(key=>html.includes('--asset-'+key)));
 for(const m of themeCss.matchAll(/([^{}]*)\{([^{}]*)\}/g)){
  const pages=[...m[1].matchAll(/data-page=["']?([\w-]+)/g)].map(x=>x[1]);
  if(pages.length&&!pages.includes(pageId))continue;
  for(const key of keys)if(m[2].includes('--asset-'+key))used.add(key);
 }
 return keys.filter(key=>used.has(key));
}

// Chromium drops var() substitutions above ~2 MB, so oversized assets are written into the CSS directly.
const VAR_LIMIT=1900000;

// One self-contained 960x540 document per page: preview iframe and download share it.
export function pageDocument({themeCss,html,title,assets={},pageId=''}){
 const keys=pageAssetKeys(themeCss,html,pageId,Object.keys(assets));
 let css=themeCss,body=html;const vars=[];
 for(const key of keys){
  const url=`url("${assets[key]}")`;
  if(url.length<VAR_LIMIT)vars.push(`--asset-${key}:${url}`);
  else{const re=new RegExp(`var\\(\\s*--asset-${key}\\s*\\)`,'g');css=css.replace(re,url);body=body.replace(re,url);}
 }
 const root=vars.length?`:root{${vars.join(';')}}`:'';
 const csp="default-src 'none'; img-src data:; style-src 'unsafe-inline'; font-src data:";
 return `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="${csp}"><meta name="viewport" content="width=960"><title>${title.replace(/[<&"]/g,'')}</title><style>html,body{margin:0;padding:0}body{width:960px;height:540px;overflow:hidden}.slide{position:relative;width:960px;height:540px;overflow:hidden;box-sizing:border-box}${root}${css}</style></head><body>${body}</body></html>`;
}
