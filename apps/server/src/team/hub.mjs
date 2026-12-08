import {createHash,randomBytes,randomUUID,timingSafeEqual} from 'node:crypto';
import {existsSync,mkdirSync,readFileSync,renameSync,rmSync,writeFileSync} from 'node:fs';
import {createServer} from 'node:http';
import {join} from 'node:path';
import {TEAM_PORTS,teamLimits,teamMemberName} from '../../../../packages/schema/team-calendar.mjs';

/*
 * T36 · 局域网共享排期服务（团队中枢）。
 * 只在用户点击「开启团队共享」后由本机服务在进程内启动，监听 0.0.0.0 的 4620–4625（docs/03 §3 已登记）。
 * 浏览器不能直接访问：带 Origin 的请求一律拒绝，成员的 Labs 本机服务以服务端身份代理调用。
 * 身份：加入码换取成员令牌，令牌只保存哈希。成员名来自加入时的 Alpha 账号名（未登录为本机名），中枢不校验 Alpha 令牌。
 */
const sha=value=>createHash('sha256').update(value).digest('hex');
const same=(a,b)=>{const x=Buffer.from(a),y=Buffer.from(b);return x.length===y.length&&timingSafeEqual(x,y);};
const problem=(status,message)=>Object.assign(new Error(message),{status});
export const newJoinCode=()=>randomBytes(5).toString('base64url').toUpperCase().replace(/[^A-Z0-9]/g,'').padEnd(6,'7').slice(0,6);

function openHubStore(root){
  mkdirSync(root,{recursive:true,mode:0o700});
  const path=join(root,'team-hub.json');
  let current=existsSync(path)?JSON.parse(readFileSync(path,'utf8')):{id:randomUUID(),joinCode:newJoinCode(),members:[],events:[],revision:0};
  function update(change){
    const next=structuredClone(current);
    const result=change(next);
    next.revision=(next.revision??0)+1;
    const temp=join(root,`.team-hub-${randomUUID()}`);
    try{writeFileSync(temp,JSON.stringify(next,null,2),{flag:'wx',mode:0o600,flush:true});renameSync(temp,path);}
    finally{rmSync(temp,{force:true});}
    current=next;
    return result;
  }
  if(!existsSync(path))update(()=>{});
  return {read:()=>current,update};
}

export async function startTeamHub({root,validate,ports=TEAM_PORTS,host='0.0.0.0'}){
  const store=openHubStore(root);
  const failures=new Map();
  const json=(response,status,body)=>{response.writeHead(status,{'content-type':'application/json; charset=utf-8','cache-control':'no-store'});response.end(JSON.stringify(body));};
  async function input(request){
    let size=0;const chunks=[];
    for await(const chunk of request){size+=chunk.length;if(size>teamLimits.body)throw problem(413,'请求内容过大。');chunks.push(chunk);}
    try{return JSON.parse(Buffer.concat(chunks).toString('utf8')||'{}');}catch{throw problem(400,'请求格式无效。');}
  }
  function member(request){
    const token=/^Bearer ([A-Za-z0-9_-]{40,})$/.exec(request.headers.authorization??'')?.[1];
    const found=token&&store.read().members.find(item=>same(item.tokenHash,sha(token)));
    if(!found)throw problem(401,'团队令牌无效，请重新加入团队。');
    return found;
  }
  function limited(address){
    const now=Date.now(),list=(failures.get(address)??[]).filter(at=>now-at<10*60_000);
    failures.set(address,list);
    if(list.length>=teamLimits.joinAttempts)throw problem(429,'加入尝试过多，请 10 分钟后再试。');
    return ()=>list.push(now);
  }
  const view=state=>({id:state.id,revision:state.revision,events:state.events,members:state.members.map(({id,name,joinedAt})=>({id,name,joinedAt}))});

  async function route(request,response){
    if(request.headers.origin)throw problem(403,'团队中枢只接受 Labs 本机服务的请求。');
    const {pathname}=new URL(request.url,'http://hub');
    const method=request.method;
    if(method==='GET'&&pathname==='/team/health')return json(response,200,{ok:true,service:'labs-team-hub',id:store.read().id});
    if(method==='POST'&&pathname==='/team/join'){
      const fail=limited(request.socket.remoteAddress??'');
      const body=await input(request);
      if(typeof body.code!=='string'||!same(body.code.trim().toUpperCase(),store.read().joinCode)){fail();throw problem(403,'加入码不正确。');}
      const name=teamMemberName(body.name);
      const token=randomBytes(32).toString('base64url');
      const joined=store.update(state=>{
        if(state.members.length>=teamLimits.members)throw problem(409,'团队成员已满。');
        const existing=state.members.find(item=>item.name===name);
        // 同名重新加入视为同一成员换新设备：旧令牌作废，排期归属不变。
        if(existing){existing.tokenHash=sha(token);existing.joinedAt=new Date().toISOString();return existing;}
        const record={id:randomUUID(),name,tokenHash:sha(token),joinedAt:new Date().toISOString()};
        state.members.push(record);
        return record;
      });
      return json(response,201,{token,member:{id:joined.id,name:joined.name},hub:store.read().id});
    }
    const who=member(request);
    if(method==='GET'&&pathname==='/team/events')return json(response,200,view(store.read()));
    const match=pathname.match(/^\/team\/events(?:\/([a-z0-9-]{1,64}))?$/);
    if(match&&['POST','PUT'].includes(method)){
      const body=await input(request);
      const change=validate(body,who.name);
      const record=store.update(state=>{
        const existing=match[1]?state.events.find(item=>item.id===match[1]):null;
        if(match[1]&&!existing)throw problem(404,'找不到这条排期。');
        if(existing&&existing.owner!==who.name)throw problem(403,'只有主责人可以修改排期。');
        if(existing&&existing.updatedAt!==body.updatedAt)throw problem(409,'排期已被其他成员更新。请关闭编辑后重新打开。');
        if(!existing&&state.events.length>=teamLimits.events)throw problem(409,'团队排期数量已达上限。');
        const next={id:existing?.id??randomUUID(),...change,owner:who.name,updatedAt:new Date().toISOString()};
        if(existing)Object.assign(existing,next);else state.events.push(next);
        return next;
      });
      return json(response,201,record);
    }
    if(match?.[1]&&method==='DELETE'){
      store.update(state=>{
        const event=state.events.find(item=>item.id===match[1]);
        if(!event)throw problem(404,'找不到这条排期。');
        if(event.owner!==who.name)throw problem(403,'只有主责人可以移除排期。');
        state.events=state.events.filter(item=>item.id!==event.id);
      });
      return json(response,200,{ok:true});
    }
    throw problem(404,'找不到该接口。');
  }

  const server=createServer((request,response)=>{
    route(request,response).catch(error=>json(response,error.status??500,{error:error.status?error.message:'团队中枢内部错误。'}));
  });
  server.requestTimeout=15_000;
  let port;
  for(const candidate of ports){
    try{await new Promise((ready,fail)=>{server.once('error',fail);server.listen(candidate,host,()=>{server.off('error',fail);ready();});});port=candidate;break;}
    catch(error){if(error.code!=='EADDRINUSE')throw error;}
  }
  if(!port)throw problem(503,`团队共享端口 ${ports[0]}–${ports.at(-1)} 均被占用。`);
  return {
    port,
    joinCode:()=>store.read().joinCode,
    resetCode:()=>store.update(state=>{state.joinCode=newJoinCode();return state.joinCode;}),
    close:()=>new Promise(ready=>server.close(()=>ready()))
  };
}
