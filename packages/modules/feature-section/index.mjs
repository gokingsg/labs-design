// 迁入 Sea Cloud design-canvas packages/modules/feature-section/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs, Fragment as _Fragment } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { WfDiagram, WfTabs } from '../tab-switcher/index.mjs';
import { WfBody, WfLink, WfMedia, WfShell, wfItems, wfLink, wfMedia, wfText } from '../src/wireframe.mjs';
function readMediaItems(content) {
    const items = [];
    const branches = [items];
    for (const item of wfItems(content, 'mediaItems')) {
        const requested = Number(wfText(item, 'depth') ?? '0');
        const depth = Number.isInteger(requested) && requested >= 0 ? Math.min(requested, branches.length - 1) : 0;
        const node = { label: wfText(item, 'label'), description: wfText(item, 'description'), children: [] };
        branches[depth].push(node);
        branches.length = depth + 1;
        branches.push(node.children);
    }
    return items;
}
function MediaItems({ items }) {
    return _jsx("ol", { children: items.map(({ label, description, children }, index) => (_jsxs("li", { children: [_jsx("strong", { children: label }), description && _jsx(WfBody, { text: description }), children.length > 0 && _jsx(MediaItems, { items: children })] }, index))) });
}
export function FeatureSection({ variant, content, resolveAsset }) {
    const title = wfText(content, 'headline');
    const description = wfText(content, 'description');
    const action = wfLink(content, 'action');
    const secondary = wfLink(content, 'secondary');
    const media = wfMedia(content, 'media') ?? wfMedia(content, 'diagram');
    const mediaItems = readMediaItems(content);
    const mediaLabel = wfText(content, 'mediaLabel');
    const linkLabel = wfText(content, 'linkLabel');
    const actions = (action || secondary) && (_jsxs("div", { className: "dc-feature-actions", children: [_jsx(WfLink, { link: action, className: "dc-feature-action" }), _jsx(WfLink, { link: secondary, className: "dc-feature-action" })] }));
    if (variant === 'rail-and-detail') {
        const railItems = wfItems(content, 'items');
        const detail = (item) => (_jsxs(_Fragment, { children: [title && _jsx("h2", { children: title }), _jsx(WfDiagram, { media: wfMedia(item, 'media') ?? wfMedia(item, 'diagram') ?? media, resolveAsset: resolveAsset }), _jsx(WfBody, { text: wfText(item, 'description') ?? description, className: "dc-feature-support" }), actions] }));
        return (_jsx(WfShell, { className: "dc-feature dc-feature-rail", label: title, children: railItems.length ? _jsx(WfTabs, { items: railItems, vertical: true, label: title ?? 'Topics', renderPanel: detail })
                : _jsx("div", { className: "dc-tabs-panel", children: detail(content) }) }));
    }
    const visual = mediaItems.length ? (_jsx("figure", { className: "dc-feature-media dc-feature-media-detail", "aria-label": mediaLabel, children: _jsx(MediaItems, { items: mediaItems }) })) : (_jsx(WfMedia, { media: media, glyph: wfMedia(content, 'mediaIcon'), resolveAsset: resolveAsset, label: mediaLabel, className: "dc-feature-media" }));
    const copy = (_jsxs("div", { className: "dc-feature-copy", children: [title && _jsx("h2", { children: title }), _jsx(WfBody, { text: description, className: "dc-feature-support" }), actions || (linkLabel && _jsx("span", { className: "dc-feature-action", children: linkLabel }))] }));
    return (_jsx(WfShell, { className: "dc-feature", label: title, children: variant === 'media-then-copy' ? _jsxs(_Fragment, { children: [visual, copy] }) : _jsxs(_Fragment, { children: [copy, visual] }) }));
}
