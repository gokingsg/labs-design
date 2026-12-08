import source from './data/modules.json' with {type:'json'};
import wireframeTokens from './data/wireframe.json' with {type:'json'};
import siteTokens from './data/v6.json' with {type:'json'};

const names = {
  accordion:'手风琴', 'benchmark-chart':'基准图表', 'card-grid':'卡片网格', carousel:'卡片轮播',
  comparison:'方案对比', 'compute-selector':'部署方案选择', 'compute-tour':'部署导览', 'contact-banner':'联系横幅',
  'content-stream':'内容流', cta:'行动引导', 'data-metrics':'关键数据', editorial:'长文排版',
  'feature-list':'功能列表', 'feature-section':'功能详解', footer:'页脚', form:'表单',
  'group-proof':'合作品牌', hero:'首屏', 'infra-topology':'基础设施拓扑', 'inside-sea':'产品展示',
  'logo-trust-wall':'标志墙', masthead:'品牌导航', 'model-services':'能力服务', navigation:'网站导航',
  pricing:'方案定价', 'process-timeline':'流程时间线', 'promo-banner':'推广横幅', 'proof-strip':'资质证明',
  'site-footer':'品牌页脚', 'tab-switcher':'标签切换', testimonials:'客户评价', 'video-section':'视频区块',
  workflow:'工作流展示', 'workload-contact':'需求联系'
};
export const categoryNames = {'entry-navigation':'入口与导航','browse-discover':'浏览与发现','explain-explore':'说明与探索',
  'evidence-comparison':'证据与对比','pricing-forms':'价格与表单',logos:'标志与证明'};
export const moduleAliases = {introduction:'editorial',agenda:'process-timeline',gallery:'card-grid',
  team:'feature-list',quotes:'testimonials',faq:'accordion',signup:'cta'};
export const legacyModuleNames = {introduction:'项目介绍',agenda:'活动议程',gallery:'图文展示',team:'团队与嘉宾',
  quotes:'引用',faq:'常见问题',signup:'报名入口'};

export const moduleDefinitions = Object.fromEntries(Object.entries(source).map(([id,value])=>[id,{...value,name:names[id]??value.name}]));
export const moduleNames = {...names,...legacyModuleNames};
export const getModule = kind => Object.hasOwn(moduleAliases,kind)
  ? moduleDefinitions[moduleAliases[kind]] : Object.hasOwn(moduleDefinitions,kind) ? moduleDefinitions[kind] : undefined;

export function chooseVariant(module, variant) {
  return module.variants.includes(variant) ? variant : module.example?.variant ?? module.variants[0];
}

export function moduleSlots(module, variant) {
  return module.variantSlots?.[variant] ?? module.slots;
}

export function titleSlot(slots) {
  return ['headline','title','heading','brand','intro','summary'].find(key=>slots[key]?.type==='text'||slots[key]?.type==='richText');
}

export function copySlot(slots) {
  const title=titleSlot(slots);
  return ['body','description','summary','intro','guide','copy','caption'].find(key=>key!==title && slots[key]?.type==='richText');
}

export function rootOptions(section, module, variant) {
  const slots = moduleSlots(module,variant);
  const title=titleSlot(slots);
  const excerpt=copySlot(slots);
  const action = ['primary','action','link','guide','cta'].find(key=>slots[key]?.type==='link');
  return {
    ...(title && section.title ? {[title]:section.title} : {}),
    ...(excerpt && section.body ? {[excerpt]:section.body} : {}),
    ...(action && section.action && section.href ? {[action]:{label:section.action,href:section.href}} : {}),
    ...section.options
  };
}

const groupEntries = pack=>({
  color:pack.color,type:pack.type,space:pack.space,radius:pack.radius,container:pack.container,
  'motion-duration':pack.motion.duration,'motion-easing':pack.motion.easing
});

export function moduleProperties(style, wireframe = false) {
  const groups = groupEntries(wireframe ? wireframeTokens : siteTokens);
  const [ink,subtle,line,paper]=style?.colors??['#212121','#595959','#dcdcdc','#ffffff'];
  const palette=style?.palette??{};
  const colors=wireframe ? groups.color : {...groups.color,
    'wf-ink':palette.text??ink,'wf-muted':palette.textSecondary??subtle,'wf-line':palette.border??line,
    'wf-paper':palette.surface??paper,'wf-surface':palette.background??paper,'wf-media':palette.surfaceMuted??line,
    'wf-accent':palette.primary??ink,'wf-button-text':palette.primaryText??paper,
    ink:palette.text??ink,white:palette.surface??paper,blue:palette.primary??ink,sky:palette.secondary??subtle,tint:palette.surfaceMuted??line
  };
  const type={...groups.type};
  if(!wireframe && style?.typography){
    const {family,h1,body}=style.typography;
    if(typeof h1==='number' && Number.isFinite(h1))type['wf-title']=`clamp(1.75rem, 4vw, ${h1}px)`;
    if(typeof body==='number' && Number.isFinite(body))type['wf-body']=`${body}px`;
    if(typeof family==='string' && /^[\p{L}\p{N}\s,.'"-]{1,140}$/u.test(family)){
      type.family=family;
      type['wf-family']=family;
    }
  }
  if(!wireframe&&typeof style?.typography?.radii==='number')groups.radius={...groups.radius,'wf-6':`${style.typography.radii}px`};
  return Object.fromEntries(Object.entries({...groups,color:colors,type}).flatMap(([group,tokens])=>
    Object.entries(tokens).map(([key,value])=>[`--${group}-${key.replace(/^wf-/,'dc-')}`,value])));
}
