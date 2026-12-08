// 迁入 Sea Cloud design-canvas packages/modules/promo-banner/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { WfBody, WfLink, WfShell, wfLink, wfText } from '../src/wireframe.mjs';
export function PromoBanner({ variant, content }) {
    const headline = wfText(content, 'headline');
    const centered = variant === 'centered-announcement';
    return (_jsxs(WfShell, { as: "aside", label: headline, className: `dc-promo-banner${centered ? ' dc-promo-banner--centered' : ''}`, children: [_jsxs("div", { className: "dc-promo-banner__message", children: [headline && _jsx("h2", { children: headline }), _jsx(WfBody, { text: wfText(content, 'body') })] }), _jsx(WfLink, { button: !centered, link: wfLink(content, 'action'), className: "dc-promo-banner__action" })] }));
}
