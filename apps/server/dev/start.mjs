import {homedir} from 'node:os';
import {join,resolve} from 'node:path';
import {startWorkspace} from '../src/server.mjs';

process.env.LABS_DEVELOPMENT = '1';
const root=resolve(process.env.LABS_DATA_ROOT || join(homedir(),'Library','Application Support','Labs Design Development'));
const workspace=await startWorkspace({root,renderer:resolve('apps/renderer/dist')});
process.env.LABS_DEV_SERVICE_PORT=String(workspace.port);
const {createServer}=await import('vite');
let server;
try {
  server=await createServer();
  await server.listen();
  server.printUrls();
} catch (error) {
  await server?.close();
  await workspace.close();
  throw error;
}
async function close(){
  await Promise.all([server.close(),workspace.close()]);
  process.exit();
}
process.once('SIGINT',()=>void close());
process.once('SIGTERM',()=>void close());
