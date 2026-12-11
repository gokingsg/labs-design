import { createRequire } from 'node:module';
import { mkdir, readFile, realpath, writeFile } from 'node:fs/promises';
import { homedir } from 'node:os';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

export const sites = {
  example: 'https://example.com',
  wikipedia: 'https://www.wikipedia.org',
  mdn: 'https://developer.mozilla.org/zh-CN/',
  github: 'https://github.com',
  apple: 'https://www.apple.com.cn',
};
const tmp = fileURLToPath(new URL('../../.build/cp8-tmp/', import.meta.url));
export function runPath(name) {
  if (!/^[a-zA-Z0-9_-]{1,60}$/.test(name || '')) throw new Error('对拍名称无效。');
  return join(tmp, name);
}

async function capture(name) {
  if (process.env.LABS_CP8_LIVE !== '1') throw new Error('未启用 CP8 真实站点对拍。');
  const output = join(runPath(name), 'source');
  await mkdir(runPath(name), { recursive: true });
  await mkdir(output);
  if (await realpath(output) !== resolve(output)) throw new Error('对拍目录不能通过软链接重定向。');
  const profileTmp = join(output, 'tmp');
  await mkdir(profileTmp);
  process.env.TMPDIR = profileTmp;
  process.env.CHROME_HEADLESS = '1'; // 避免向桌面显示崩溃对话框。
  process.chdir(output);
  const source = join(homedir(), 'Codex/web-to-figma');
  const bin = join(source, 'build/chromium', process.arch);
  const {relativePath, buildId} = JSON.parse(await readFile(join(bin, 'executable.json'), 'utf8'));
  process.env.PUPPETEER_EXECUTABLE_PATH = join(bin, relativePath);
  const Screenshotter = createRequire(import.meta.url)(join(source, 'src/snapshot/screenshotter.js'));
  // 不调用静态服务器或多路由发现。使用源项目相同捕获管线，移动视口传 Labs 契约尺寸以控制变量。
  const sizes = [{name:'pc',width:1440,height:900}, {name:'mobile',width:375,height:812}];
  const stop = () => { void Screenshotter.closeBrowser(); };
  process.once('SIGTERM', stop);
  process.once('SIGINT', stop);
  try {
    const browser = await Screenshotter.getBrowser();
    await writeFile(join(output, 'browser.json'), JSON.stringify({ buildId, sizes, browser: await browser.version() }, null, 2));
    for (const [site, url] of Object.entries(sites)) {
      const project = join(output, site);
      const shooter = new Screenshotter(project);
      const result = { url, views: {}, failures: {} };
      for (const size of sizes) {
        try {
          await shooter._captureSize(browser, url, 'cp8test', size, '/', {
            externalAssets: true, onProgress: text => console.log(site, size.name, text),
          });
          const {fullPath} = shooter.getDOMPath('cp8test', size.name);
          result.views[size.name] = { dom: JSON.parse(await readFile(fullPath, 'utf8')) };
        } catch (error) {
          console.error(site, size.name, error.message);
          result.failures[size.name] = error.message;
          process.exitCode = 1;
        }
      }
      await writeFile(join(project, 'views.json'), JSON.stringify(result));
    }
  } finally {
    await Screenshotter.closeBrowser();
  }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) await capture(process.argv[2]);
