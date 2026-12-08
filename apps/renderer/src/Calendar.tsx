import {useEffect,useMemo,useRef,useState} from 'react';
import {api,changeAccount,message,openExternal} from './api';
import {ChoiceGroup,StudioButton,StudioTag} from './Studio';
import {AccountIssue,Dialog,Header} from './ui';
import type {CalendarItem} from './types';
import {useWorkspace} from './workspace';

const weekday=['一','二','三','四','五','六','日'];
const colors=[['青绿','#cce3da'],['琥珀','#f1dfb9'],['雾蓝','#d7dff1']];
const ymd=(date:Date)=>`${date.getFullYear()}-${String(date.getMonth()+1).padStart(2,'0')}-${String(date.getDate()).padStart(2,'0')}`;
const local=(date:string)=>new Date(date+'T12:00:00');
function addDays(date:Date,count:number) {const next=new Date(date);next.setDate(next.getDate()+count);return next;}
function monday(date:Date){return addDays(date,-((date.getDay()+6)%7));}
const short=(date:string)=>`${local(date).getMonth()+1} 月 ${local(date).getDate()} 日`;
const range=(item:CalendarItem)=>item.start===item.end?short(item.start):`${short(item.start)} — ${short(item.end)}`;
const priority=(item:CalendarItem)=>item.priority==='primary'?'主排':'次排';
const category=(item:CalendarItem)=>item.type==='design'?'实际设计':'参与的会议';
const time=(item:CalendarItem)=>item.type==='design'?'全天':`${item.fromTime}–${item.toTime}`;
const intersects=(item:CalendarItem,from:string,to:string)=>item.start<=to&&item.end>=from;
const blank=(day:string,owner:string):CalendarItem=>({title:'',url:'',description:'',start:day,end:day,type:'design',priority:'primary',color:colors[0][1],fromTime:'14:00',toTime:'15:00',owner,participants:[]});

