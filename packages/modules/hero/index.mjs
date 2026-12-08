// 迁入 Sea Cloud design-canvas packages/modules/hero/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { WfBody, WfLink, WfMedia, WfShell, wfItems, wfLink, wfMedia, wfText } from '../src/wireframe.mjs';
export function Hero({ variant, content, resolveAsset }) {
    const headline = wfText(content, 'headline');
    const primary = wfLink(content, 'primary');
    const secondary = wfLink(content, 'secondary');
    const mediaItems = wfItems(content, 'mediaItems');
    const showActions = variant !== 'route-led' && (primary || secondary);
    return (_jsxs(WfShell, { className: `dc-hero dc-hero--${variant}`, children: [_jsxs("div", { className: "dc-hero__copy", children: [_jsxs("div", { className: "dc-hero__proposition", children: [headline && _jsx("h2", { children: headline }), _jsx(WfBody, { text: wfText(content, 'body') })] }), showActions && (_jsxs("div", { className: "dc-hero__actions", children: [_jsx(WfLink, { button: true, link: primary }), _jsx(WfLink, { className: "dc-hero__secondary", link: secondary })] }))] }), variant === 'split-media' && (_jsx("div", { className: "dc-hero__visual", children: mediaItems.length > 0 ? (_jsx("ul", { className: "dc-hero__diagram", "aria-label": wfText(content, 'mediaLabel'), children: mediaItems.map((item, index) => (_jsxs("li", { children: [_jsx("strong", { children: wfText(item, 'label') }), wfText(item, 'description') && _jsx("p", { children: wfText(item, 'description') })] }, index))) })) : (_jsx(WfMedia, { media: wfMedia(content, 'media'), resolveAsset: resolveAsset, label: wfText(content, 'mediaLabel'), className: "dc-hero__media", priority: true })) })), variant === 'route-led' && (_jsx("ul", { className: "dc-hero__routes", children: wfItems(content, 'routes').map((item, index) => {
                    const link = wfLink(item, 'link');
                    if (!link)
                        return null;
                    const description = wfText(item, 'description');
                    return (_jsx("li", { children: _jsxs(WfLink, { link: link, className: "dc-hero__route", children: [_jsx("span", { className: "dc-hero__route-marker", "aria-hidden": "true" }), description ? (_jsxs("span", { className: "dc-hero__route-copy", children: [_jsx("span", { children: link.label }), _jsx("span", { className: "dc-hero__route-description", children: description })] })) : link.label] }) }, index));
                }) }))] }));
}
