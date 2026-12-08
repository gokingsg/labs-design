// 迁入 Sea Cloud design-canvas packages/modules/accordion/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { useId, useState } from 'react';
import { WfDiagram } from '../tab-switcher/index.mjs';
import { WfBody, WfShell, wfItems, wfMedia, wfText } from '../src/wireframe.mjs';
export function Accordion({ variant, content, resolveAsset }) {
    const id = useId();
    const items = wfItems(content, 'items');
    const [active, setActive] = useState(() => items.findIndex((item) => wfText(item, 'label') === wfText(content, 'initialItem')));
    const title = wfText(content, 'headline');
    const linked = variant === 'linked-visual';
    const icon = wfMedia(content, 'expandIcon');
    const expandIcon = icon && resolveAsset(icon.asset);
    const selected = items[active];
    return (_jsxs(WfShell, { className: `dc-accordion${linked ? ' dc-accordion-linked' : ''}`, label: title, children: [!linked && title && _jsx("h2", { children: title }), _jsx("div", { className: "dc-disclosures", children: items.map((item, index) => {
                    const expanded = index === active;
                    const panelId = `${id}-panel-${index}`;
                    return (_jsxs("div", { className: "dc-disclosure", "data-expanded": expanded, children: [_jsx("h3", { children: _jsxs("button", { type: "button", "aria-expanded": expanded, "aria-controls": panelId, onClick: () => setActive(expanded ? -1 : index), children: [wfText(item, 'label'), !expanded && (expandIcon ? _jsx("img", { src: expandIcon, alt: "" }) : _jsx("span", { "aria-hidden": "true", children: "\u2304" }))] }) }), _jsx("div", { className: "dc-disclosure-panel", id: panelId, "aria-hidden": !expanded, children: _jsx("div", { className: "dc-disclosure-content", children: _jsx(WfBody, { text: wfText(item, 'description') }) }) })] }, index));
                }) }), linked && _jsx("div", { className: "dc-accordion-visual", children: _jsx(WfDiagram, { media: selected && wfMedia(selected, 'diagram'), resolveAsset: resolveAsset }) })] }));
}
