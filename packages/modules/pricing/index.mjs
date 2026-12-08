// 迁入 Sea Cloud design-canvas packages/modules/pricing/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { useState } from 'react';
import { WfBody, WfLink, WfShell, wfItems, wfLink, wfText } from '../src/wireframe.mjs';
export function Pricing({ variant, content }) {
    const heading = wfText(content, 'heading');
    const summary = wfText(content, 'summary');
    const rates = variant === 'usage-table';
    const periods = wfItems(content, 'periods').map((entry) => wfText(entry, 'label'));
    const [selected, setSelected] = useState();
    const period = selected && periods.includes(selected) ? selected : periods[0];
    const entries = wfItems(content, 'plans');
    const plans = rates && period
        ? entries.filter((plan) => !wfText(plan, 'period') || wfText(plan, 'period') === period)
        : entries;
    return (_jsxs(WfShell, { className: `dc-pricing${rates ? ' dc-pricing--rates' : ''}`, label: heading, children: [_jsxs("header", { className: "dc-pricing-heading", children: [_jsx("h2", { children: heading }), summary && _jsx(WfBody, { text: summary }), rates && periods.length > 0 && (_jsx("div", { role: "group", "aria-label": "Billing periods", className: "dc-pricing-periods", children: periods.map((item, index) => (_jsx("button", { type: "button", "aria-pressed": period === item, onClick: () => setSelected(item), children: item }, index))) }))] }), rates ? (_jsx("table", { className: "dc-pricing-rates", "aria-label": heading, children: _jsx("tbody", { children: plans.map((plan, index) => (_jsxs("tr", { children: [_jsx("th", { scope: "row", children: wfText(plan, 'name') }), _jsx("td", { children: wfText(plan, 'price') }), _jsx("td", { children: wfText(plan, 'unit') })] }, index))) }) })) : (_jsx("ul", { className: "dc-pricing-list", children: plans.map((plan, index) => {
                    const link = wfLink(plan, 'action');
                    const description = wfText(plan, 'description');
                    return (_jsxs("li", { className: "dc-pricing-plan", children: [_jsx("h3", { children: wfText(plan, 'name') }), _jsx("div", { className: "dc-pricing-price", children: wfText(plan, 'price') }), _jsx(WfBody, { text: description, className: "dc-pricing-lines" }), link ? _jsx(WfLink, { link: link }) : !description && _jsx("span", { className: "dc-pricing-label-line", "aria-hidden": "true" })] }, index));
                }) }))] }));
}
