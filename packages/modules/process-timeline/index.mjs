// 迁入 Sea Cloud design-canvas packages/modules/process-timeline/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { WfBody, WfShell, wfItems, wfMedia, wfText } from '../src/wireframe.mjs';
import { FlowDiagram } from './diagram.mjs';
export function ProcessTimeline({ variant, content, resolveAsset }) {
    const heading = wfText(content, 'heading');
    const summary = wfText(content, 'summary');
    const diagram = variant === 'diagram-and-stages';
    return (_jsxs(WfShell, { className: `dc-process${diagram ? ' dc-process--diagram' : ''}`, label: heading, children: [diagram ? (_jsx("div", { className: "dc-process-flow", children: _jsx(FlowDiagram, { media: wfMedia(content, 'diagram'), resolveAsset: resolveAsset }) })) : (_jsxs("header", { className: "dc-process-heading", children: [_jsx("h2", { children: heading }), summary && _jsx(WfBody, { text: summary })] })), _jsx("ol", { className: "dc-process-steps", children: wfItems(content, 'steps').map((step, index) => {
                    const title = wfText(step, 'title');
                    const description = wfText(step, 'description');
                    const label = wfText(step, 'label');
                    return (_jsxs("li", { className: "dc-process-step", children: [_jsx("span", { className: "dc-process-marker", "aria-hidden": "true", children: label }), _jsxs("div", { className: "dc-process-step-copy", children: [_jsx("h3", { children: title }), (description || !diagram) && _jsx(WfBody, { text: description, className: "dc-process-lines" })] })] }, `${index}-${title ?? ''}`));
                }) })] }));
}
