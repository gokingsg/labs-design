// 迁入 Sea Cloud design-canvas packages/modules/cta/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { WfBody, WfLink, WfShell, wfLink, wfText } from '../src/wireframe.mjs';
export function Cta({ variant, content }) {
    const headline = wfText(content, 'headline');
    return (_jsxs(WfShell, { className: `dc-cta dc-cta--${variant}`, children: [_jsxs("div", { className: "dc-cta__prompt", children: [headline && _jsx("h2", { children: headline }), _jsx(WfBody, { text: wfText(content, 'body') })] }), _jsxs("div", { className: "dc-cta__actions", children: [_jsx(WfLink, { button: true, link: wfLink(content, 'action') }), _jsx(WfLink, { className: "dc-cta__secondary", link: wfLink(content, 'secondary') })] })] }));
}
