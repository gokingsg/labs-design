import {execFileSync} from 'node:child_process';
import {cpSync,mkdirSync,mkdtempSync,renameSync,rmSync,writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,join,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';

if (process.platform !== 'darwin' || process.arch !== 'arm64') {
  throw new Error('当前打包配置用于 Apple 芯片 Mac。');
}
const require = createRequire(import.meta.url);
const root = fileURLToPath(new URL('../../../',import.meta.url));
const output = join(root,'dist');
const destination = join(output,'Labs Design.app');
mkdirSync(output,{recursive:true});
const temporary = mkdtempSync(join(output,'.package-'));
const app = join(temporary,'Labs Design.app');
const binary = require('electron');
const upstream = resolve(dirname(binary),'../..');
const run = (command,args) => execFileSync(command,args,{stdio:'inherit'});
const manifest = require(join(root,'package.json'));
try {
  run('/usr/bin/ditto',[upstream,app]);
  const contents = join(app,'Contents');
  const resources = join(contents,'Resources','app');
  const infoPlist = join(contents,'Info.plist');
  for (const [key,value] of Object.entries({CFBundleDisplayName:'Labs Design',CFBundleName:'Labs Design',CFBundleIdentifier:'io.insea.labs-design',
    CFBundleShortVersionString:manifest.version,CFBundleVersion:manifest.version})) {
    run('/usr/bin/plutil',['-replace',key,'-string',value,infoPlist]);
  }
  mkdirSync(join(resources,'node_modules'),{recursive:true});
  writeFileSync(join(resources,'package.json'),JSON.stringify({name:manifest.name,productName:manifest.productName,
    version:manifest.version,type:manifest.type,main:manifest.main},null,2));
  for (const directory of ['apps/desktop/src','apps/server/src','apps/renderer/dist','apps/node-canvas','packages/schema','packages/render','packages/capture','packages/modules']) {
    cpSync(join(root,directory),join(resources,directory),{recursive:true});
  }
  const playwright = dirname(require.resolve('playwright/package.json'));
  const fromPlaywright = createRequire(join(playwright,'package.json'));
  cpSync(playwright,join(resources,'node_modules','playwright'),{recursive:true});
  cpSync(dirname(fromPlaywright.resolve('playwright-core/package.json')),join(resources,'node_modules','playwright-core'),{recursive:true});
  const runtimeDependencies=['react','react-dom'];
  for (const name of runtimeDependencies) {
    cpSync(dirname(require.resolve(name+'/package.json')),join(resources,'node_modules',name),{recursive:true});
  }
  const fromReactDom=createRequire(require.resolve('react-dom/package.json'));
  cpSync(dirname(fromReactDom.resolve('scheduler/package.json')),join(resources,'node_modules','scheduler'),{recursive:true});
  run('/usr/bin/codesign',['--force','--deep','--sign','-',app]);
  run('/usr/bin/codesign',['--verify','--deep','--strict',app]);
  const previous = join(temporary,'previous.app');
  let backedUp = false;
  try {renameSync(destination,previous);backedUp=true;}catch(error){if(error.code!=='ENOENT')throw error;}
  try {renameSync(app,destination);}catch(error){if(backedUp)renameSync(previous,destination);throw error;}
  console.log(destination);
} finally {rmSync(temporary,{recursive:true,force:true});}
