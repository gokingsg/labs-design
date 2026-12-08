import {randomUUID} from 'node:crypto';
import {existsSync, mkdirSync, readFileSync, renameSync, rmSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';

export const uid = () => randomUUID();
export const now = () => new Date().toISOString();
export const problem = (status, message) => Object.assign(new Error(message), {status});

export function openStore(root) {
  mkdirSync(root, {recursive: true, mode: 0o700});
  const path = join(root, 'workspace.json');
  const initial = {
    projects: [{id: uid(), name: '设计开放日', brief: '', notes: '', style: 'editorial', sections: [], websiteVersion: 0,
      website: null, updatedAt: now(), mock: true}],
    graphs: {},
    studio: [], jobs: [], events: [], assets: [], captures: [], notices: [], exports: [], favoriteStyles: [],
    settings: {alphaProject: '', browserPath: ''}
  };
  let current = existsSync(path) ? JSON.parse(readFileSync(path, 'utf8')) : initial;

  function update(change) {
    const next = structuredClone(current);
    const result = change(next);
    const temp = join(root, `.workspace-${uid()}`);
    try {
      writeFileSync(temp, JSON.stringify(next, null, 2), {flag:'wx', mode:0o600, flush:true});
      renameSync(temp, path);
    } finally {
      rmSync(temp, {force:true});
    }
    current = next;
    return result;
  }

  if (!existsSync(path) || current.jobs.some(job => job.status === 'running')) {
    update(state => {
      for (const job of state.jobs.filter(item => item.status === 'running')) {
        job.status = 'interrupted';
        job.error = '上次运行中断。请核对 Alpha 任务状态后手动重新运行。';
      }
    });
  }
  return {read: () => current, update};
}
