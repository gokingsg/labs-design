/* 轻量全局灯箱状态(模块级 store,避免穿透 React Flow 节点组件传 props) */
import { useSyncExternalStore } from 'react';

let state = null; /* { images: [{ url, title }], index: number, plan?: string, note?: string } */
const listeners = new Set();

function emit() { listeners.forEach(l => l()); }

export function openLightbox(data) {
  state = { index: 0, ...data };
  emit();
}
export function closeLightbox() { state = null; emit(); }
export function stepLightbox(delta) {
  if (!state || !state.images.length) return;
  const n = state.images.length;
  state = { ...state, index: (state.index + delta + n) % n };
  emit();
}

export function useLightbox() {
  return useSyncExternalStore(
    cb => { listeners.add(cb); return () => listeners.delete(cb); },
    () => state
  );
}
