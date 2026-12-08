// 迁入 Sea Cloud design-canvas packages/modules/benchmark-chart/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
import { WfLink, WfShell, wfItems, wfLink, wfText } from '../src/wireframe.mjs';
function seriesValue(value) {
    const number = Number(value);
    return Number.isFinite(number) && number >= 0 ? number : undefined;
}
export function BenchmarkChart({ content }) {
    const heading = wfText(content, 'heading');
    const unit = wfText(content, 'unit');
    const source = wfText(content, 'source');
    const sourceLink = wfLink(content, 'sourceLink');
    const series = wfItems(content, 'series').map((item) => ({
        label: wfText(item, 'label'),
        value: seriesValue(wfText(item, 'value')),
        tone: wfText(item, 'tone'),
    }));
    const maximum = Math.max(1, ...series.map(({ value }) => value ?? 0));
    return (_jsx(WfShell, { className: "dc-benchmark", label: heading, children: _jsxs("figure", { className: "dc-benchmark-figure", children: [_jsxs("figcaption", { className: "dc-benchmark-caption", children: [_jsx("h2", { children: heading }), unit && _jsx("p", { children: unit })] }), _jsx("ul", { className: "dc-benchmark-list", children: series.map(({ label, value, tone }, index) => {
                        const accessibleValue = [value, unit].filter((part) => part !== undefined).join(' ');
                        return (_jsxs("li", { className: "dc-benchmark-series", children: [_jsx("span", { children: label }), value !== undefined && _jsx("span", { className: `dc-benchmark-bar${tone === 'muted' ? ' dc-benchmark-bar--muted' : ''}`, style: { '--dc-series-fraction': value / maximum }, role: "img", "aria-label": accessibleValue, title: accessibleValue })] }, `${index}-${label ?? ''}`));
                    }) }), sourceLink ? _jsx(WfLink, { link: sourceLink }) : source && _jsx("p", { children: source })] }) }));
}
