import {fork} from 'node:child_process';
import {existsSync,mkdirSync} from 'node:fs';
import {request as httpRequest} from 'node:http';
import {homedir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';

/*
 * T37 · 原 node-canvas 画板的后台。
 * 源项目 server/index.js 原样作为子进程运行（apps/node-canvas/server），只监听 127.0.0.1 的 4598，占用时 4599（docs/03 §3）。
 * 浏览器只访问 Labs 本机服务的 /node-canvas/api/*，经过 Labs 的来源校验后再转发，不直接暴露子进程。
 * 凭证：<数据目录>/node-canvas.env 优先，否则只读源项目 server/.env（负责人 2026-12-02 选定，不复制密钥）。
 */
const entry=fileURLToPath(new URL('../../node-canvas/server/index.js',import.meta.url));
const sourceEnv=()=>process.env.LABS_NODE_CANVAS_SOURCE_ENV||join(homedir(),'Codex','sea-ai-design-transformation','node-canvas','server','.env');
export const NODE_CANVAS_PORTS=[4598,4599];
const forwarded=['content-type','content-length','accept','x-sea-project'];
const problem=(status,message)=>Object.assign(new Error(message),{status});

export function createNodeCanvas({root,ports=NODE_CANVAS_PORTS,envFile}){
  let child=null,port=0,starting=null,closed=false;
  const spawned=new Set();
  const credentials=()=>envFile??[join(root,'node-canvas.env'),sourceEnv()].find(path=>existsSync(path));

  function launch(candidate){
    const data=join(root,'node-canvas');
    mkdirSync(join(data,'history'),{recursive:true,mode:0o700});
    const env={...process.env,PORT:String(candidate),SEA_HISTORY_DIR:join(data,'history'),SEA_SERVICE_DIR:join(data,'service')};
    delete env.SEA_CANVAS_DESKTOP;
    const file=credentials();
    if(file)env.SEA_CANVAS_ENV_FILE=file;else env.SEA_CANVAS_ENV_FILE=join(data,'missing.env');
    return new Promise((ready,fail)=>{
      const process_=fork(entry,[],{env,silent:true,execArgv:[]});
      spawned.add(process_);
      process_.once('exit',()=>spawned.delete(process_));
      if(closed)process_.kill();
      let output='';
      const timer=setTimeout(()=>{process_.kill();fail(problem(503,'画板后台启动超时。'));},15000);
      const read=chunk=>{
        output=(output+chunk).slice(-4000);
        if(/listening on http:\/\/127\.0\.0\.1:\d+/.test(output)){clearTimeout(timer);ready(process_);}
      };
      process_.stdout.on('data',read);
      process_.stderr.on('data',read);
      process_.once('exit',code=>{
        clearTimeout(timer);
        if(child===process_){child=null;port=0;}
        fail(Object.assign(problem(503,'画板后台未能启动。'),{inUse:/EADDRINUSE/.test(output),code,output}));
      });
    });
  }
  async function ensure(){
    if(closed)throw problem(503,'画板后台已关闭。');
    if(child&&port)return port;
    starting??=(async()=>{
      for(const candidate of ports){
        try{child=await launch(candidate);if(closed){child.kill();child=null;throw problem(503,'画板后台已关闭。');}port=candidate;return port;}
        catch(error){if(!error.inUse)throw error;}
      }
      throw problem(503,`画板后台端口 ${ports.join('、')} 均被占用。请关闭另一份 Sea Flow Canvas 后台后重试。`);
    })().finally(()=>{starting=null;});
    return starting;
  }

  async function proxy(request,response,path){
    const target=await ensure();
    const headers=Object.fromEntries(forwarded.filter(name=>request.headers[name]).map(name=>[name,request.headers[name]]));
    await new Promise((done,fail)=>{
      const upstream=httpRequest({host:'127.0.0.1',port:target,method:request.method,path,headers},reply=>{
        const out={...reply.headers};
        for(const name of Object.keys(out))if(name.startsWith('access-control-')||name==='vary')delete out[name];
        response.writeHead(reply.statusCode??502,out);
        reply.pipe(response);
        reply.once('end',done);
        reply.once('error',fail);
      });
      upstream.once('error',()=>fail(problem(502,'画板后台没有响应，请稍后重试。')));
      request.pipe(upstream);
    });
  }

  /** 读取画板后台的一张图片（任务结果入库用）。只接受 /api/ 下的路径。 */
  async function fetchBytes(path){
    if(!/^\/api\/[A-Za-z0-9_\-/.]+(\?[A-Za-z0-9_=&%.\-]*)?$/.test(path))throw problem(422,'结果地址无效。');
    const target=await ensure();
    return new Promise((done,fail)=>{
      const upstream=httpRequest({host:'127.0.0.1',port:target,method:'GET',path},reply=>{
        const chunks=[];let size=0;
        reply.on('data',chunk=>{size+=chunk.length;if(size>15*1024*1024){reply.destroy();fail(problem(413,'结果图片超过 15 MB。'));}else chunks.push(chunk);});
        reply.on('end',()=>reply.statusCode===200?done({bytes:Buffer.concat(chunks),mime:String(reply.headers['content-type']??'').split(';')[0]}):fail(problem(502,'结果图片读取失败。')));
      });
      upstream.once('error',()=>fail(problem(502,'画板后台没有响应。')));
      upstream.end();
    });
  }

  return {
    proxy,fetchBytes,
    status:()=>({running:Boolean(child&&port),port,credentials:credentials()?'configured':'missing'}),
    async close(){
      closed=true;
      child=null;port=0;
      // 启动中的子进程也要结束，否则会让宿主进程无法退出。
      await Promise.all([...spawned].map(running=>new Promise(done=>{
        if(running.exitCode!==null||running.signalCode!==null)return done();
        running.once('exit',done);running.kill();setTimeout(done,3000);
      })));
    }
  };
}
