import {homedir} from 'node:os';
import {join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {startWorkspace} from './server.mjs';

try {
  const root = resolve(process.env.LABS_DATA_ROOT || join(homedir(),'Library','Application Support','Labs Design Browser'));
  const renderer = fileURLToPath(new URL('../../renderer/dist',import.meta.url));
  const workspace = await startWorkspace({root,renderer,webAccount:!process.send,onExpired:revision=>process.send?.({type:'expired',revision})});
  process.send?.({type:'ready',port:workspace.port});
  console.log(`Labs Design 本机服务：http://127.0.0.1:${workspace.port}`);
  process.on('message',message => {
    if (message.type === 'account') workspace.setAccount(message.state,message.snapshot);
    if (message.type === 'close') void workspace.close().finally(() => process.exit());
  });
  process.on('disconnect',()=>void workspace.close().finally(()=>process.exit()));
  process.on('SIGTERM',()=>void workspace.close().finally(()=>process.exit()));
} catch (error) {
  process.send?.({type:'error',message:error.message});
  console.error(error.message);
  process.exitCode = 1;
}
