// 迁入 Sea Cloud design-canvas packages/modules/content-stream/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, Fragment as _Fragment, jsxs as _jsxs } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { WfStoryCard } from '../carousel/index.mjs';
import { WfLink, WfShell, wfItems, wfLink, wfText } from '../src/wireframe.mjs';
export function ContentStream({ variant, content, resolveAsset }) {
    const title = wfText(content, 'headline');
    const items = wfItems(content, 'items');
    const compact = variant === 'compact-updates';
    const lead = {
        label: content.featuredTitle,
        media: content.featuredMedia,
        description: content.featuredDescription,
        link: content.featuredLink,
    };
    return (_jsx(WfShell, { className: `dc-stream${compact ? ' dc-stream-compact' : ''}`, label: title, children: compact ? (_jsxs(_Fragment, { children: [title && _jsx("h2", { children: title }), _jsx("ul", { className: "dc-stream-updates", children: items.map((item, index) => _jsx("li", { children: _jsx(WfStoryCard, { item: item, resolveAsset: resolveAsset }) }, index)) })] })) : (_jsxs(_Fragment, { children: [lead.label !== undefined && _jsx("div", { className: "dc-stream-lead", children: _jsx(WfStoryCard, { item: lead, lead: true, resolveAsset: resolveAsset }) }), _jsx("ul", { className: "dc-stream-feed", children: items.map((item, index) => {
                        const link = wfLink(item, 'link');
                        const label = wfText(item, 'label');
                        return _jsxs("li", { children: [_jsx("span", { "aria-hidden": "true" }), link ? _jsx(WfLink, { link: link, children: label }) : label] }, index);
                    }) })] })) }));
}
