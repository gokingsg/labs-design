const STORAGE_KEY='sea-flow-alpha-project';
let selected='4076',active=0,revision=0;
try{selected=globalThis.window?.localStorage?.getItem(STORAGE_KEY)||'4076'}catch{}
const listeners=new Set();
const emit=()=>{revision++;for(const listener of listeners)listener()};
export const selectedProject=()=>selected;
export const projectRevision=()=>revision;
export const activeProjectRequests=()=>active;
export const subscribeProject=listener=>{listeners.add(listener);return()=>listeners.delete(listener)};
export function selectProject(id){
 if(active)throw Error('任务运行中，请完成后再切换项目。');
 selected=String(id);try{globalThis.window?.localStorage?.setItem(STORAGE_KEY,selected)}catch{}
 emit();
}
export async function projectFetch(url,options={}) {
 const project=selected;
 active++;emit();
 try{return await fetch(url,{...options,headers:{...options.headers,'X-Sea-Project':project}})}
 finally{active--;emit()}
}
