/* Labs Design 入口：与源项目 main.jsx 相同的挂载方式——#canvas 为画板，其余为简单页面（Studio）。
 * 只多做一件事：Labs 界面默认中文，用户在画板里切换语言后按其选择记忆。 */
import React from 'react';
import {createRoot} from 'react-dom/client';
import AppWithProvider from './App.jsx';
import Studio from './Studio.jsx';
import {useLang,setLang} from './i18n.js';
import './styles.css';
import './labs-embed.css';
import './labs-theme.css';

try { if (!localStorage.getItem('sea-flow-lang')) setLang('zh'); } catch { /* 无存储时沿用默认 */ }
if (!location.hash) history.replaceState(null, '', '#canvas');

function Shell(){
  const lang=useLang();
  const [canvas,setCanvas]=React.useState(location.hash==='#canvas');
  const [seen,setSeen]=React.useState(location.hash==='#canvas');
  React.useEffect(()=>{const change=()=>{const c=location.hash==='#canvas';setCanvas(c);if(c)setSeen(true);};window.addEventListener('hashchange',change);return()=>window.removeEventListener('hashchange',change);},[]);
  React.useEffect(()=>{document.documentElement.lang=lang==='zh'?'zh-CN':'en';},[lang]);
  return <><div hidden={canvas}><Studio active={!canvas}/></div><div hidden={!canvas}>{seen&&<AppWithProvider/>}</div></>;
}

createRoot(document.getElementById('root')).render(<React.StrictMode><Shell/></React.StrictMode>);
