import {build} from 'vite';
import {fileURLToPath} from 'node:url';

const outDir=fileURLToPath(new URL('../../apps/renderer/dist',import.meta.url));
const runtime=(entry,name,fileName)=>build({
  configFile:false,logLevel:'warn',
  build:{
    outDir,emptyOutDir:false,copyPublicDir:false,
    lib:{entry:fileURLToPath(new URL(entry,import.meta.url)),name,formats:['iife'],fileName:()=>fileName}
  },
  define:{'process.env.NODE_ENV':JSON.stringify('production')}
});

await runtime('./src/site-runtime.mjs','LabsSite','site-runtime.js');
// 3D 画廊运行时按需加载，不进入主运行时。three@0.180.0 只打进这一份文件。
await runtime('./signature/runtime/inside/live.js','SeaCloudInsideRuntime','site-inside.js');
