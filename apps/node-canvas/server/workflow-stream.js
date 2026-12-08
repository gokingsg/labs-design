export async function readWorkflowStream(response,{onEvent=()=>{}}={}) {
  if (!response.ok) {
    const body = await response.json().catch(() => ({}));
    return {status:'failed',error:{message:body.error?.message || 'HTTP '+response.status}};
  }
  if (!response.headers.get('content-type')?.startsWith('text/event-stream')) {
    const body = await response.json().catch(() => ({}));
    return body.data || body;
  }

  let pending = '';
  let event = '';
  let lines = [];
  let requestId;
  function frame() {
    const name = event;
    const payload = lines.join('\n');
    event = '';
    lines = [];
    if (!payload) return null;
    let message;
    try { message = JSON.parse(payload); } catch { return null; }
    const data = message.data && typeof message.data === 'object' ? message.data : message;
    requestId ||= data.request_id;
    onEvent(name,data);
    if (name === 'workflow.completed' && !data.error && (!data.status || ['succeeded','completed'].includes(data.status))) {
      return {status:'succeeded',outputs:data.outputs||{},elapsed_time_ms:data.elapsed_time_ms??data.duration_ms,
        usage:data.usage,request_id:requestId};
    }
    if (name === 'node.aborted' || name === 'workflow.completed' ||
        /^workflow\.(aborted|failed|error|cancelled)$/.test(name) || name.startsWith('auth.') || name === 'input.required') {
      return {status:'aborted',error:{message:data.error?.message||data.message||name},request_id:requestId};
    }
    return null;
  }
  for await (const chunk of response.body.pipeThrough(new TextDecoderStream())) {
    pending += chunk;
    for (let newline; (newline = pending.indexOf('\n')) >= 0;) {
      const line = pending.slice(0,newline).replace(/\r$/,'');
      pending = pending.slice(newline+1);
      if (!line) {
        const result = frame();
        if (result) return result;
      } else if (line.startsWith('event:')) event = line.slice(6).trim();
      else if (line.startsWith('data:')) lines.push(line.slice(5).trimStart());
    }
  }
  if (pending.startsWith('data:')) lines.push(pending.slice(5).trimStart());
  return frame() || {status:'aborted',error:{message:'平台连接提前结束，未收到完成事件。'},request_id:requestId};
}
