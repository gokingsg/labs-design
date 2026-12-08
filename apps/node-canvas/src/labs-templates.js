/* Labs Design（T38）工作流模板：只用已接入执行的节点（本机或 Alpha 工作流）。
 * Labs「灵感与模板 → 工作流模板」展示这些模板，点选后在专业工作台插入整条链。
 * 前两个对应 Figma 最初构型里的「主视觉融合与强化」「品牌演示」。 */
export const LABS_TEMPLATES = [
  {
    id: 'labs-fusion', name: '主视觉融合与强化', summary: '背景与前景融合后做终稿强化，输出候选图。',
    nodes: [
      {key: 'bg', defId: 'io.image', x: 0, y: 0}, {key: 'fg', defId: 'io.image', x: 0, y: 260},
      {key: 'fusion', defId: 'image.fusion', x: 330, y: 110}, {key: 'finish', defId: 'M2.finish', x: 660, y: 110},
      {key: 'out', defId: 'io.output', x: 990, y: 130}
    ],
    edges: [['bg', 'image', 'fusion', 'background'], ['fg', 'image', 'fusion', 'foreground'], ['fusion', 'image', 'finish', 'image'], ['finish', 'image', 'out', 'result']]
  },
  {
    id: 'labs-presentation', name: '品牌演示', summary: '需求文字同时用于样式探索和整套演示稿，先定风格再生成。',
    nodes: [
      {key: 'brief', defId: 'io.brief', x: 0, y: 120}, {key: 'style', defId: 'design.slideStyle', x: 330, y: 0},
      {key: 'deck', defId: 'design.presentation', x: 660, y: 120}, {key: 'out', defId: 'io.output', x: 990, y: 140}
    ],
    edges: [['brief', 'text', 'style', 'brief'], ['brief', 'text', 'deck', 'brief'], ['style', 'style', 'deck', 'style'], ['deck', 'presentation', 'out', 'result']]
  },
  {
    id: 'labs-kv', name: '主视觉生成与精修', summary: '需求文字生成三张主视觉方案，选中后精修。',
    nodes: [
      {key: 'brief', defId: 'io.brief', x: 0, y: 0}, {key: 'm1', defId: 'M1', x: 330, y: 0},
      {key: 'm2', defId: 'M2', x: 660, y: 0}, {key: 'out', defId: 'io.output', x: 990, y: 20}
    ],
    edges: [['brief', 'text', 'm1', 'brief'], ['m1', 'candidates', 'm2', 'image'], ['m2', 'image', 'out', 'result']]
  },
  {
    id: 'labs-rationale', name: '主视觉与英文设计说明', summary: '生成主视觉后自动写出英文设计说明，便于对外交付。',
    nodes: [
      {key: 'brief', defId: 'io.brief', x: 0, y: 0}, {key: 'm1', defId: 'M1', x: 330, y: 0},
      {key: 'why', defId: 'design.rationale', x: 660, y: 0}, {key: 'out', defId: 'io.output', x: 990, y: 20}
    ],
    edges: [['brief', 'text', 'm1', 'brief'], ['m1', 'candidates', 'why', 'image'], ['why', 'description', 'out', 'result']]
  },
  {
    id: 'labs-vector', name: '设计稿转 SVG', summary: '把 PNG 设计稿转成可编辑的 SVG，并提取五色色板。',
    nodes: [
      {key: 'img', defId: 'io.image', x: 0, y: 60}, {key: 'svg', defId: 'image.vectorize', x: 330, y: 0},
      {key: 'palette', defId: 'design.palette', x: 330, y: 260}, {key: 'out', defId: 'io.output', x: 660, y: 20}
    ],
    edges: [['img', 'image', 'svg', 'image'], ['img', 'image', 'palette', 'image'], ['svg', 'image', 'out', 'result']]
  }
];
