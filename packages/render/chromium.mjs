import {existsSync} from 'node:fs';
import {chromium} from 'playwright';

export async function openChromium(executablePath) {
  if (executablePath) return chromium.launch({executablePath});
  try { return await chromium.launch(); }
  catch (error) {
    const chrome = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
    if (process.platform !== 'darwin' || !existsSync(chrome)) throw error;
    return chromium.launch({executablePath:chrome});
  }
}
