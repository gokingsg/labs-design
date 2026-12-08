import {networkInterfaces} from 'node:os';
import {join} from 'node:path';
import {teamHubUrl,teamMemberName} from '../../../../packages/schema/team-calendar.mjs';
import {startTeamHub} from './hub.mjs';

/*
 * T36 · 本机服务一侧的团队共享。
 * 设置保存在 workspace.json 的 team 字段：{mode,hubUrl,token,member}。令牌只在本机服务里使用，不随 /api/state 返回。
 * 团队模式下日历读写改走团队中枢，本机排期保持原样，退出团队后恢复显示。
 */
const problem=(status,message)=>Object.assign(new Error(message),{status});
const lanAddresses=port=>Object.values(networkInterfaces()).flat()
  .filter(item=>item&&item.family==='IPv4'&&!item.internal).map(item=>`http://${item.address}:${port}`);

export function createTeam({store,root,validate,owner}){
  let hub=null;
  let cache={events:[],members:[],at:0,error:''};
  let refreshing=null;
  const settings=()=>store.read().team??{mode:'off'};

  async function call(path,{method='GET',body,token=settings().token,hubUrl=settings().hubUrl}={}){
    const response=await fetch(hubUrl+path,{method,signal:AbortSignal.timeout(6000),
      headers:{'content-type':'application/json',...(token?{authorization:'Bearer '+token}:{})},body:body===undefined?undefined:JSON.stringify(body)})
      .catch(()=>{throw problem(502,'无法连接团队中枢。请确认对方的 Labs Design 正在运行，并在同一局域网。');});
    const result=await response.json().catch(()=>({}));
    if(!response.ok)throw problem(response.status===401?401:response.status>=500?502:response.status,result.error??'团队中枢拒绝了请求。');
    return result;
  }
  async function enroll(hubUrl,code,name){
    const url=teamHubUrl(hubUrl);
    const health=await call('/team/health',{hubUrl:url,token:''});
    if(health.service!=='labs-team-hub')throw problem(502,'该地址不是 Labs Design 团队中枢。');
    const result=await call('/team/join',{method:'POST',hubUrl:url,token:'',body:{code:String(code??''),name:teamMemberName(name||owner())}});
    return {hubUrl:url,token:result.token,member:result.member,hub:result.hub};
  }

  async function host(name){
    if(!hub)hub=await startTeamHub({root:join(root,'team'),validate});
    const joined=await enroll(`http://127.0.0.1:${hub.port}`,hub.joinCode(),name);
    store.update(state=>{state.team={mode:'host',...joined};});
    cache.at=0;
    return publicState();
  }
  async function member(hubUrl,code,name){
    if(hub){await hub.close();hub=null;}
    const joined=await enroll(hubUrl,code,name);
    store.update(state=>{state.team={mode:'member',...joined};});
    cache.at=0;
    return publicState();
  }
  async function leave(){
    if(hub){await hub.close();hub=null;}
    store.update(state=>{state.team={mode:'off'};});
    cache={events:[],members:[],at:0,error:''};
  }
  async function resume(){
    // 主持人重启本机服务后自动恢复团队中枢，成员令牌保持有效。
    if(settings().mode==='host'&&!hub)hub=await startTeamHub({root:join(root,'team'),validate}).catch(error=>{cache.error=error.message;return null;});
  }

  async function refresh(force=false){
    if(settings().mode==='off')return;
    if(!force&&Date.now()-cache.at<2500)return;
    refreshing??=call('/team/events').then(result=>{cache={events:result.events,members:result.members,at:Date.now(),error:''};})
      .catch(error=>{cache={...cache,at:Date.now(),error:error.message};}).finally(()=>{refreshing=null;});
    // 页面每 1.5 秒轮询一次状态。中枢离线时不能拖住轮询，只有首次与写入后等待结果。
    if(force||!cache.at)await refreshing;
  }
  function publicState(){
    const team=settings();
    if(team.mode==='off')return {mode:'off'};
    return {mode:team.mode,hubUrl:team.hubUrl,member:team.member,members:cache.members,error:cache.error,syncedAt:cache.at?new Date(cache.at).toISOString():'',
      ...(team.mode==='host'&&hub?{joinCode:hub.joinCode(),addresses:lanAddresses(hub.port)}:{})};
  }
  const active=()=>settings().mode!=='off';
  return {
    active,host,member,leave,resume,refresh,publicState,
    events:()=>cache.events,
    owner:()=>settings().member?.name??owner(),
    async save(id,body){const record=await call('/team/events'+(id?'/'+id:''),{method:id?'PUT':'POST',body});await refresh(true);return record;},
    async remove(id){await call('/team/events/'+id,{method:'DELETE'});await refresh(true);},
    resetCode(){if(!hub)throw problem(409,'只有主持团队的设备可以更换加入码。');hub.resetCode();return publicState();},
    async close(){if(hub){await hub.close();hub=null;}}
  };
}
