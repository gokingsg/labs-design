import React from 'react';
import { createRoot } from 'react-dom/client';
import AppWithProvider from './App.jsx';
import Studio from './Studio.jsx';
import {useLang} from './i18n.js';
if (!location.hash) history.replaceState(null, '', '#canvas');
function Shell(){
 const lang=useLang();
 const [canvas,setCanvas]=React.useState(location.hash==='#canvas');
 const [seen,setSeen]=React.useState(location.hash==='#canvas');
 React.useEffect(()=>{const change=()=>{const c=location.hash==='#canvas';setCanvas(c);if(c)setSeen(true);};window.addEventListener('hashchange',change);return()=>window.removeEventListener('hashchange',change);},[]);
 React.useEffect(()=>{document.documentElement.lang=lang==='zh'?'zh-CN':'en';document.title=lang==='zh'?'Sea Flow Canvas · 无限画布节点编辑器':'Sea Flow Canvas · Infinite Workflow Canvas';},[lang]);
 return <><div hidden={canvas}><Studio active={!canvas}/></div><div hidden={!canvas}>{seen&&<AppWithProvider/>}</div></>;
}
import './styles.css';

createRoot(document.getElementById('root')).render(
  <React.StrictMode>
    <Shell />
  </React.StrictMode>
);
