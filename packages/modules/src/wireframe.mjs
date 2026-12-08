// 迁入 Sea Cloud design-canvas packages/modules/src/wireframe.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
import { linkSchema, mediaValueSchema } from './values.mjs';
export function wfText(content, key) {
    const value = content[key];
    return typeof value === 'string' ? value : undefined;
}
function record(value) {
    return typeof value === 'object' && value !== null && !Array.isArray(value);
}
export function wfItems(content, key) {
    const value = content[key];
    return Array.isArray(value) ? value.filter(record) : [];
}
export function wfLink(content, key) {
    const parsed = linkSchema.safeParse(content[key]);
    return parsed.success ? parsed.data : undefined;
}
export function wfMedia(content, key) {
    const parsed = mediaValueSchema.safeParse(content[key]);
    return parsed.success ? parsed.data : undefined;
}
export function WfShell({ className = '', children, as: Tag = 'section', label }) {
    return _jsx(Tag, { className: `dc-shell ${className}`, "aria-label": label, children: children });
}
export function WfBody({ text, className = '' }) {
    if (text)
        return _jsx("p", { className: `dc-body ${className}`, children: text });
    return _jsxs("span", { className: `dc-lines ${className}`, "aria-hidden": "true", children: [_jsx("span", {}), _jsx("span", {})] });
}
export function WfMedia({ media, glyph, resolveAsset, label, priority, className = '' }) {
    const isPlaceholder = media?.asset === 'asset:wireframe-media' || media?.asset === 'asset:wireframe-visual';
    const original = media && !isPlaceholder ? resolveAsset(media.asset) : undefined;
    const icon = glyph ?? (isPlaceholder ? media : undefined);
    const glyphUrl = icon ? resolveAsset(icon.asset) : undefined;
    if (original)
        return _jsx("img", { className: `dc-media dc-media-image ${className}`, src: original, alt: media?.alt ?? '', fetchPriority: priority ? 'high' : undefined });
    return _jsxs("span", { className: `dc-media dc-media-placeholder ${className}`, "aria-hidden": "true", children: [glyphUrl && _jsx("img", { className: "dc-media-glyph", src: glyphUrl, alt: "" }), label] });
}
export function WfLink({ link, button = false, className = '', children }) {
    if (!link)
        return null;
    return _jsx("a", { className: `${button ? 'dc-button' : 'dc-link'} ${className}`, href: link.href, children: children ?? link.label });
}
