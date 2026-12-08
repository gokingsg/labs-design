// General keeps the original contract/signature for existing saved canvases.
export function normalizeDesignMode(value) {
 if(value===undefined)return 'general';
 if(value==='general'||value==='logo')return value;
 throw Object.assign(new Error('创意设计模式无效，请选择 general 或 logo。'),{status:400});
}
export function creativeContract(mode) {
 return normalizeDesignMode(mode)==='logo'?'logo-brief-v1':'refined-brief-v1';
}
export function creativeCacheSignature({brief,params={},references,projectId='4076'}) {
 const mode=normalizeDesignMode(params.designMode);
 return JSON.stringify({contract:creativeContract(mode),projectId,brief,variationKey:params.variationKey||'',references});
}
export function matchesCreativeHistory(entry,{mode,projectId='4076',brief,references}) {
 const normalized=normalizeDesignMode(mode);
 return entry.contract===creativeContract(normalized)
  &&(entry.designMode??'general')===normalized
  &&(entry.projectId||'4076')===projectId&&entry.brief===brief&&entry.references===references;
}