export function Calendar() {
  const {state,refresh,localCalendar,setLocalCalendar,notice}=useWorkspace();
  const [view,setView]=useState<'week'|'month'>('week');
  const [cursor,setCursor]=useState(new Date());
  const [member,setMember]=useState('');
  const [draft,setDraft]=useState<CalendarItem|null>(null);
  const [details,setDetails]=useState<CalendarItem|null>(null);
  const [present,setPresent]=useState(false);
  const [accountAction,setAccountAction]=useState(false);
  const teamOn=state.team.mode!=='off';
  const owner=teamOn?state.team.member?.name??'本机用户':state.account.profile?.name??'本机用户';
  const [sharing,setSharing]=useState(false);
  const active=member||owner;
  const canUse=localCalendar||teamOn||state.account.status==='signedIn';
  const people=useMemo(()=>[...new Set(state.events.flatMap(item=>[item.owner,...item.participants]))].filter(name=>name!==owner).sort(),[state.events,owner]);
  const week=monday(cursor), today=ymd(new Date());
  const weekDays=Array.from({length:7},(_,i)=>addDays(week,i));
  const monthStart=monday(new Date(cursor.getFullYear(),cursor.getMonth(),1,12));
  const monthDays=Array.from({length:42},(_,i)=>addDays(monthStart,i));
  const weekItems=state.events.filter(item=>(item.owner===active||item.participants.includes(active))&&intersects(item,ymd(week),ymd(weekDays[6])));
  const visibleItems=state.events.filter(item=>item.owner===active||item.participants.includes(active));
  const fullRef=useRef<HTMLDivElement>(null);
  const drag=useRef<{item:CalendarItem;mode:'move'|'resize';day:string}|null>(null);
  const newEvent=(day:string)=>setDraft(blank(day,owner));

  useEffect(()=>{
    if(!present)return;
    const node=fullRef.current;
    void node?.requestFullscreen?.().catch(()=>{});
    const escape=(event:KeyboardEvent)=>{if(event.key==='Escape')setPresent(false);};
    const changed=()=>{if(!document.fullscreenElement)setPresent(false);};
    window.addEventListener('keydown',escape);
    document.addEventListener('fullscreenchange',changed);
    return ()=>{window.removeEventListener('keydown',escape);document.removeEventListener('fullscreenchange',changed);
      if(document.fullscreenElement===node)void document.exitFullscreen().catch(()=>{});};
  },[present]);

  async function account(action:'login'|'cancel'){
    setAccountAction(true);
    try{await changeAccount(action);await refresh();}catch(error){notice(message(error));}
    finally{setAccountAction(false);}
  }
  async function save(item:CalendarItem){
    await api(`/api/calendar${item.id?'/'+item.id:''}`,item.id?'PUT':'POST',item);
    await refresh();
    setDraft(null);
  }
  function open(item:CalendarItem) {
    if(item.owner===owner&&active===owner)setDraft(item);
    else setDetails(item);
  }
  function step(direction:number) {
    setCursor(view==='week'?addDays(cursor,direction*7):new Date(cursor.getFullYear(),cursor.getMonth()+direction,1,12));
  }
  function drop(day:string) {
    const value=drag.current;
    drag.current=null;
    if(!value||day===value.day)return;
    const span=Math.round((Date.parse(day)-Date.parse(value.day))/86400000);
    const item=value.mode==='resize'?{...value.item,end:day}:{...value.item,start:ymd(addDays(local(value.item.start),span)),end:ymd(addDays(local(value.item.end),span))};
    void save(item).catch(error=>notice(message(error)));
  }
  const original=(url:string)=>void openExternal(url).catch(error=>notice(message(error)));
  if(!canUse)return <main className="studio-create">
    <header className="studio-toolbar"><h1>工作日历</h1></header>
    <section className="studio-create-form calendar-signin"><div><h2>登录认证</h2>
      <p>使用 Alpha 账号打开工作日历，在浏览器完成授权后回到这里。</p></div>
      <div className="signin-identity"><img src="/icons/calendar.svg" alt=""/><div><strong>工作日历</strong><small>设计排期、会议与 Figma 项目链接</small></div></div>
      <AccountIssue issue={state.account.issue}/>
      {state.account.status==='waiting'?<div><p role="status">等待浏览器中的授权确认。</p><StudioButton onClick={()=>void account('cancel')}>取消登录</StudioButton></div>:
        <StudioButton primary disabled={accountAction||state.account.status==='restoring'} onClick={()=>void account('login')}>使用 Alpha 登录</StudioButton>}
      <div className="local-calendar-entry"><div><strong>本机工作区</strong><p>本机日历中的排期保存在这台电脑上。</p></div>
        <StudioButton onClick={()=>setLocalCalendar(true)}>使用本机日历</StudioButton></div>
    </section>
  </main>;

  return <main className="page calendar-page">
    <Header title="工作日历" summary={teamOn?`团队排期 · ${owner}${state.team.error?' · 同步中断':''}`:`本机排期 · ${owner}`}
      action={<StudioButton onClick={()=>setSharing(true)}>{teamOn?(state.team.mode==='host'?'团队共享中':'已加入团队'):'团队共享'}</StudioButton>}/>
    {teamOn&&state.team.error&&<p role="alert" className="error-box">{state.team.error} 显示的是最近一次同步的排期。</p>}
    <div className="calendar-date row"><strong>{cursor.getFullYear()} 年 {cursor.getMonth()+1} 月</strong>
      <span className="muted">{view==='week'?`${short(ymd(week))} — ${short(ymd(weekDays[6]))}`:'月历'}</span>
    </div>
    <div className="calendar-tools">
      <div className="row date-tools"><button className="square" aria-label="上一周期" onClick={()=>step(-1)}>‹</button><button onClick={()=>setCursor(new Date())}>今天</button><button className="square" aria-label="下一周期" onClick={()=>step(1)}>›</button></div>
      <ChoiceGroup label="日历视图" variant="segment" value={view} onChange={setView} options={[[ 'week','周历' ],[ 'month','月历' ]]}/>
      <div className="row"><button className={!member?'primary':''} onClick={()=>setMember('')}>我的日历</button>
        {people.length===1?<button className={member?'primary':''} onClick={()=>setMember(people[0])}>{people[0]}的日历</button>:people.length>1&&<select aria-label="成员日历" value={member} onChange={event=>setMember(event.target.value)}><option value="">选择成员</option>{people.map(name=><option key={name}>{name}</option>)}</select>}
      </div>
      <div className="row push"><button onClick={()=>setPresent(true)}>周会演示</button><button className="primary" onClick={()=>newEvent(today)}>登记外部项目</button></div>
    </div>
    {view==='week'?<div className="week-grid">
      {weekDays.map((value,index)=>{
        const day=ymd(value);
        const cards=weekItems.filter(item=>intersects(item,day,day));
        return <div className={`day-cell ${day===today?'today':''} ${index>=5?'weekend':''}`} key={day} onDragOver={event=>{if(drag.current)event.preventDefault();}} onDrop={event=>{event.preventDefault();drop(day);}} onClick={event=>{if(active===owner&&event.target===event.currentTarget)newEvent(day);}}>
          <div className="day-head"><strong>{weekday[index]} {value.getDate()}</strong>{active===owner&&<button className="quiet square" aria-label={`新增 ${short(day)} 排期`} onClick={()=>newEvent(day)}>＋</button>}</div>
          {cards.map(item=><div className="event-card" style={{background:item.color}} key={item.id} draggable={active===owner&&item.owner===owner}
            onDragStart={event=>{event.dataTransfer.setData('text/plain',item.title);drag.current={item,mode:'move',day};}} onDragEnd={()=>{drag.current=null;}}>
            <button className="quiet event-main" onClick={()=>open(item)}><strong>{item.title}</strong><span>{category(item)}　{priority(item)}</span><small>{time(item)} <b>{item.owner===active?'主责':'参与'}</b></small></button>
            {active===owner&&day===item.end&&<span draggable className="resize-handle" title="拖动调整结束日期"
              onDragStart={event=>{event.stopPropagation();event.dataTransfer.setData('text/plain',item.title);drag.current={item,mode:'resize',day};}}/>}
          </div>)}
        </div>;
      })}
    </div>:<div className="month-grid">
      {weekday.map(day=><strong className="month-day" key={day}>{day}</strong>)}
      {monthDays.map(value=>{const day=ymd(value);return <div key={day} className={`month-cell ${value.getMonth()!==cursor.getMonth()?'out':''} ${day===today?'today':''}`}
        onDragOver={event=>{if(drag.current)event.preventDefault();}} onDrop={event=>{event.preventDefault();drop(day);}} onClick={event=>{if(active===owner&&event.target===event.currentTarget)newEvent(day);}}>
        <button className="quiet square" disabled={active!==owner} aria-label={`新增 ${short(day)} 排期`} onClick={()=>newEvent(day)}>{value.getDate()}</button>
        {visibleItems.filter(item=>intersects(item,day,day)).map(item=><button className="month-event" style={{background:item.color}} key={item.id} onClick={()=>open(item)}>{item.title}</button>)}
      </div>;})}
    </div>}
    <p className="small muted">点日期新增排期，点项目查看详情。{teamOn?'排期保存在团队中枢，同一局域网的成员实时可见。':'参与成员视图使用本机数据。'}</p>
    <h2 className="links-heading">本周项目链接</h2>
    {weekItems.length?<div className="project-links">{weekItems.map(item=><div className="panel link-card" style={{borderLeftColor:item.color}} key={item.id}>
      <div><strong>{item.title}</strong><p className="truncate muted">{item.url}</p></div><button className="quiet" onClick={()=>original(item.url)}>打开 ↗</button>
    </div>)}</div>:<p className="muted">本周暂无项目链接。</p>}
    {sharing&&<TeamSharing close={()=>setSharing(false)}/>}
    {draft&&<EventEditor key={draft.id||draft.start} item={draft} people={people} save={save} close={()=>setDraft(null)} remove={draft.id?async()=>{
      await api('/api/calendar/'+draft.id,'DELETE');await refresh();setDraft(null);
    }:undefined}/>}
    {details&&<Dialog title={details.title} close={()=>setDetails(null)}>
      <div className="detail-line"><span>排期类型</span><strong>{category(details)} · {priority(details)}</strong></div>
      <div className="detail-line"><span>日期和时间</span><strong>{range(details)} · {time(details)}</strong></div>
      <div className="detail-line"><span>主责与参与</span><strong>{[details.owner,...details.participants].join('、')}</strong></div>
      <p>{details.description}</p><div className="actions"><button onClick={()=>setDetails(null)}>关闭详情</button><button className="primary" onClick={()=>original(details.url)}>打开原稿 ↗</button></div>
    </Dialog>}
    {present&&<div ref={fullRef} className="presentation-mode">
      <Header title="周会演示" summary={`${active} · ${short(ymd(week))} — ${short(ymd(weekDays[6]))}`} action={<button onClick={()=>setPresent(false)}>退出演示</button>}/>
      {weekItems.length===0&&<p className="muted">本周暂无安排。</p>}
      {[...weekItems].sort((a,b)=>Number(b.priority==='primary')-Number(a.priority==='primary')||a.start.localeCompare(b.start)).map(item=><article className="panel present-item" key={item.id}>
        <div><h2>{item.title}</h2><p>{item.description}</p><p className="muted">{category(item)} · {priority(item)} · {range(item)} · {time(item)} · 主责 {item.owner}{item.participants.length?' · 参与 '+item.participants.join('、'):''}</p></div>
        <button onClick={()=>original(item.url)}>打开原稿 ↗</button>
      </article>)}
    </div>}
  </main>;
}

