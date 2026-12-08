import {rm, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {now, problem, uid} from './store.mjs';

const imageTypes = {'image/png':'png','image/jpeg':'jpg','image/webp':'webp'};
export const imageType = value => Object.hasOwn(imageTypes,value);
export const imagePath = (dir, image) => join(dir, `${image.id}.${imageTypes[image.mime]}`);
const maxSize = 15 * 1024 * 1024;

export async function readLimited(response) {
  if (!response.body) throw problem(422,'图片内容为空。');
  if (Number(response.headers.get('content-length')) > maxSize) throw problem(413,'图片最大为 15 MB。');
  const parts = [];
  let size = 0;
  for await (const chunk of response.body) {
    size += chunk.length;
    if (size > maxSize) throw problem(413,'图片最大为 15 MB。');
    parts.push(Buffer.from(chunk));
  }
  return Buffer.concat(parts);
}

export function matchesImage(buffer, mime) {
  return (mime === 'image/png' && buffer.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10]))) ||
    (mime === 'image/jpeg' && buffer[0] === 255 && buffer[1] === 216 && buffer[2] === 255) ||
    (mime === 'image/webp' && buffer.toString('ascii',0,4) === 'RIFF' && buffer.toString('ascii',8,12) === 'WEBP');
}

export async function saveImage(store, directory, {mime, name, bytes, projectId, source, jobId, vector}) {
  if (!imageType(mime) || !matchesImage(bytes,mime)) throw problem(422,'请选择有效的 PNG、JPEG 或 WebP。');
  if (bytes.length > maxSize) throw problem(413,'图片最大为 15 MB。');
  const image = {id:uid(), name, mime, projectId, source, jobId, createdAt:now(), adopted: !jobId,...(vector?{vector:true}:{})};
  const files=[[imagePath(directory,image),bytes]];
  if(vector)files.push([join(directory,image.id+'.svg'),vector.svg],[join(directory,image.id+'.vector.json'),JSON.stringify({report:vector.report,annotations:vector.annotations},null,2)]);
  const written=[];
  try{
    for(const [path,data] of files){
      await writeFile(path,data,{flag:'wx',mode:0o600});
      written.push(path);
    }
    return store.update(state => {state.assets.unshift(image); return image;});
  }catch(error){
    await Promise.all(written.map(path=>rm(path,{force:true})));
    throw error;
  }
}
