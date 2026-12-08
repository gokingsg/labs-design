import { isRefinement } from '../../shared/refinement.js';
/* 节点工厂(v0.6.1 从 App.jsx 抽出):M2Body 等节点内组件也要建节点/连线,不能只留在 App 里 */
import { getDef } from './registry.js';

let uid = 0;
export const nextId = prefix => (prefix || 'n') + '_' + Date.now().toString(36) + (++uid);

/* 节点默认宽度:写进 node.style,NodeResizer 在此基础上调整;内容 flex 自适应 */
export function defaultWidth(defId) {
  if(['design.slideStyle','design.slideStyleAuto','design.palette','design.presentation','io.character','io.style','prompt.creative','image.fusion','image.separate','image.vectorize','design.rationale'].includes(defId))return 380;
  const def = getDef(defId);
  if (def && def.kind === 'lab') return 340;
  if (def && isRefinement(def.id)) return 300; /* M2 带节点体(底图/指令/运行) */
  if (def && def.param && (def.param.kind === 'textarea' || def.param.multi)) return 248;
  return 208;
}

export function makeNode(defId, position) {
  const def = getDef(defId);
  return {
    id: nextId(defId.toLowerCase().replace(/\./g, '')),
    type: (def && def.component) || 'sea', /* lab 节点用 def.component 指定组件(lab / refine) */
    position,
    style: { width: defaultWidth(defId) },
    data: { defId, params: { ...def?.defaultParams }, status: 'idle', output: null }
  };
}
