import {execFile} from 'node:child_process';
import {copyFile,mkdtemp,mkdir,readdir,readFile,rename,rm,writeFile} from 'node:fs/promises';
import {dirname,join} from 'node:path';
import {promisify} from 'node:util';

export async function readCapture(directory) {
  return JSON.parse(await readFile(join(directory,'figma-import.json'),'utf8'));
}

export async function writeFigmaBundle(captureDirectory, rendererDirectory, destination) {
  const {views}=await readCapture(captureDirectory);
  const root=await mkdtemp(join(dirname(destination),'.figma-'));
  const archive=root+'.zip';
  try {
    const plugin=join(root,'figma-importer');
    await mkdir(plugin);
    const paths=['manifest.json','code.js','ui.html'];
    const production=join(rendererDirectory,'figma-importer');
    const files=await readdir(production).catch(()=>[]);
    const source=paths.every(name=>files.includes(name)) ? production : join(dirname(rendererDirectory),'public','figma-importer');
    const images=Object.keys(views).filter(size=>['pc','mobile'].includes(size)).map(size=>size+'.png');
    await Promise.all([
      copyFile(join(captureDirectory,'figma-import.json'),join(root,'figma-import.json')),
      ...images.map(name=>copyFile(join(captureDirectory,name),join(root,name))),
      ...paths.map(name=>copyFile(join(source,name),join(plugin,name))),
      writeFile(join(root,'导入说明.txt'),`1. 解压此文件。
2. 在 Figma 桌面端通过“插件 → 开发 → 从 manifest 导入插件”选择 figma-importer/manifest.json。
3. 打开目标设计文件，运行“Labs Design · 网页图层导入”，选择 figma-import.json，然后导入。
4. 检查导入报告中的字体与布局差异。导入使用文件中的素材，无需连接 Labs Design 或互联网。
`)
    ]);
    await promisify(execFile)('/usr/bin/zip',['-q','-r',archive,'figma-import.json','figma-importer','导入说明.txt',...images],{cwd:root});
    await rename(archive,destination);
  } finally {
    await Promise.all([rm(root,{recursive:true,force:true}),rm(archive,{force:true})]);
  }
}
