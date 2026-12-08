import {defineConfig} from 'vite';
import {fileURLToPath} from 'node:url';

const page = path => fileURLToPath(new URL(path, import.meta.url));

export default defineConfig({
  root: 'apps/renderer',
  // 源项目画板是 .jsx，按 React 自动运行时编译。
  esbuild: {jsx: 'automatic'},
  build: {
    outDir: 'dist',
    rollupOptions: {
      input: {main: page('./apps/renderer/index.html'), 'node-canvas': page('./apps/renderer/node-canvas.html')},
      // motion、lucide、React Flow 的 "use client" 指令在浏览器打包中无意义，不再逐条告警。
      onwarn(warning, warn) { if (warning.code !== 'MODULE_LEVEL_DIRECTIVE') warn(warning); }
    }
  },
  server: {
    host:'127.0.0.1', port:5173, strictPort:true,
    fs: {allow: [page('./')]},
    proxy: Object.fromEntries(['/api', '/preview', '/media', '/download', '/node-canvas/api'].map(route => [
      route, {target: 'http://127.0.0.1:'+(process.env.LABS_DEV_SERVICE_PORT || '4600'), headers: {'X-Labs-Development': '1'}}
    ]))
  }
});
