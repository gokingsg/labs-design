// 迁入 Sea Cloud design-canvas packages/modules/data-metrics/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { WfBody, WfShell, wfItems, wfText } from '../src/wireframe.mjs';
export function DataMetrics({ variant, content }) {
    const heading = wfText(content, 'heading');
    const summary = wfText(content, 'summary');
    const dials = variant === 'dial-panels';
    return (_jsxs(WfShell, { className: `dc-data-metrics${dials ? ' dc-data-metrics--dial' : ''}`, label: heading, children: [_jsxs("header", { className: "dc-data-metrics-heading", children: [_jsx("h2", { children: heading }), summary && _jsx(WfBody, { text: summary })] }), _jsx("ul", { className: "dc-data-metrics-list", children: wfItems(content, 'metrics').map((metric, index) => {
                    const label = wfText(metric, 'label');
                    const description = wfText(metric, 'description');
                    return (_jsxs("li", { className: "dc-data-metric", children: [_jsx("strong", { className: "dc-data-metric-value", children: wfText(metric, 'value') }), _jsx("span", { className: "dc-data-metric-label", children: label }), description && _jsx(WfBody, { text: description })] }, `${index}-${label ?? ''}`));
                }) })] }));
}
