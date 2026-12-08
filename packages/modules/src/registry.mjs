import {createElement,Fragment} from 'react';
import {Navigation} from '../navigation/index.mjs';
import {Hero} from '../hero/index.mjs';
import {Cta} from '../cta/index.mjs';
import {PromoBanner} from '../promo-banner/index.mjs';
import {Footer} from '../footer/index.mjs';
import {CardGrid} from '../card-grid/index.mjs';
import {FeatureList} from '../feature-list/index.mjs';
import {Carousel} from '../carousel/index.mjs';
import {ContentStream} from '../content-stream/index.mjs';
import {TabSwitcher} from '../tab-switcher/index.mjs';
import {FeatureSection} from '../feature-section/index.mjs';
import {Accordion} from '../accordion/index.mjs';
import {Editorial} from '../editorial/index.mjs';
import {VideoSection} from '../video-section/index.mjs';
import {ProcessTimeline} from '../process-timeline/index.mjs';
import {LogoTrustWall} from '../logo-trust-wall/index.mjs';
import {Testimonials} from '../testimonials/index.mjs';
import {DataMetrics} from '../data-metrics/index.mjs';
import {BenchmarkChart} from '../benchmark-chart/index.mjs';
import {Comparison} from '../comparison/index.mjs';
import {Pricing} from '../pricing/index.mjs';
import {Form} from '../form/index.mjs';
import {ProofStrip,readProofContent} from '../proof-strip/index.mjs';
import {ContactBanner,readContactContent} from '../contact-banner/index.mjs';
import {ComputeTour,GroupProof,InfraTopology,InsideSea,Masthead,ModelServices,SignatureSymbols,SiteFooter,Workflow,WorkloadContact} from '../signature/sections.mjs';
import {placeholderValues,ProductionWireframe,SlotPreview} from './slot-preview.mjs';
import {chooseVariant,getModule,moduleSlots,rootOptions} from '../catalog.mjs';
import {readItem} from './values.mjs';

const h=createElement;
const core = {navigation:Navigation,hero:Hero,cta:Cta,'promo-banner':PromoBanner,footer:Footer,'card-grid':CardGrid,
  'feature-list':FeatureList,carousel:Carousel,'content-stream':ContentStream,'tab-switcher':TabSwitcher,'feature-section':FeatureSection,
  accordion:Accordion,editorial:Editorial,'video-section':VideoSection,'process-timeline':ProcessTimeline,'logo-trust-wall':LogoTrustWall,
  testimonials:Testimonials,'data-metrics':DataMetrics,'benchmark-chart':BenchmarkChart,comparison:Comparison,pricing:Pricing,form:Form};
const signature = {masthead:Masthead,'compute-tour':ComputeTour,'group-proof':GroupProof,'model-services':ModelServices,
  'infra-topology':InfraTopology,'inside-sea':InsideSea,workflow:Workflow,'workload-contact':WorkloadContact,'site-footer':SiteFooter};
const noAsset = () => undefined;

function ContentFields({slots,content,resolveAsset}) {
  return Object.entries(slots).flatMap(([key,slot])=>{
    const value=content[key];
    if (!value) return [];
    if (slot.type==='list' && Array.isArray(value)) {
      return [h('div',{key,className:'module-detail-list'},value.map((item,index)=>
        h('div',{key:index,className:'module-detail-item'},h(ContentFields,{slots:slot.item,content:readItem(item),resolveAsset}))))];
    }
    if(slot.type==='media') {
      const image=resolveAsset(readItem(value).asset);
      return image ? [h('img',{key,src:image,alt:readItem(value).alt??''})] : [];
    }
    if(slot.type==='link')return value.href&&value.label?[h('a',{key,href:value.href},value.label)]:[];
    return typeof value==='string' ? [h('p',{key},value)] : [];
  });
}

function ComputeModules({content,resolveAsset}) {
  const {options,headline,eyebrow,...rest}=content;
  return h('section',{className:'module-compute dc-shell'},
    eyebrow&&h('p',null,eyebrow),headline&&h('h2',null,headline),
    h('div',{className:'module-compute-panels'},...(Array.isArray(options)?options:[]).map((option,index)=>{
      const illustration=resolveAsset(option.diagram?.asset);
      return h('details',{key:index,open:index===0},h('summary',null,option.label??`方案 ${index+1}`),
        option.titleLead&&h('h3',null,`${option.titleLead} ${option.titleEmphasis??''}`),option.summary&&h('p',null,option.summary),
        illustration&&h('img',{src:illustration,alt:option.diagram.alt??''}),
        h('dl',null,option.teamManages&&h(Fragment,null,h('dt',null,'团队负责'),h('dd',null,option.teamManages)),
          option.seaManages&&h(Fragment,null,h('dt',null,'平台负责'),h('dd',null,option.seaManages))),
        option.traceSteps?.length>0&&h('ol',null,option.traceSteps.map((step,i)=>h('li',{key:i},step.label))),
        option.guide?.label&&option.guide?.href&&h('a',{href:option.guide.href},option.guide.label));
    })));
}

export function ModuleView({section,mode='design',resolveAsset=noAsset}) {
  const module = getModule(section.kind);
  if (!module) return null;
  const variant=chooseVariant(module,section.variant);
  const slots=moduleSlots(module,variant);
  const content=rootOptions(section,module,variant);
  const Component = core[module.id];
  if(mode==='structure'){
    if(Component)return h(ProductionWireframe,{id:module.id,variant,showCopy:false},
      h(Component,{content:placeholderValues(slots),variant,resolveAsset:noAsset}));
    return h(SlotPreview,{id:module.id,variant,slots,showCopy:false,content:{}});
  }
  if(Component)return h(Component,{content,variant,resolveAsset});
  const Signature=signature[module.id];
  if(Signature)return h('div',{className:'sea-v6','data-inside-runtime':'./site-inside.js'},h(SignatureSymbols),h(Signature,{content,variant,resolveAsset}));
  if(module.id==='compute-selector')return h(ComputeModules,{content,resolveAsset});
  if(module.id==='proof-strip'&&readProofContent(content))return h(ProofStrip,{content:readProofContent(content),resolveAsset});
  if(module.id==='contact-banner'&&readContactContent(content))return h(ContactBanner,{content:readContactContent(content),resolveAsset});
  return h('div',{className:'dc-shell module-detail-fallback'},h(ContentFields,{slots,content,resolveAsset}));
}
