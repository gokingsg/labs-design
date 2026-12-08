import {AsyncLocalStorage} from 'node:async_hooks';
const ACCESS_ROLES = ['generate','refine','creative','illustration','style','fusion','rationale','separation','vectorize','slideStyle','slideStyleAuto','deck'];
const bad = message => {throw Object.assign(new Error(message),{status:400})};
export function createProjectRouter({defaultConfig,env={},userAccess}) {
 const context=new AsyncLocalStorage();
 const original={...defaultConfig,projectId:'4076',name:'Sea AI Design',creativeWorkflowId:defaultConfig.creativeWorkflowId||'28174'};
 const backup={...defaultConfig,projectId:'4336',name:'Sea AI Design BC',token:'',tokenM2:'',workflowId:'',workflow2Id:''};
 for(const role of ['slideStyle','slideStyleAuto','deck','vectorize','canvas','creative','style','illustration','fusion','rationale','separation']){
  backup[role+'Token']=env['ALPHA_4336_'+role.toUpperCase()+'_TOKEN']||'';
  backup[role+'WorkflowId']=env['ALPHA_4336_'+role.toUpperCase()+'_WORKFLOW_ID']||'';
 }
 const profiles=new Map([['4076',Object.freeze(original)],['4336',Object.freeze(backup)]]);
 function get(id='4076'){const p=profiles.get(String(id));if(!p)bad('项目不存在，请从项目菜单中选择。');return p}
 function current(){return context.getStore()||original}
 function run(id,work){return context.run(get(id),work)}
 function role(name,p=current()){
  const unified=!!p.canvasWorkflowId;
  let workflowId=p[name+'WorkflowId'], token=p[name+'Token'];
  if(name==='generate'){
   workflowId=unified?p.canvasWorkflowId:p.workflowId;
   token=unified?p.canvasToken:p.token;
  }
  if(name==='refine'){
   workflowId=unified?p.canvasWorkflowId:p.workflow2Id;
   token=unified?p.canvasToken:p.tokenM2;
  }
  return {workflowId,token:token||userAccess?.credential(workflowId)};
 }
 function accessRoles(p=current()) {
  return ACCESS_ROLES.map(name=>[name,role(name,p)]);
 }
 return {current,run,get,accessRoles,
  config:new Proxy({}, {get:(_,key)=>current()[key]}),
  role:name=>new Proxy({}, {get:(_,key)=>role(name)[key]}),
  list:()=>[...profiles.values()].map(p=>({id:p.projectId,name:p.name,url:`https://ai.insea.io/projects/${p.projectId}/workflows`,configured:!!userAccess?.signedIn()||accessRoles(p).some(([,credential])=>credential.workflowId&&credential.token),ready:['canvas','creative','style','illustration','fusion','rationale','separation'].every(r=>p[r+'WorkflowId']&&p[r+'Token']),workflows:Object.fromEntries(['generate','refine','slideStyle','slideStyleAuto','deck','vectorize','canvas','creative','style','illustration','fusion','rationale','separation'].map(r=>[r,role(r,p).workflowId]))})),
  tokenForWorkflow(id){
   for(const p of profiles.values())for(const [workflow,token] of [[p.slideStyleWorkflowId,p.slideStyleToken],[p.deckWorkflowId,p.deckToken],[p.slideStyleAutoWorkflowId,p.slideStyleAutoToken],[p.vectorizeWorkflowId,p.vectorizeToken],[p.separationWorkflowId,p.separationToken],[p.rationaleWorkflowId,p.rationaleToken],[p.fusionWorkflowId,p.fusionToken],[p.canvasWorkflowId,p.canvasToken],[p.creativeWorkflowId,p.creativeToken],[p.styleWorkflowId,p.styleToken],[p.illustrationWorkflowId,p.illustrationToken],[p.workflowId,p.token],[p.workflow2Id,p.tokenM2]])if(id&&String(id)===String(workflow)&&token)return token;
   const known=[...profiles.values()].some(profile=>{
    const ids=[...accessRoles(profile).map(([,credential])=>credential.workflowId),profile.workflowId,profile.workflow2Id];
    return ids.some(workflow=>workflow && String(workflow)===String(id));
   });
   return known ? userAccess?.credential(id)||null : null;
  }
 };
}
