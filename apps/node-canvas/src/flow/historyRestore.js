import {makeNode,nextId} from './nodeFactory.js';
import {ALPHA_API,currentAssetOrigin,urlToDataURL} from './alphaClient.js';
import {separationPortValue} from '../../shared/separation.js';
import {loadIllustrations,referenceSignature} from './illustrations.js';
import {loadStyles} from './styles.js';
import {selectedProject} from './projectSelection.js';

const MODULES={m1:'M1',m2:'M2',fusion:'image.fusion',separation:'image.separate',vectorize:'image.vectorize'};
const absolute=url=>url?.startsWith('/')?ALPHA_API+url:currentAssetOrigin(url);
const clone=value=>structuredClone(value);
export function historyKind(item){return item.kind||'m1';}
export function canRestoreHistory(item){return !!MODULES[historyKind(item)]&&!!item.candidates?.length;}

// Restore one run, not its ancestry or the old canvas. All I/O is completed before
// the caller appends nodes, so a missing archived input cannot leave a partial group.
export async function restoreHistoryGroup(item,{position={x:0,y:0},readImage=urlToDataURL,
  loadCharacterCatalog=loadIllustrations,loadStyleCatalog=loadStyles}={}) {
  if(!canRestoreHistory(item))throw Error('This history item has no restorable result. / 此记录没有可恢复的结果。');
  const kind=historyKind(item),defId=MODULES[kind],nodes=[],edges=[],warnings=[];
  const archived=clone(item);
  const main=makeNode(defId,{x:position.x+440,y:position.y});
  const origin={id:item.id,at:item.at,projectId:item.projectId||null,kind};
  main.data.params.restoredFrom=origin;
  nodes.push(main);
  const wire=(from,handle,to=main,target='image')=>edges.push({id:nextId('e'),source:from.id,sourceHandle:handle,target:to.id,targetHandle:target,type:'default'});
  let inputY=position.y;
  const inputPosition=()=>{const p={x:position.x,y:inputY};inputY+=420;return p;};
  function textInput(text,handle){
    if(!text)return;
    const node=makeNode('io.brief',inputPosition());node.data.params={value:text,restoredFrom:origin};nodes.push(node);wire(node,'text',main,handle);return node;
  }
  const refData=new Map();
  async function imageInput(refs,handle){
    if(!refs.length)return;
    const images=await Promise.all(refs.map(async ref=>{
      const key=ref.file||ref.url;
      if(!refData.has(key))refData.set(key,readImage(ref.url||absolute('/api/history/'+item.id+'/'+ref.file)));
      const url=await refData.get(key);
      if(typeof url!=='string'||!url.startsWith('data:image/'))throw Error('Archived input is not an image. / 历史输入图片不可用。');
      return url;
    }));
    const node=makeNode('io.image',inputPosition());
    node.data.params={images,restoredFrom:origin};nodes.push(node);wire(node,'image',main,handle);return node;
  }
  async function characterInput(ids,brief){
    if(!ids?.length)return null;
    try{
      const catalog=await loadCharacterCatalog(),byId=new Map((catalog.assets||[]).map(a=>[a.id,a]));
      const assets=ids.map(id=>{
        if(byId.has(id))return clone(byId.get(id));
        const prefix='poseboard_v1_';
        if(!id.startsWith(prefix))throw Error('Missing character asset');
        const members=id.slice(prefix.length).split('~').map(key=>byId.get(key));
        if(members.length<2||members.length>6||members.some(a=>a?.kind!=='pose')||new Set(members.map(a=>a.characterId)).size!==members.length)throw Error('Missing composite members');
        return {id,kind:'pose-composite',name:members.map(a=>a.name).join(' + '),action:'Selected poses',view:'Combined',members:clone(members),url:'/api/illustrations/assets/'+encodeURIComponent(id)};
      });
      const members=assets.flatMap(a=>a.members||[a]),characterIds=[...new Set(members.map(a=>a.characterId))];
      if(!characterIds.length||characterIds.some(id=>!id))throw Error('Missing character identity');
      const node=makeNode('io.character',inputPosition());
      const params={...node.data.params,selectionMode:characterIds.length===1?'single':'multiple',characterIds,
        referenceMode:assets.every(a=>a.kind==='sheet')?'sheet':'auto',brief,restoredFrom:origin};
      const reason='Exact archived character selection · 已恢复原人物素材';
      const referenceContext={brief,selectionReason:reason};
      const referenceResult={ok:true,assets,reason,libraryRevision:catalog.revision,referenceContext,signature:referenceSignature(params,brief)};
      node.data={...node.data,status:'done',params:{...params,referenceResult},output:{ok:true,status:'done',data:{portType:'image',value:{illustrationAssets:assets,referenceContext}},notes:reason}};
      nodes.push(node);wire(node,'image');return node;
    }catch{warnings.push('character');return null;}
  }
  async function styleInput(style,brief,budget){
    if(!style)return null;
    try{
      const catalog=await loadStyleCatalog();
      if(catalog.id!==style.styleId)throw Error('Style library changed');
      const ids=style.elementIds||[],byId=new Map((catalog.assets||[]).map(a=>[a.id,a]));
      if(ids.length>budget||ids.some(id=>!byId.has(id)))throw Error('Missing style elements');
      const node=makeNode('io.style',inputPosition());
      const params={...node.data.params,mode:'manual',limit:Math.max(1,ids.length),elementIds:[...ids],brief,restoredFrom:origin};
      const signature=JSON.stringify({projectId:selectedProject(),mode:params.mode,limit:params.limit,elementIds:params.elementIds,scene:brief,budget,revision:catalog.revision});
      const result={...style,ok:true,brief,assets:ids.map(id=>clone(byId.get(id))),revision:catalog.revision,signature};
      node.data={...node.data,status:'done',params:{...params,styleResult:result},output:{ok:true,status:'done',data:{portType:'config',value:result},notes:result.reason}};
      nodes.push(node);wire(node,'style',main,'style');return node;
    }catch{warnings.push('style');return null;}
  }
  const refs=archived.refs||[];
  if(kind==='m1'){
    // meta.brief is the actual M1 input; provenance.brief may be the shorter
    // original before Prompt Creative. Do not fabricate an unarchived AI node.
    textInput(archived.brief||'', 'brief');
    await imageInput(refs,'refs');
    if(!archived.brief)warnings.push('brief');
    const original=archived.candidates?.[0]?.provenance?.origins?.[0]?.brief;
    if(original&&original!==archived.brief){main.data.params.restoredOriginalBrief=original;warnings.push('upstream');}
  }else if(kind==='m2'){
    const base=refs.filter(r=>/^source\./.test(r.file||''));
    const other=refs.filter(r=>!base.includes(r));
    const request=archived.characterRequest||(archived.illustrationIds?.length?{brief:archived.brief,instruction:archived.instruction}:null);
    main.data.params.instruction=archived.instruction??request?.instruction??archived.brief??'';
    let character=null,hasBase=false;
    if(request){
      character=await characterInput(archived.illustrationIds,request.brief||archived.brief||'');
      if(!character){
        // Never disguise several people as a multi-image upload: M2's base
        // resolver consumes only its first image, not the whole collection.
        if(archived.illustrationIds?.length||!archived.style)warnings.push('character');
        if(base.length){await imageInput(base.slice(0,1),'image');hasBase=true;main.data.params.referenceBehavior='refine';}
      }
      // The current creative executor cannot express characters plus a separate
      // base image (even with a second edge). Keep the missing base explicit.
      if(base.length&&character)warnings.push('references');
    }else{
      // Old M2 archives always used refs[0] as the base; newer ones call it source.
      const source=base.length?base.slice(0,1):refs.filter(r=>!/^element-|^character-/.test(r.file||'')).slice(0,1);
      await imageInput(source,'image');hasBase=source.length>0;
      main.data.params.referenceBehavior='refine';
      if(!hasBase)warnings.push('input');
      if(other.length&&base.length&&!archived.style)warnings.push('references');
    }
    const scene=[...new Set([character?.data.params.brief,archived.style?.brief,main.data.params.instruction]
      .flatMap(v=>typeof v==='string'?v.split(/\n\s*\n/):[]).filter(v=>v.trim()))].join('\n\n');
    const style=await styleInput(archived.style,scene,Math.max(0,6-(character?.data.params.referenceResult.assets.length||0)-(hasBase?1:0)));
    if(request&&!character&&style)delete main.data.params.referenceBehavior;
    if(request&&base.length&&!hasBase&&!character)warnings.push('references');
  }else if(kind==='fusion'){
    main.data.params.instruction=archived.prompt||'';
    await imageInput(refs.filter(r=>/^background\./.test(r.file||'')),'background');
    await imageInput(refs.filter(r=>/^foreground\./.test(r.file||'')),'foreground');
    if(refs.length<2)warnings.push('input');
  }else{
    await imageInput(refs.slice(0,1),'image');
    if(!refs.length)warnings.push('input');
    if(kind==='separation'){
      if(archived.subjects||archived.prompt)main.data.params.subjects=archived.subjects||archived.prompt;
      else warnings.push('subjects');
    }
  }
  const candidates=archived.candidates.map(c=>({...c,historyId:item.id,workflowId:c.workflowId||item.workflowId,
    url:absolute(c.url||'/api/history/'+item.id+'/'+c.file),svgUrl:absolute(c.svgUrl),reportUrl:absolute(c.reportUrl)}));
  const value={real:true,module:defId,plan:archived.plan||archived.prompt||'',prompt:archived.prompt||'',
    titles:archived.titles||candidates.map(c=>c.title),candidates,usage:archived.usage,
    historyId:item.id,workflowId:item.workflowId,projectId:item.projectId,elapsedMs:item.elapsedMs,
    ...(archived.report?{report:archived.report}:{})};
  const output={ok:true,node:main.id,def:defId,status:'review',at:item.at,durationMs:item.elapsedMs,
    data:{portType:'image',value},notes:'Restored archive · 历史恢复 · '+item.id};
  main.data={...main.data,status:'review',output,params:{...main.data.params,value:JSON.stringify(value),selectedCand:0}};
  for(const [i,handle] of (kind==='separation'?['foreground','background']:[kind==='m1'?'candidates':'image']).entries()){
    const out=makeNode('io.output',{x:position.x+920,y:position.y+i*460});
    const outValue=kind==='separation'?separationPortValue(value,handle):value;
    out.data={...out.data,status:'review',output:{...output,node:out.id,def:'io.output',data:{portType:'image',value:outValue}},
      params:{value:JSON.stringify(outValue),restoredFrom:origin}};
    nodes.push(out);wire(main,handle,out,'result');
  }
  main.data.params.restoreWarnings=[...new Set(warnings)];
  main.selected=true;
  return {nodes,edges,mainId:main.id,warnings:main.data.params.restoreWarnings};
}

// Put the compact group to the right of existing nodes, outside their measured
// bounds. No original positions, selections, connections or parameters are changed.
export function historyRestorePosition(nodes,center={x:0,y:0}){
  if(!nodes.length)return {x:Math.round(center.x-600),y:Math.round(center.y-200)};
  return {x:Math.ceil(Math.max(...nodes.map(n=>n.position.x+(n.measured?.width||n.width||Number(n.style?.width)||380)))+140),
    y:Math.min(...nodes.map(n=>n.position.y))};
}

// The normal canvas saves parameters only; reconstruct archived previews from
// params.value on reload without retaining transient running/error state.
export function hydrateHistoryNode(node){
  const params=node.data?.params;
  if(!params?.restoredFrom||!params.value)return node;
  try{
    const value=JSON.parse(params.value);
    if(!value?.real||!value.candidates?.length)return node;
    return {...node,data:{...node.data,status:'review',output:{ok:true,node:node.id,def:node.data.defId,status:'review',
      at:params.restoredFrom.at,data:{portType:'image',value},notes:'Restored archive · 历史恢复 · '+params.restoredFrom.id}}};
  }catch{return node;}
}
