import { uiError } from '../messages.js';
import { tr, useLang } from '../i18n.js';
import {useState} from 'react';
import {createPortal} from 'react-dom';
import {ALPHA_API} from '../flow/alphaClient.js';
export default function PresentationPreview({file}){
 useLang();
 const [html,setHtml]=useState(null),[busy,setBusy]=useState(false),[error,setError]=useState('');
 async function open(){setBusy(true);setError('');try{
  if(!/^\/api\/presentation\/files\/[A-Za-z0-9_-]+\?projectId=4076$/.test(file.url))throw Error(tr("The file URL is invalid.", "文件地址无效。"));
  const r=await fetch(ALPHA_API+file.url);if(!r.ok)throw Error(tr("The preview file is unavailable. Generate it again.", "预览文件已不可用，请重新生成。"));
  const text=await r.text();if(text.length>10*1024*1024)throw Error(tr("The file is too large to preview. Download it to open it.", "文件过大，请下载后查看。"));
  // Agent CSS/content is composed with the versioned neutral structure runtime.
  // Run its UI in a unique-origin sandbox: no same-origin, network, forms or popups.
  setHtml('<meta http-equiv="Content-Security-Policy" content="default-src \'none\'; img-src data: blob:; style-src \'unsafe-inline\'; font-src data:; script-src \'unsafe-inline\'; connect-src \'none\'; form-action \'none\';">'+text);
 }catch(e){setError(e.message);}finally{setBusy(false);}}
 return <><button className="btn" disabled={busy} onClick={open}>{busy?tr("Loading preview…", "读取预览…"):tr("Preview full deck", "预览整套幻灯片")}</button>{error&&<small role="alert" title={error}>{uiError(error)}</small>}{html!==null&&createPortal(<div className="presentation-overlay" role="dialog" aria-modal="true" aria-label={tr("Full deck preview", "整套幻灯片预览")}><header><strong>{file.name}</strong><small>{tr("Agent design preview · isolated · offline", "Agent 设计预览 · 隔离运行 · 禁止联网")}</small><button autoFocus className="btn" onClick={()=>setHtml(null)}>{tr("Close preview", "关闭预览")}</button></header><iframe title={tr("Isolated preview of the generated deck", "生成演示的安全静态预览")} sandbox="allow-scripts" srcDoc={html}/></div>,document.body)}</>;
}