function EventEditor({item,people,save,close,remove}:{item:CalendarItem;people:string[];save:(item:CalendarItem)=>Promise<void>;close:()=>void;remove?:()=>Promise<void>}) {
  const [value,setValue]=useState(item);
  const [person,setPerson]=useState('');
  const [issue,setIssue]=useState('');
  const [busy,setBusy]=useState(false);
  const [deleting,setDeleting]=useState(false);
  const edit=<K extends keyof CalendarItem>(key:K,next:CalendarItem[K])=>setValue(current=>({...current,[key]:next}));
  const add=()=>{
    const name=person.trim().replace(/^@/,'').trim();
    if(name&&name!==value.owner&&!value.participants.includes(name))edit('participants',[...value.participants,name]);
    setPerson('');
  };
  async function perform(action:()=>Promise<void>){
    setBusy(true);setIssue('');
    try{await action();}catch(error){setIssue(message(error));}finally{setBusy(false);}
  }
  return <Dialog title={item.id?'编辑排期':'新增排期'} close={close}>
    <form className="stack schedule-form" onSubmit={event=>{event.preventDefault();void perform(()=>save(value));}}>
      <label>项目名称<input required value={value.title} maxLength={120} onChange={event=>edit('title',event.target.value)}/></label>
      <label>项目链接<input required type="url" placeholder="https://" value={value.url} onChange={event=>edit('url',event.target.value)}/></label>
      <label>项目介绍<textarea rows={2} value={value.description} maxLength={1200} onChange={event=>edit('description',event.target.value)}/></label>
      <hr/><div className="two-col">
        <label>日历类型<select value={value.type} onChange={event=>edit('type',event.target.value as CalendarItem['type'])}><option value="design">实际设计</option><option value="meeting">参与的会议</option></select></label>
        <label>主次<select value={value.priority} onChange={event=>edit('priority',event.target.value as CalendarItem['priority'])}><option value="primary">主排</option><option value="secondary">次排</option></select></label>
      </div>
      <div className="row"><strong>项目颜色</strong>{colors.map(([label,color])=><button type="button" key={color} className={value.color===color?'chosen':''} style={{background:color}} aria-pressed={value.color===color} onClick={()=>edit('color',color)}>{label}</button>)}
        <input className="color-input" aria-label="自定义颜色" type="color" value={value.color} onChange={event=>edit('color',event.target.value)}/></div>
      <div className="two-col"><label>开始日期<input required type="date" value={value.start} onChange={event=>edit('start',event.target.value)}/></label>
        <label>结束日期<input required type="date" min={value.start} value={value.end} onChange={event=>edit('end',event.target.value)}/></label></div>
      {value.type==='meeting'&&<div className="two-col"><label>开始时间<input required type="time" value={value.fromTime} onChange={event=>edit('fromTime',event.target.value)}/></label><label>结束时间<input required type="time" value={value.toTime} onChange={event=>edit('toTime',event.target.value)}/></label></div>}
      <hr/><div className="row"><strong>主责</strong><span>{value.owner}</span></div>
      <label>参与成员<div className="row"><input placeholder="@ 成员姓名" list="calendar-people" value={person} onChange={event=>setPerson(event.target.value)} onKeyDown={event=>{if(event.key==='Enter'){event.preventDefault();add();}}}/><button type="button" onClick={add}>添加</button></div></label>
      <datalist id="calendar-people">{people.map(name=><option key={name} value={name}/>)}</datalist>
      {value.participants.length>0&&<div className="row wrap">{value.participants.map(name=><button type="button" className="pill" key={name} onClick={()=>edit('participants',value.participants.filter(member=>member!==name))}>{name} ×</button>)}</div>}
      <p className="muted small">保存后可切换到参与者视图核对。</p>
      {issue&&<p role="alert" className="error-box">{issue}</p>}
      <footer className="actions"><div className="row"><button type="button" onClick={close}>取消</button>
        {remove&&<button type="button" className="quiet error-text" disabled={busy} onClick={()=>deleting?void perform(remove):setDeleting(true)}>{deleting?'确认删除':'移除排期'}</button>}</div>
        <button className="primary" disabled={busy}>{busy?'保存中':'保存排期'}</button></footer>
    </form>
  </Dialog>;
}

