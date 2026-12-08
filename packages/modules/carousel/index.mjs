// 迁入 Sea Cloud design-canvas packages/modules/carousel/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs, Fragment as _Fragment } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { useRef, useState } from 'react';
import { WfBody, WfLink, WfShell, wfItems, wfLink, wfMedia, wfText } from '../src/wireframe.mjs';
export function WfStoryCard({ item, lead = false, resolveAsset }) {
    const media = wfMedia(item, 'media');
    const picture = media && resolveAsset(media.asset);
    const label = (lead && wfText(item, 'featuredLabel')) || wfText(item, 'label');
    const link = wfLink(item, 'link');
    return (_jsxs("article", { className: `dc-story-card${lead ? ' dc-story-card-lead' : ''}`, children: [picture
                ? _jsx("img", { className: "dc-story-thumbnail", src: picture, alt: media.alt })
                : _jsx("span", { className: "dc-story-thumbnail", "aria-hidden": "true" }), label && _jsx("h3", { children: link ? _jsx(WfLink, { link: link, children: label }) : label }), _jsx(WfBody, { text: wfText(item, 'description') })] }));
}
export function Carousel({ variant, content, resolveAsset }) {
    const track = useRef(null);
    const [index, setIndex] = useState(0);
    const items = wfItems(content, 'items');
    const title = wfText(content, 'headline');
    const lead = variant === 'lead-and-next-preview';
    const selected = Math.min(index, items.length - 1);
    const current = items[selected];
    const next = items[(selected + 1) % items.length];
    function move(direction) {
        if (lead) {
            setIndex((value) => (Math.min(value, items.length - 1) + direction + items.length) % items.length);
            return;
        }
        const movingTrack = track.current;
        const [first, second] = movingTrack?.querySelectorAll('li') ?? [];
        if (first && second) {
            movingTrack?.scrollBy({
                left: direction * (second.getBoundingClientRect().left - first.getBoundingClientRect().left),
                behavior: window.matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth',
            });
        }
    }
    if (!current || !next)
        return _jsx(WfShell, { className: "dc-carousel", label: title, children: title && _jsx("h2", { children: title }) });
    const controls = (_jsx("div", { className: "dc-carousel-controls", "aria-label": "Carousel controls", children: [[-1, 'prevIcon', 'Previous', '‹'], [1, 'nextIcon', 'Next', '›']].map(([direction, key, label, fallback]) => {
            const icon = wfMedia(content, key);
            const src = icon && resolveAsset(icon.asset);
            return _jsx("button", { type: "button", "aria-label": label, onClick: () => move(direction), children: src ? _jsx("img", { src: src, alt: "" }) : _jsx("span", { "aria-hidden": "true", children: fallback }) }, key);
        }) }));
    return (_jsx(WfShell, { className: `dc-carousel${lead ? ' dc-carousel-lead' : ''}`, label: title, children: lead ? (_jsxs(_Fragment, { children: [_jsx("div", { className: "dc-carousel-current", "aria-live": "polite", children: _jsx(WfStoryCard, { item: current, lead: true, resolveAsset: resolveAsset }) }), _jsxs("div", { className: "dc-carousel-next", children: [_jsx(WfStoryCard, { item: next, resolveAsset: resolveAsset }), controls] })] })) : (_jsxs(_Fragment, { children: [_jsxs("header", { className: "dc-carousel-header", children: [_jsx("h2", { children: title }), controls] }), _jsx("ul", { ref: track, className: "dc-carousel-rail", "aria-label": title, children: items.map((item, itemIndex) => _jsx("li", { children: _jsx(WfStoryCard, { item: item, resolveAsset: resolveAsset }) }, itemIndex)) })] })) }));
}
