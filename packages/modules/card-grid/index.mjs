// 迁入 Sea Cloud design-canvas packages/modules/card-grid/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { useState } from 'react';
import { WfBody, WfLink, WfShell, wfItems, wfLink, wfMedia, wfText } from '../src/wireframe.mjs';
function Card({ item, resolveAsset, lead }) {
    const link = wfLink(item, 'link');
    const media = wfMedia(item, 'media');
    const src = media && resolveAsset(media.asset);
    const title = wfText(item, 'heading');
    return (_jsxs("article", { className: `dc-card-grid__card${lead ? ' dc-card-grid__card--lead' : ''}`, children: [src ? (_jsx("img", { className: "dc-card-grid__thumbnail", src: src, alt: media?.alt ?? '' })) : (_jsx("span", { className: "dc-card-grid__thumbnail", "aria-hidden": "true" })), _jsx("h3", { children: link ? _jsx(WfLink, { link: link, children: title }) : title }), _jsx(WfBody, { text: wfText(item, 'body') })] }));
}
export function CardGrid({ variant, content, resolveAsset }) {
    const items = wfItems(content, 'items');
    const filters = wfItems(content, 'filters');
    const [selected, setSelected] = useState(0);
    const first = items[0];
    if (variant === 'featured-and-supporting') {
        return (_jsxs(WfShell, { className: "dc-card-grid dc-card-grid--featured", label: wfText(content, 'headline'), children: [first && _jsx(Card, { item: first, resolveAsset: resolveAsset, lead: true }), _jsx("ul", { className: "dc-card-grid__supporting", children: items.slice(1).map((item, index) => {
                        const link = wfLink(item, 'link');
                        const heading = wfText(item, 'heading');
                        return (_jsxs("li", { children: [_jsx("span", { "aria-hidden": "true" }), link ? _jsx(WfLink, { link: link, children: heading }) : heading] }, index));
                    }) })] }));
    }
    const filtered = variant === 'filter-and-results';
    const active = selected < filters.length ? selected : 0;
    const tag = filtered && active > 0 && wfText(filters[active], 'label');
    const results = tag ? items.filter((item) => wfText(item, 'tag') === tag) : items;
    const title = wfText(content, 'headline');
    const body = wfText(content, 'body');
    return (_jsxs(WfShell, { className: `dc-card-grid${filtered ? ' dc-card-grid--filtered' : ''}`, label: filtered ? title : undefined, children: [filtered ? (_jsx("div", { className: "dc-card-grid__filters", role: "group", "aria-label": "Filter results", children: filters.map((filter, index) => (_jsx("button", { type: "button", "aria-pressed": active === index, onClick: () => setSelected(index), children: wfText(filter, 'label') }, index))) })) : (_jsxs("header", { className: "dc-card-grid__introduction", children: [_jsx("h2", { children: title }), body && _jsx(WfBody, { text: body })] })), _jsxs("div", { className: "dc-card-grid__results", "aria-live": filtered ? 'polite' : undefined, children: [results.map((item, index) => _jsx(Card, { item: item, resolveAsset: resolveAsset }, index)), filtered && results.length === 0 && _jsx("p", { children: wfText(content, 'emptyMessage') })] }), _jsx(WfLink, { link: wfLink(content, 'action') })] }));
}
