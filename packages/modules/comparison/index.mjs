// 迁入 Sea Cloud design-canvas packages/modules/comparison/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs, Fragment as _Fragment } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { useId, useRef, useState } from 'react';
import { FlowDiagram } from '../process-timeline/diagram.mjs';
import { WfBody, WfLink, WfShell, wfItems, wfLink, wfMedia, wfText } from '../src/wireframe.mjs';
function AlternativeContent({ alternative, showTitle = true }) {
    const label = wfText(alternative, 'label');
    const criterion = wfText(alternative, 'criterion');
    const description = wfText(alternative, 'description');
    const link = wfLink(alternative, 'link');
    const details = wfItems(alternative, 'details');
    return (_jsxs(_Fragment, { children: [showTitle && _jsx("h3", { children: link ? _jsx(WfLink, { link: link, children: label }) : label }), criterion && _jsx("p", { className: "dc-comparison-criterion", children: criterion }), (description || criterion) && _jsx(WfBody, { text: description }), details.length > 0 && (_jsx("dl", { className: "dc-comparison-details", children: details.map((detail, index) => (_jsxs("div", { children: [_jsx("dt", { children: wfText(detail, 'label') }), _jsx("dd", { children: wfText(detail, 'description') })] }, index))) })), !showTitle && link && _jsx(WfLink, { link: link })] }));
}
function SwitchableComparison({ content, resolveAsset }) {
    const alternatives = wfItems(content, 'alternatives');
    const heading = wfText(content, 'heading');
    const defaultLabel = wfText(content, 'defaultAlternative');
    const first = Math.max(0, alternatives.findIndex((item) => wfText(item, 'label') === defaultLabel));
    const [choice, setChoice] = useState();
    const active = Math.min(choice ?? first, alternatives.length - 1);
    const current = alternatives[active];
    const id = useId();
    const buttons = useRef([]);
    function choose(event) {
        let selected;
        switch (event.key) {
            case 'ArrowLeft':
                selected = (active + alternatives.length - 1) % alternatives.length;
                break;
            case 'ArrowRight':
                selected = (active + 1) % alternatives.length;
                break;
            case 'Home':
                selected = 0;
                break;
            case 'End':
                selected = alternatives.length - 1;
                break;
            default: return;
        }
        event.preventDefault();
        setChoice(selected);
        buttons.current[selected]?.focus();
    }
    return (_jsxs(WfShell, { className: "dc-comparison dc-comparison--switchable", label: heading, children: [_jsx("div", { role: "tablist", "aria-label": heading ?? 'Alternatives', className: "dc-comparison-tabs", children: alternatives.map((alternative, index) => (_jsx("button", { id: `${id}-tab-${index}`, type: "button", role: "tab", ref: (node) => { buttons.current[index] = node; }, className: "dc-comparison-tab", "aria-controls": `${id}-panel`, "aria-selected": active === index, tabIndex: active === index ? 0 : -1, onClick: () => setChoice(index), onKeyDown: choose, children: wfText(alternative, 'label') }, index))) }), current && (_jsxs("div", { id: `${id}-panel`, role: "tabpanel", tabIndex: 0, "aria-labelledby": `${id}-tab-${active}`, className: "dc-comparison-active", children: [_jsx(FlowDiagram, { media: wfMedia(current, 'diagram'), resolveAsset: resolveAsset }), _jsx("div", { className: "dc-comparison-active-copy", children: _jsx(AlternativeContent, { alternative: current, showTitle: false }) })] })), _jsx(WfLink, { link: wfLink(content, 'action') })] }));
}
export function Comparison(props) {
    if (props.variant === 'switchable-detail')
        return _jsx(SwitchableComparison, { ...props });
    const { content } = props;
    const heading = wfText(content, 'heading');
    const alternatives = wfItems(content, 'alternatives');
    const detail = alternatives.some((alternative) => wfItems(alternative, 'details').length > 0);
    return (_jsxs(WfShell, { className: `dc-comparison${detail ? ' dc-comparison--detailed' : ''}`, label: heading, children: [_jsxs("header", { className: "dc-comparison-heading", children: [_jsx("h2", { children: heading }), _jsx(WfBody, { text: wfText(content, 'summary') })] }), _jsx("ul", { className: "dc-comparison-list", children: alternatives.map((alternative, index) => (_jsx("li", { className: "dc-comparison-panel", children: _jsx(AlternativeContent, { alternative: alternative }) }, index))) }), _jsx(WfLink, { link: wfLink(content, 'action') })] }));
}
