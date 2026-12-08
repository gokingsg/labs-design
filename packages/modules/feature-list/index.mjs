// 迁入 Sea Cloud design-canvas packages/modules/feature-list/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { WfBody, WfLink, WfShell, wfItems, wfLink, wfText } from '../src/wireframe.mjs';
function Rows({ items }) {
    return (_jsx("ul", { className: "dc-feature-list__items", children: items.map((item, index) => {
            const link = wfLink(item, 'link');
            const title = wfText(item, 'heading');
            const detail = wfText(item, 'body');
            return (_jsxs("li", { className: "dc-feature-list__item", children: [_jsx("span", { className: "dc-feature-list__marker", "aria-hidden": "true" }), _jsxs("div", { children: [link ? _jsx(WfLink, { link: link, children: title }) : _jsx("p", { children: title }), detail && _jsx("p", { className: "dc-feature-list__detail", children: detail })] })] }, index));
        }) }));
}
export function FeatureList({ variant, content }) {
    const items = wfItems(content, 'items');
    if (variant === 'linked-columns') {
        const midpoint = Math.ceil(items.length / 2);
        return (_jsxs(WfShell, { className: "dc-feature-list dc-feature-list--columns", label: wfText(content, 'headline'), children: [_jsx(Rows, { items: items.slice(0, midpoint) }), _jsx(Rows, { items: items.slice(midpoint) })] }));
    }
    const body = wfText(content, 'body');
    return (_jsxs(WfShell, { className: "dc-feature-list", children: [_jsxs("div", { className: "dc-feature-list__statement", children: [_jsx("h2", { children: wfText(content, 'headline') }), _jsx(WfBody, { text: body }), _jsx(WfLink, { link: wfLink(content, 'action') })] }), _jsx(Rows, { items: items })] }));
}
