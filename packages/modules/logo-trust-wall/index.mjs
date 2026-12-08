// 迁入 Sea Cloud design-canvas packages/modules/logo-trust-wall/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { WfBody, WfShell, wfItems, wfMedia, wfText } from '../src/wireframe.mjs';
export function LogoTrustWall({ variant, content, resolveAsset }) {
    const heading = wfText(content, 'heading');
    const summary = wfText(content, 'summary');
    const hero = variant === 'hero-base';
    const label = variant === 'horizontal-strip';
    const layout = hero ? 'hero' : label ? 'strip' : 'matrix';
    return (_jsxs(WfShell, { className: `dc-logo-wall dc-logo-wall--${layout}`, label: heading ?? 'Logos', children: [(heading || summary) && (_jsxs("header", { className: "dc-logo-wall-heading", children: [heading && _jsx("h2", { children: heading }), (summary || hero) && _jsx(WfBody, { text: summary })] })), _jsx("ul", { className: "dc-logo-wall-marks", children: wfItems(content, 'marks').map((mark, index) => {
                    const name = wfText(mark, 'label');
                    const logo = wfMedia(mark, 'logo');
                    const url = logo ? resolveAsset(logo.asset) : undefined;
                    return (_jsx("li", { className: `dc-logo-wall-mark${url ? ' dc-logo-wall-mark--image' : ''}`, children: url ? _jsx("img", { src: url, alt: logo?.alt || name || '' }) : name }, `${index}-${name ?? ''}`));
                }) })] }));
}
