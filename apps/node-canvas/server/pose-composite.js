import {Resvg} from '@resvg/resvg-js';
export const POSE_COMPOSITE_PREFIX='poseboard_v1_';
const escape=s=>String(s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&apos;'}[c]));
// Deterministic local contact sheet: preserve every selected pose, never redraw or crop.
export function composePoses(assets,read){
 const cols=Math.min(3,assets.length),rows=Math.ceil(assets.length/cols),cell=640,height=704;
 const tiles=assets.map((a,i)=>{const x=(i%cols)*cell,y=Math.floor(i/cols)*height;
 return `<image x="${x+16}" y="${y+16}" width="608" height="608" preserveAspectRatio="xMidYMid meet" href="data:image/png;base64,${read(a).toString('base64')}"/><text x="${x+320}" y="${y+653}" text-anchor="middle" font-family="Arial" font-size="22" fill="#222">${escape(a.name)}</text><text x="${x+320}" y="${y+681}" text-anchor="middle" font-family="Arial" font-size="16" fill="#555">${escape(a.action+' / '+a.view)}</text>`;
 }).join('');
 const svg=`<svg xmlns="http://www.w3.org/2000/svg" width="${cols*cell}" height="${rows*height}"><rect width="100%" height="100%" fill="white"/>${tiles}</svg>`;
 return Buffer.from(new Resvg(svg).render().asPng());
}