// T36 · 局域网团队共享：一台设备主持团队中枢，其他设备用地址和加入码加入。
function TeamSharing({close}:{close:()=>void}){
  const {state,refresh,notice}=useWorkspace();
  const team=state.team;
  const [hubUrl,setHubUrl]=useState('');
  const [code,setCode]=useState('');
  const [name,setName]=useState(state.account.profile?.name??'');
  const [busy,setBusy]=useState(false);
  const [issue,setIssue]=useState('');
  const [leaving,setLeaving]=useState(false);
  async function run(path:string,body?:unknown){
    setBusy(true);setIssue('');
    try{await api(path,'POST',body);await refresh();}catch(error){setIssue(message(error));}finally{setBusy(false);}
  }
  const copy=(value:string,label:string)=>void navigator.clipboard.writeText(value).then(()=>notice(label+'已复制。')).catch(()=>notice('请选中后手动复制。'));
  return <Dialog title="团队共享排期" close={close}>
    {team.mode==='off'?<div className="stack team-sharing">
      <label>你在团队中的名称<input required maxLength={40} placeholder="例如 王设计" value={name} onChange={event=>setName(event.target.value)}/></label>
      <section className="team-option"><h3>在这台电脑上主持团队</h3>
        <p className="muted">开启后，这台电脑在局域网的 4620 端口提供团队排期。其他成员输入地址和加入码即可加入。系统可能会询问是否允许传入连接。</p>
        <StudioButton primary disabled={busy||!name.trim()} onClick={()=>void run('/api/team/host',{name})}>开启团队共享</StudioButton></section>
      <section className="team-option"><h3>加入同事主持的团队</h3>
        <label>团队地址<input placeholder="http://192.168.1.20:4620" value={hubUrl} onChange={event=>setHubUrl(event.target.value)}/></label>
        <label>加入码<input placeholder="6 位字母或数字" maxLength={12} value={code} onChange={event=>setCode(event.target.value)}/></label>
        <StudioButton disabled={busy||!name.trim()||!hubUrl.trim()||!code.trim()} onClick={()=>void run('/api/team/join',{hubUrl,code,name})}>加入团队</StudioButton></section>
      <p className="muted small">名称默认取当前 Alpha 账号名，用于标记主责与参与。加入码是进入团队的唯一凭证，请只发给团队成员；用相同名称重新加入会替换该成员之前的设备。</p>
    </div>:<div className="stack team-sharing">
      <div className="detail-line"><span>身份</span><strong>{team.member?.name} · {team.mode==='host'?'主持人':'成员'}</strong></div>
      {team.mode==='host'?<>
        <div className="detail-line"><span>团队地址</span><strong>{team.addresses?.length?team.addresses.map(address=><button key={address} className="quiet home-link" onClick={()=>copy(address,'团队地址')}>{address}</button>):'未检测到局域网地址'}</strong></div>
        <div className="detail-line"><span>加入码</span><strong className="team-code"><button className="quiet home-link" onClick={()=>team.joinCode&&copy(team.joinCode,'加入码')}>{team.joinCode}</button>
          <StudioButton disabled={busy} onClick={()=>void run('/api/team/code')}>更换加入码</StudioButton></strong></div>
      </>:<div className="detail-line"><span>团队地址</span><strong>{team.hubUrl}</strong></div>}
      <div className="detail-line"><span>同步状态</span><strong>{team.error?<StudioTag tone="error">{team.error}</StudioTag>:<StudioTag tone="ok">已同步{team.syncedAt?' · '+new Date(team.syncedAt).toLocaleTimeString('zh-CN'):''}</StudioTag>}</strong></div>
      <div className="detail-line"><span>成员</span><strong>{team.members?.length?team.members.map(item=>item.name).join('、'):'等待成员加入'}</strong></div>
      <p className="muted small">{team.mode==='host'?'停止共享后，其他成员将无法读取或修改团队排期。数据保留在这台电脑上，再次开启时恢复。':'退出后显示本机排期。团队里由你主责的排期仍保留在团队中枢。'}</p>
      <div className="actions"><StudioButton onClick={close}>关闭</StudioButton>
        <StudioButton disabled={busy} onClick={()=>leaving?void run('/api/team/leave').then(()=>setLeaving(false)):setLeaving(true)}>
          {leaving?(team.mode==='host'?'确认停止共享':'确认退出团队'):(team.mode==='host'?'停止共享':'退出团队')}</StudioButton></div>
    </div>}
    {issue&&<p role="alert" className="error-box">{issue}</p>}
  </Dialog>;
}
