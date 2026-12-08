// 迁入 Sea Cloud design-canvas packages/modules/src/content.ts，使用 React JSX 运行时。
import { linkSchema, mediaValueSchema } from './values.mjs';
export function readRecord(value) {
    return value !== null && typeof value === 'object' && !Array.isArray(value)
        ? value
        : undefined;
}
export function readText(value) {
    return typeof value === 'string' ? value : undefined;
}
export function readMedia(value) {
    const result = mediaValueSchema.safeParse(value);
    return result.success ? result.data : undefined;
}
export function readLink(value) {
    const result = linkSchema.safeParse(value);
    return result.success ? result.data : undefined;
}
export function readList(value, readItem) {
    if (!Array.isArray(value))
        return;
    const items = [];
    for (const valueItem of value) {
        const item = readItem(valueItem);
        if (item === undefined)
            return;
        items.push(item);
    }
    return items;
}
