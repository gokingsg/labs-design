// 迁入 Sea Cloud design-canvas packages/modules/form/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { useId } from 'react';
import { WfBody, WfMedia, WfShell, wfItems, wfLink, wfMedia, wfText } from '../src/wireframe.mjs';
function inputType(value) {
    switch (value) {
        case 'email':
        case 'url':
        case 'tel':
        case 'number': return value;
        default: return 'text';
    }
}
export function Form({ variant, content, resolveAsset }) {
    const id = useId();
    const heading = wfText(content, 'heading');
    const description = wfText(content, 'description');
    const submit = wfLink(content, 'submit');
    const submitLabel = submit?.label ?? wfText(content, 'submitLabel');
    const besideMedia = variant === 'fields-beside-media';
    return (_jsxs(WfShell, { className: `dc-form${besideMedia ? ' dc-form--media' : ''}`, label: heading, children: [!besideMedia && (_jsxs("header", { className: "dc-form-intro", children: [_jsx("h2", { children: heading }), _jsx(WfBody, { text: description })] })), _jsxs("form", { className: "dc-form-fields", action: submit?.href, method: "post", "aria-label": heading, onSubmit: submit ? undefined : (event) => event.preventDefault(), children: [besideMedia && _jsx("h2", { children: heading }), wfItems(content, 'fields').map((field, index) => {
                        const fieldId = `${id}-field-${index}`;
                        const placeholder = wfText(field, 'placeholder');
                        return (_jsxs("div", { className: "dc-form-field", children: [_jsx("label", { htmlFor: fieldId, children: wfText(field, 'label') }), _jsxs("div", { className: "dc-form-control", children: [_jsx("input", { id: fieldId, name: wfText(field, 'name') ?? `field-${index}`, type: inputType(wfText(field, 'type')), placeholder: placeholder ?? ' ', required: wfText(field, 'requirement') === 'required' }), !placeholder && !submit && _jsx("span", { className: "dc-form-placeholder", "aria-hidden": "true" })] })] }, index));
                    }), submitLabel && _jsx("button", { type: "submit", className: "dc-button dc-form-submit", disabled: !submit, children: submitLabel })] }), besideMedia && (_jsx("div", { className: "dc-form-media", children: _jsx(WfMedia, { resolveAsset: resolveAsset, media: wfMedia(content, 'media'), label: "Media" }) }))] }));
}
