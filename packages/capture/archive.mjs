import {createHash} from 'node:crypto';
import {brotliDecompressSync,gunzipSync,inflateSync} from 'node:zlib';
import captureState from './upstream/capture-state.cjs';

const {captureIsolatedRegion} = captureState;
const assetLimit=18*1024*1024;
const imageLimit=6*1024*1024;
const sourceMime = value => /^image\/(?:png|jpe?g|gif|webp|avif|svg\+xml|bmp|x-icon|vnd\.microsoft\.icon)$/i.test(value);
const png = bytes => bytes.length>=8&&bytes.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10]));
const jpeg= bytes => bytes.length>3&&bytes[0]===255&&bytes[1]===216&&bytes[2]===255;
const gif= bytes => /^GIF8[79]a$/.test(bytes.toString('ascii',0,6));

function parseDataUrl(ref) {
  const [,type,encoded,data] = /^data:([^;,]+)(;base64)?,([\s\S]*)$/.exec(ref)||[];
  if(!type || !sourceMime(type) || data.length>imageLimit*1.5) throw new Error('内联图片格式或大小不可用。');
  return {mime:type,bytes:encoded ? Buffer.from(data,'base64') : Buffer.from(decodeURIComponent(data))};
}

function unpack(response) {
  if (!response || response.status<200||response.status>=300) throw new Error('图片没有成功加载。');
  const encoders={gzip:gunzipSync,br:brotliDecompressSync,deflate:inflateSync};
  const encoding=response.headers['content-encoding'];
  const bytes=Object.hasOwn(encoders,encoding) ? encoders[encoding](response.body,{maxOutputLength:imageLimit}) : response.body;
  let mime=(response.headers['content-type']||'').split(';')[0];
  if (png(bytes)) mime='image/png';
  if (jpeg(bytes)) mime='image/jpeg';
  if (gif(bytes)) mime='image/gif';
  return {mime,bytes};
}

async function normalize(image,converter) {
  const {bytes,mime}=image;
  if (!bytes.length||bytes.length>imageLimit||!sourceMime(mime)) throw new Error('图片格式或大小不可用。');
  if (png(bytes)) return {bytes,mime:'image/png',ext:'png'};
  if (jpeg(bytes)) return {bytes,mime:'image/jpeg',ext:'jpg'};
  if (gif(bytes)) return {bytes,mime:'image/gif',ext:'gif'};
  const data=await converter.evaluate(async ref=>{
    const image=new Image();
    image.src=ref;
    await image.decode();
    const scale=Math.min(1,2500/Math.max(image.naturalWidth,image.naturalHeight));
    const canvas=document.createElement('canvas');
    canvas.width=Math.max(1,Math.round(image.naturalWidth*scale));
    canvas.height=Math.max(1,Math.round(image.naturalHeight*scale));
    canvas.getContext('2d').drawImage(image,0,0,canvas.width,canvas.height);
    return canvas.toDataURL('image/png');
  },`data:${mime};base64,${bytes.toString('base64')}`);
  const result=parseDataUrl(data);
  return {...result,ext:'png'};
}

export async function archiveDom(page, dom, {responses, converter, signal}) {
  const assets = {};
  const files = new Map();
  const inline = new Map(dom.assets.map(asset => [asset.id,asset.data]));
  let total=0;
  function add(bytes,mime,ext) {
    const sha256=createHash('sha256').update(bytes).digest('hex');
    const key=sha256+'.'+ext;
    if (!Object.hasOwn(assets,key)) {
      if (total+bytes.length>assetLimit) throw new Error('超过单个画板的素材大小限制。');
      total+=bytes.length;
      assets[key]={sha256,mime,data:bytes.toString('base64'),bytes:bytes.length};
    }
    return key;
  }
  async function materialize(ref) {
    if(!files.has(ref)) files.set(ref,(async()=>{
      signal?.throwIfAborted();
      const input=ref.startsWith('data:')?parseDataUrl(ref):unpack(responses.get(ref));
      const {bytes,mime,ext}=await normalize(input,converter);
      return '/web-assets/'+add(bytes,mime,ext);
    })());
    return files.get(ref);
  }
  const entries=[];
  function collect(node) {
    if(!node)return;
    if (node.type==='image') {
      const reference=node.remote||node.src||inline.get(node.asset);
      delete node.remote;delete node.src;delete node.asset;
      if(reference) entries.push({ref:reference,set:src=>{node.src=src;}});
    }
    if(node.styles?.bgImage){
      const ref=node.styles.bgImage;
      delete node.styles.bgImage;
      entries.push({ref,set:src=>{node.styles.bgImage=src;}});
    }
    for(const child of node.children||[])collect(child);
  }
  collect(dom.root);
  let next=0;
  let missed=0;
  await Promise.all(Array.from({length:Math.min(entries.length,4)},async()=>{
    while(next<entries.length) {
      const {ref,set}=entries[next++];
      try{set(await materialize(ref));}catch{missed++;}
    }
  }));
  if(missed)dom.warnings.push(`${missed} 个图片或背景无法归档，保留其他可编辑图层。`);
  dom.assets=[];
  for(const region of dom.regions.slice(0,24)) {
    try {
      if(signal?.aborted || region.rect.w*region.rect.h>4500000) throw new Error();
      const bytes=await captureIsolatedRegion(page,region);
      region.file=add(bytes,'image/png','png');
    } catch {dom.warnings.push('部分视频、画布或嵌入区域无法保留截图。');break;}
  }
  if(dom.regions.length>24)dom.warnings.push('动效区域已达到截图上限，文字和其他图层仍可编辑。');
  return assets;
}
