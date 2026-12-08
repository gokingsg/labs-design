import {useEffect,useState} from 'react';
import {ALPHA_API} from '../flow/alphaClient.js';
import {selectedProject} from '../flow/projectSelection.js';
import {tr,useLang} from '../i18n.js';

const roles = {
  generate:['Key visual generation','主视觉生成'],
  refine:['Image refinement and final enhancement','图像精修与终稿强化'],
  creative:['Prompt refinement','提示词优化'],
  illustration:['Character references','人物参考'],
  style:['Illustration styles','插画风格'],
  fusion:['Foreground and background blend','前景背景融合'],
  rationale:['Design rationale','设计说明'],
  separation:['Foreground and background separation','前景背景分离'],
  vectorize:['PNG to SVG','PNG 转 SVG'],
  slideStyle:['PPT style exploration','PPT 样式探索'],
  slideStyleAuto:['PPT self-defined styles','PPT 风格自拟'],
  deck:['Full PPT deck','整套 PPT 生成']
};

const statusCopy = {
  saved:['Configuration saved. Quit and reopen Sea Flow Canvas when you are ready to apply it.','配置已保存。准备好后退出并重新打开 Sea Flow Canvas，即可启用。'],
  invalidConfiguration:['No valid Alpha credentials were found. Use the template and enter the credentials for the listed workflows.','未找到有效的 Alpha 凭据。请使用模板填入对应工作流的凭据。'],
  encryptionUnavailable:['macOS secure storage is unavailable. Unlock your keychain and try again.','macOS 安全存储当前不可用。请解锁钥匙串后重试。'],
  saveFailed:['Could not save the configuration. Try again.','无法保存配置，请重试。'],
  templateSaved:['Template saved. It contains only workflow IDs and empty credential fields.','模板已保存，仅含工作流 ID 和空白凭据字段。'],
  busy:['A configuration import is already open.','配置导入窗口已打开。']
};
const connectionCopy = {
  accepted:['API credential accepted','API 凭据已通过验证'],
  accountAccepted:['Alpha account authorized','Alpha 账号已获授权'],
  accountDenied:['Account access denied','账号未获授权'],
  webAppDisabled:['Account access disabled','未开放账号访问'],
  noPublishedVersion:['No published version','没有已发布版本'],
  accountExpired:['Sign in again','请重新登录'],
  denied:['Credential rejected','凭据未通过验证'],
  missing:['Credential missing','缺少凭据'],
  unmapped:['Workflow unavailable','尚未接入工作流'],
  unreachable:['Could not verify','暂时无法验证']
};

const accountIssues = {
  timeout:['Sign-in timed out. Try again.','登录超时，请重试。'],
  expired:['Your Alpha session expired. Sign in again.','Alpha 登录已过期，请重新登录。'],
  unavailable:['Could not sign in to Alpha. Check your connection and try again.','无法登录 Alpha，请检查网络后重试。'],
  restoreFailed:['Your saved sign-in could not be restored. Sign in again.','无法恢复已保存的登录状态，请重新登录。'],
  clearFailed:['Could not remove the saved session. Try signing out again.','无法移除已保存的会话，请重试退出登录。'],
  sessionOnly:['Signed in for this launch. macOS secure storage could not save your session.','本次登录已生效。macOS 安全存储未能保存会话。']
};

