export const RATIONALE_ID = 'design.rationale';
// Origin snapshots belong to the image, never to the current text in its former input node.
export function originSnapshot({id,brief='',prompt='',role='original'}) {
  return {version:1,origins:[{id,brief,prompt,role}],changes:[]};
}
export function inheritProvenance(provenance,change) {
  return {version:1,origins:structuredClone(provenance?.origins||[]),changes:[...(provenance?.changes||[]),change].filter(Boolean).slice(-20)};
}
export function fusionProvenance(background,foreground,instruction='') {
  const origins=[];
  for(const [role,p] of [['background',background],['foreground',foreground]]) {
    for(const origin of p?.origins||[])origins.push({...origin,role:origin.role==='original'?role:role+'/'+origin.role});
  }
  return {version:1,origins,changes:[{kind:'fusion',instruction}]};
}
export function provenanceMode(p) {
  if(p?.origins?.some(o=>o.prompt))return 'original_prompt';
  if(p?.origins?.some(o=>o.brief))return 'original_brief';
  return 'image_only';
}

function normalize(p){return {version:1,origins:Array.isArray(p?.origins)?p.origins.filter(o=>o&&typeof o==='object').map(o=>({id:String(o.id||''),role:String(o.role||'original'),brief:typeof o.brief==='string'?o.brief:'',prompt:typeof o.prompt==='string'?o.prompt:''})):[],changes:Array.isArray(p?.changes)?structuredClone(p.changes).slice(-20):[]};}
export function createProvenanceResolver(readRecord) {
  function resolve(source,seen=new Set()) {
    if(!source||typeof source!=='object')return {version:1,origins:[],changes:[]};
    const key=JSON.stringify([source.historyId,source.file,source.fileId]);
    if(seen.has(key)||seen.size>=64)return {version:1,origins:[],changes:[]};
    seen.add(key);
    const record=readRecord(source);
    if(!record)return source.provenance?.version===1?normalize(source.provenance):{version:1,origins:[],changes:[]};
    const {meta,candidate}=record;
    if(candidate.provenance)return normalize(candidate.provenance);
    if(meta.kind==='m2') {
      const parent=resolve(meta.source,seen);
      if(!parent.origins.length&&meta.characterRequest)return originSnapshot({id:candidate.id,brief:meta.characterRequest.brief,prompt:meta.prompt||''});
      return inheritProvenance(parent,{kind:'refine',instruction:meta.instruction||''});
    }
    if(meta.kind==='fusion')return {version:1,origins:[],changes:[]};
    // Old M1 archives have the brief, but do not have the actual first image prompt.
    return originSnapshot({id:candidate.id,brief:meta.originalBrief||meta.brief||'',prompt:candidate.firstPrompt||''});
  }
  return source=>resolve(source);
}
