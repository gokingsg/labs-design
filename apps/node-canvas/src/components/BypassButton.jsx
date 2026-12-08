import {useReactFlow, useStore} from '@xyflow/react';
import {toggleBypass} from '../flow/bypass.js';
import {t, useLang} from '../i18n.js';

export default function BypassButton({id, data}) {
  useLang();
  const rf = useReactFlow();
  const busy = useStore(s => s.nodes.some(n => n.data.status === 'running'));
  return <button type="button" className={'node-bypass nodrag nopan' + (data.bypass ? ' on' : '')}
    aria-pressed={!!data.bypass} disabled={busy}
    title={t(data.bypass ? 'bypass.restoreTip' : 'bypass.skipTip')}
    onClick={event => {event.stopPropagation(); rf.setNodes(ns => toggleBypass(ns, [id]));}}>
    {t(data.bypass ? 'bypass.skipped' : 'bypass.skip')}
  </button>;
}
