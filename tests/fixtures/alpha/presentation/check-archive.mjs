// 离线互读检查：用网页版 deck.loadStyle 读取 Swift 写入的测试存档，不执行存档 HTML。
import {loadStyle} from '../../../../apps/node-canvas/server/deck.js';
import {existsSync} from 'node:fs';
import {join} from 'node:path';
const [root,id,direction]=process.argv.slice(2);
const style=loadStyle({historyId:id,direction},(history,file)=>{
 const path=join(root,history,file);return existsSync(path)?path:null;
});
console.log(JSON.stringify({name:style.name,label:style.label,examples:Object.keys(style.examples),heroMime:style.hero?.mime||null,hasDesign:!!style.designMd}));
