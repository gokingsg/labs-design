// 离线黄金样例：直接调用仓库内网页版算法，不访问网络。
import {readFileSync, writeFileSync} from 'node:fs';
import {extractPalette} from '../../../apps/node-canvas/shared/palette.js';
const cases = [];
function add(name, pixels) {
  try { cases.push({name, rgba: pixels, colors: extractPalette(pixels)}); }
  catch (error) { cases.push({name, rgba: pixels, error: error.message}); }
}
add('多色块', Array.from({length: 100}, (_, i) => [[240,20,50,255],[10,120,220,255],[250,230,40,255],[40,190,80,255],[90,30,170,255]][Math.floor(i/20)]).flat());
add('渐变', Array.from({length: 800}, (_, i) => [i%256, (i*7)%256, (i*13)%256,255]).flat());
add('纯色', Array.from({length: 40}, () => [255,255,255,255]).flat());
add('透明像素', Array.from({length: 50}, (_, i) => [i*5,20,200,i%3===0?0:i%3===1?127:128]).flat());
add('全透明', Array.from({length: 10}, () => [30,90,180,0]).flat());
add('超过采样上限', Array.from({length: 50001}, (_, i) => [i%256, (i*3)%256, (i*7)%256,255]).flat());
writeFileSync(new URL('./fixtures.json', import.meta.url), JSON.stringify(cases));
// referenceKey 的模块依赖 React。只提取并导入原函数，避免离线环境安装依赖。
const source = readFileSync(new URL('../../../apps/node-canvas/src/flow/creativeReferences.js', import.meta.url), 'utf8');
const start = source.indexOf('export function referenceKey(');
const end = source.indexOf('\nexport function creativeReferences(', start);
if (start < 0 || end < 0) throw Error('无法从源文件定位 referenceKey');
const {referenceKey} = await import('data:text/javascript;base64,' + Buffer.from(source.slice(start, end)).toString('base64'));
const references = [
  {image: {url: '/素材/参考图.png', source: null}, project: '项目-甲', version: 1},
  {image: {url: 'data:image/png;base64,YWJjLys=', source: null}, project: '4076', version: 1},
  {image: {url: '/path/"quoted"\\line\nnext\t\u0001', source: null}, project: '项目\\A', version: 1},
  {image: {url: '/音乐/𝄞.png', source: null}, project: '组合 e\u0301', version: 1},
  {image: {url: '', source: null}, project: '', version: 1}
];
writeFileSync(new URL('./reference-keys.json', import.meta.url), JSON.stringify(references.map(input => ({input, key: referenceKey(input)}))));
console.log(`已生成 ${cases.length} 组色板样例和 ${references.length} 组签名样例`);
