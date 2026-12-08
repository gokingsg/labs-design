// 迁入 Sea Cloud design-canvas packages/modules/tab-switcher/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs, Fragment as _Fragment } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { useId, useRef, useState } from 'react';
import { WfBody, WfMedia, WfShell, wfItems, wfMedia, wfText } from '../src/wireframe.mjs';
export function WfTextBlock({ text }) {
    if (text)
        return _jsx(WfBody, { text: text });
    return (_jsxs("div", { className: "dc-text-block", "aria-hidden": "true", children: [_jsx("span", { className: "dc-text-block-lead" }), _jsx(WfBody, { className: "dc-text-block-first" }), _jsx(WfBody, { className: "dc-text-block-second" })] }));
}
export function WfDiagram({ media, resolveAsset }) {
    const url = media && resolveAsset(media.asset);
    return url ? (_jsx("img", { className: "dc-diagram dc-diagram-image", src: url, alt: media.alt })) : (_jsxs("div", { className: "dc-diagram", "aria-hidden": "true", children: [_jsx("span", { className: "dc-diagram-node" }), _jsx("span", { className: "dc-diagram-connector" }), _jsx("span", { className: "dc-diagram-node-center" }), _jsx("span", { className: "dc-diagram-connector" }), _jsx("span", { className: "dc-diagram-node" })] }));
}
export function WfTabs({ items, vertical, label, renderPanel }) {
    const id = useId();
    const tabs = useRef([]);
    const [selected, setSelected] = useState(0);
    const active = Math.min(selected, items.length - 1);
    const item = items[active];
    if (!item)
        return null;
    function onKey(event) {
        const previousKey = vertical ? 'ArrowUp' : 'ArrowLeft';
        const nextKey = vertical ? 'ArrowDown' : 'ArrowRight';
        let next;
        switch (event.key) {
            case previousKey:
                next = (active + items.length - 1) % items.length;
                break;
            case nextKey:
                next = (active + 1) % items.length;
                break;
            case 'Home':
                next = 0;
                break;
            case 'End':
                next = items.length - 1;
                break;
            default: return;
        }
        event.preventDefault();
        setSelected(next);
        tabs.current[next]?.focus();
    }
    return (_jsxs(_Fragment, { children: [_jsx("div", { className: "dc-tabs-list", role: "tablist", "aria-label": label, "aria-orientation": vertical ? 'vertical' : 'horizontal', children: items.map((entry, index) => (_jsx("button", { ref: (element) => { tabs.current[index] = element; }, type: "button", id: `${id}-${index}`, role: "tab", "aria-selected": index === active, "aria-controls": `${id}-panel`, tabIndex: index === active ? 0 : -1, onKeyDown: onKey, onClick: () => setSelected(index), children: wfText(entry, 'label') }, index))) }), _jsx("div", { className: "dc-tabs-panel", role: "tabpanel", id: `${id}-panel`, "aria-labelledby": `${id}-${active}`, tabIndex: 0, children: renderPanel(item) })] }));
}
export function TabSwitcher({ variant, content, resolveAsset }) {
    const vertical = variant === 'side-tabs';
    const title = wfText(content, 'headline');
    return (_jsx(WfShell, { className: `dc-tab-switcher${vertical ? ' dc-tab-switcher-side' : ''}`, label: title, children: _jsx(WfTabs, { items: wfItems(content, 'items'), vertical: vertical, label: title ?? 'Views', renderPanel: (item) => vertical ? (_jsxs(_Fragment, { children: [_jsx(WfMedia, { media: wfMedia(item, 'media') ?? wfMedia(item, 'diagram'), glyph: wfMedia(content, 'mediaIcon'), resolveAsset: resolveAsset, label: wfText(item, 'mediaLabel') ?? 'Media', className: "dc-tab-media" }), _jsx(WfBody, { text: wfText(item, 'description'), className: "dc-tab-support" })] })) : (_jsxs(_Fragment, { children: [_jsx(WfDiagram, { media: wfMedia(item, 'diagram') ?? wfMedia(item, 'media'), resolveAsset: resolveAsset }), _jsx(WfTextBlock, { text: wfText(item, 'description') })] })) }) }));
}