export default function AlphaAccessDialog({projects,account,onClose}) {
  useLang();
  const [project,setProject] = useState(selectedProject);
  const [working,setWorking] = useState(false);
  const [notice,setNotice] = useState('');
  const [result,setResult] = useState(null);
  const [accountFailed,setAccountFailed] = useState(false);
  const accountStatus = account?.status;
  const accountIssue = account?.issue || (accountFailed ? 'unavailable' : null);
  const signedIn = accountStatus === 'signedIn';
  const waiting = accountStatus === 'waiting';
  useEffect(() => { setResult(null); }, [accountStatus]);

  async function accountAction(action) {
    setAccountFailed(false);
    try { await window.seaAlphaAccess[action](); }
    catch { setAccountFailed(true); }
  }

  useEffect(() => {
    const close = event => {
      if (event.key === 'Escape') onClose();
    };
    window.addEventListener('keydown', close);
    return () => window.removeEventListener('keydown', close);
  }, [onClose]);

  async function check() {
    setWorking(true);
    setResult(null);
    try {
      const response = await fetch(ALPHA_API+'/api/alpha-access/status', {
        headers:{'X-Sea-Project':project}, signal:AbortSignal.timeout(16000)
      });
      const data = await response.json();
      if (!response.ok || !Array.isArray(data.items)) throw new Error();
      setResult(data.items);
    } catch {
      setResult([]);
    } finally {
      setWorking(false);
    }
  }

  async function configuration(action) {
    setWorking(true);
    setNotice('');
    try {
      const result = await window.seaAlphaAccess[action]();
      setNotice(result.status);
    } catch {
      setNotice('saveFailed');
    } finally {
      setWorking(false);
    }
  }

  return (
    <div className="dialog-backdrop">
      <section className="dialog alpha-access" role="dialog" aria-modal="true" aria-label={tr('Alpha Access','Alpha 接入')}>
        <header><h2>{tr('Alpha Access','Alpha 接入')}</h2>
          <button autoFocus className="btn" onClick={onClose}>{tr('Close','关闭')}</button>
        </header>
        <div className="alpha-account">
          {signedIn ? <p>{tr('Signed in as','已登录账号')} <strong>{account.profile.name}</strong></p>
            : <p>{waiting ? tr('Finish signing in in your browser.','请在浏览器中完成登录。')
              : accountStatus === 'restoring' || !accountStatus ? tr('Checking saved sign-in…','正在检查已保存的登录…')
              : accountStatus === 'signingOut' ? tr('Signing out…','正在退出登录…')
              : tr('Sign in with your Alpha account to use workflows shared with you.','使用 Alpha 账号登录，即可运行已向你开放的工作流。')}</p>}
          <div className="alpha-access-actions">
            {waiting && <button className="btn" onClick={()=>accountAction('cancelLogin')}>{tr('Cancel sign-in','取消登录')}</button>}
            {(signedIn || accountIssue === 'clearFailed') && <button className="btn" onClick={()=>accountAction('logout')}>{tr('Sign out','退出登录')}</button>}
            {accountStatus === 'signedOut' && <button className="btn primary" onClick={()=>accountAction('login')}>{tr('Sign in to Alpha','登录 Alpha')}</button>}
          </div>
          {accountIssues[accountIssue] && <p role="status">{tr(...accountIssues[accountIssue])}</p>}
        </div>
        <details className="alpha-access-fallback">
          <summary>{tr('Use an API access file','使用 API 接入文件')}</summary>
          <p>{tr('Import an authorized file for workflows that require API credentials.','对于需要 API 凭据的工作流，可导入已授权的接入文件。')}</p>
          <div className="alpha-access-actions">
            <button className="btn" disabled={working} onClick={()=>configuration('importConfiguration')}>{tr('Import access file','导入接入文件')}</button>
            <button className="btn" disabled={working} onClick={()=>configuration('saveTemplate')}>{tr('Save template','保存模板')}</button>
          </div>
        </details>
        {statusCopy[notice] && <p role="status">{tr(...statusCopy[notice])}</p>}
        <div className="alpha-access-actions">
          <label>{tr('Alpha project','Alpha 项目')} <select value={project} disabled={working} onChange={event=>{setProject(event.target.value);setResult(null);}}>
            {projects.length ? projects.map(item=><option key={item.id} value={item.id}>{item.name} · {item.id}</option>) : <option>{project}</option>}
          </select></label>
          <button className="btn" disabled={working || waiting} onClick={check}>{working ? tr('Please wait…','请稍候…') : tr('Check connection','检查连接')}</button>
        </div>
        {result?.length === 0 && <p role="alert">{tr('The connection check is unavailable. Reopen the app and try again.','暂时无法检查连接。请重新打开应用后重试。')}</p>}
        {!!result?.length && <>
          <p className="muted">{tr('Checks the active authorization for each workflow without starting a run.','检查各工作流当前的授权状态，无需启动运行。')}</p>
          <ul className="alpha-access-results">
            {result.map(item=><li key={item.role}>
              <span>{tr(...(roles[item.role] || [item.role,item.role]))}</span>
              {item.workflowId && <a href={'https://ai.insea.io/'+(item.status==='accountAccepted'?'app/workflows/':'workflows/')+encodeURIComponent(item.workflowId)+(item.status==='accountAccepted'?'':'#tab=api-access')} target="_blank" rel="noreferrer">{item.workflowId}</a>}
              <span className={'access-result '+item.status}>{tr(...(connectionCopy[item.status]||connectionCopy.unreachable))}</span>
            </li>)}
          </ul>
        </>}
      </section>
    </div>
  );
}
