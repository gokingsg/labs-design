// 迁入 Sea Cloud design-canvas packages/modules/src/slot-preview.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
const mark = '▰▰▰';
const decorativeSlots = new Set(['media', 'glyph', 'artwork', 'logo', 'icon', 'body', 'description', 'summary',
    'action', 'primary', 'secondary', 'label', 'heading', 'headline', 'routes', 'filters', 'legalLinks', 'subscription',
    'subscriptionHeadline', 'subscriptionLabel', 'utilityLabel', 'utilityLinks', 'tag', 'link']);
export function placeholderValues(slots) {
    function value(slot, name) {
        if (slot.type === 'link')
            return { label: mark, href: '#' };
        if (slot.type === 'media')
            return { asset: 'asset:wireframe-media', alt: '' };
        if (slot.type === 'list')
            return Array.from({ length: Math.min(slot.max, Math.max(3, Math.min(slot.min, 4))) }, () => placeholderValues(slot.item));
        return name === 'body' || name === 'description' || name === 'summary' || slot.type === 'richText'
            ? '▰▰▰▰▰▰▰▰▰▰ ▰▰▰▰▰▰▰▰▰' : mark;
    }
    return Object.fromEntries(Object.entries(slots).filter(([name, slot]) => slot.required !== false || decorativeSlots.has(name))
        .map(([name, slot]) => [name, value(slot, name)]));
}
function object(value) {
    return typeof value === 'object' && value !== null && !Array.isArray(value) ? value : {};
}
function Slot({ name, slot, content, showCopy }) {
    const value = content[name];
    if (showCopy && value === undefined && slot.required === false)
        return null;
    if (slot.type === 'media')
        return _jsx("div", { className: "sc-slot-media" });
    if (slot.type === 'list') {
        const rows = showCopy && Array.isArray(value) ? value : Array.from({ length: Math.min(slot.max, Math.max(2, Math.min(slot.min, 3))) });
        return _jsx("div", { className: "sc-slot-list", children: rows.map((row, index) => (_jsx("div", { className: "sc-slot-item", children: _jsx(Fields, { slots: slot.item, content: object(row), showCopy: showCopy }) }, index))) });
    }
    const text = slot.type === 'link' ? object(value).label : value;
    if (showCopy && typeof text === 'string')
        return _jsx("p", { className: `sc-slot-copy sc-slot-${slot.type}`, children: text });
    return _jsx("span", { className: `sc-slot-bar sc-slot-${slot.type}`, "aria-hidden": "true" });
}
function Fields({ slots, names = Object.keys(slots), content, showCopy }) {
    return names.flatMap((name) => slots[name] ? [_jsx(Slot, { name: name, slot: slots[name], content: content, showCopy: showCopy }, name)] : []);
}
const layouts = {
    'compute-tour': { layout: 'split', lead: ['eyebrow', 'headline', 'comparisonGuide'], detail: ['chapters'] },
    'compute-selector': { layout: 'selector', lead: ['eyebrow', 'headline'], detail: ['options'] },
    'group-proof': { layout: 'logo-strip', lead: ['title', 'summary'], detail: ['logos'] },
    'proof-strip': { layout: 'logo-strip', lead: ['title', 'summary'], detail: ['logos'] },
    'model-services': { layout: 'stage', lead: ['headline', 'guide'], detail: ['services'] },
    'infra-topology': { layout: 'topology', lead: ['headline', 'description', 'guide'], detail: ['items'] },
    'inside-sea': { layout: 'gallery', lead: ['headline', 'instructions'], detail: ['items'] },
    workflow: { layout: 'workflow', lead: ['eyebrow', 'headline', 'intro', 'guide'], detail: ['inputLabel', 'outputLabel'] },
    'contact-banner': { layout: 'banner', lead: ['headline', 'description', 'action'], detail: [] },
    'workload-contact': { layout: 'banner', lead: ['headline', 'description', 'action'], detail: [] },
};
export function ProductionWireframe({ id, variant, showCopy, children }) {
    return _jsx("div", { className: `sc-production-wireframe${showCopy ? ' sc-wireframe-copy' : ''}`, "data-module": id, "data-variant": variant, "aria-hidden": showCopy ? undefined : true, inert: true, children: children });
}
export function SlotPreview({ id, variant, slots, content, showCopy }) {
    const design = layouts[id];
    const props = { slots, content: showCopy ? content : {}, showCopy };
    if (!design)
        return _jsx("div", { className: "sc-slot-preview", "data-module": id, "data-variant": variant, "aria-hidden": showCopy ? undefined : true, children: _jsx(Fields, { ...props }) });
    const lead = _jsx("div", { className: "sc-slot-lead", children: _jsx(Fields, { ...props, names: design.lead }) });
    const detail = _jsx("div", { className: "sc-slot-detail", children: _jsx(Fields, { ...props, names: design.detail }) });
    const picture = _jsx("div", { className: "sc-slot-media sc-slot-figure", "aria-hidden": "true" });
    return _jsxs("div", { className: "sc-slot-preview", "data-module": id, "data-variant": variant, "data-layout": design.layout, "aria-hidden": showCopy ? undefined : true, children: [lead, design.layout === 'workflow'
                ? _jsx("div", { className: "sc-slot-workflow", children: design.detail.map((name) => _jsxs("div", { className: "sc-slot-detail", children: [_jsx(Fields, { ...props, names: [name] }), picture] }, name)) })
                : design.layout === 'logo-strip' ? detail
                    : _jsxs("div", { className: "sc-slot-stage", children: [detail, picture] })] });
}
