// 迁入 Sea Cloud design-canvas packages/modules/contact-banner/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { useId } from 'react';
import { readLink, readMedia, readText } from '../src/content.mjs';
export function readContactContent(values) {
    const headline = readText(values.headline);
    const description = readText(values.description);
    const action = readLink(values.action);
    if (headline === undefined || description === undefined || !action)
        return;
    return { headline, description, action, artwork: readMedia(values.artwork) };
}
export function ContactBanner({ content, resolveAsset }) {
    const titleId = useId();
    const wave = content.artwork && resolveAsset(content.artwork.asset);
    const externalArrow = resolveAsset('asset:contact-external-arrow');
    return (_jsx("section", { className: "sc-module sc-contact", "aria-labelledby": titleId, children: _jsxs("div", { className: "sc-wrap sc-contact-inner", children: [wave && _jsx("div", { className: "sc-contact-artwork", style: { backgroundImage: `url(${JSON.stringify(wave)})` }, "aria-hidden": "true" }), _jsxs("div", { className: "sc-contact-invitation", children: [_jsx("h2", { id: titleId, children: content.headline }), _jsx("p", { children: content.description }), _jsxs("a", { className: "sc-contact-link", href: content.action.href, target: "_blank", rel: "noopener", children: [content.action.label, externalArrow && _jsx("img", { src: externalArrow, width: "16", height: "16", alt: "" })] })] })] }) }));
}
