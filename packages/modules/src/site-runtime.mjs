import {createElement,Fragment,useEffect} from 'react';
import {hydrateRoot} from 'react-dom/client';
import {SiteDocument} from './site-document.mjs';
import {mountSignature} from '../signature/runtime/signature.js';

// 签名模块的交互（导航、对照弹层、计算导览、拓扑、模型服务、会议纪要、3D 画廊）迁自 design-canvas。
// 运行时会改写 SVG 与文案，必须等 React 水合提交后再挂载，否则会触发水合不一致并被 React 重建覆盖。
function Signature({node}){
  useEffect(()=>{
    const disposers=[...node.querySelectorAll('.sea-v6')].map(root=>mountSignature(root));
    document.documentElement.dataset.scRenderReady='true';
    return ()=>disposers.forEach(dispose=>dispose());
  },[node]);
  return null;
}

const node = document.querySelector('[data-labs-site]');
const source = document.getElementById('labs-site-data');
if(node && source) {
  const {project,assets} = JSON.parse(source.textContent);
  hydrateRoot(node,createElement(Fragment,null,createElement(SiteDocument,{project,assets}),createElement(Signature,{node})));
}
