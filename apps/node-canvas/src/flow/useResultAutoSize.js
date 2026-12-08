import {useLayoutEffect,useRef} from 'react';
import {useReactFlow} from '@xyflow/react';

// A manual resize leaves an explicit height on React Flow's wrapper. Measure
// the content at its natural height when a new result arrives, then grow that
// wrapper too. Keep its width and any extra height the user already allocated.
export function useResultAutoSize(id,data) {
 const ref=useRef(null),enabled=useRef(true);
 const {getNode,updateNode}=useReactFlow();
 const p=data.params||{};
 useLayoutEffect(()=>{
  const root=ref.current;
  if(!root)return;
  enabled.current=true;
  let frame;
  const fit=()=>{
   if(!enabled.current)return;
   const node=getNode(id);if(!node||node.resizing)return;
   const old=root.style.height;
   root.style.height='auto';
   const natural=Math.ceil(root.offsetHeight);
   root.style.height=old;
   const current=node.height??node.measured?.height??root.offsetHeight;
   // Long text remains scrollable instead of making a many-screen-tall node.
   const target=Math.min(natural,1000);
   if(target>current+2)updateNode(id,n=>({height:target,style:{...n.style,height:target}}));
  };
  const schedule=()=>{cancelAnimationFrame(frame);frame=requestAnimationFrame(fit)};
  schedule();
  root.addEventListener('load',schedule,true);
  root.addEventListener('toggle',schedule,true);
  return()=>{cancelAnimationFrame(frame);root.removeEventListener('load',schedule,true);root.removeEventListener('toggle',schedule,true)};
 },[id,data.output,p.creativeResult,p.styleResult,p.referenceResult,getNode,updateNode]);
 return {ref,onResizeStart:()=>{enabled.current=false}};
}
