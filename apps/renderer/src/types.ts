export type Color = {hex:string; role:'primary'|'secondary'; weight:number; synthetic?:boolean}
export type Job = {id:string; name:string; projectId:string; version:number|null; status:'running'|'done'|'interrupted'; inputs:Record<string,string>; nodes:{id:string;title:string}[]; currentNode?:string; completed:string[]; result?:string|Color[]; candidates?:{id:string;title:string;role:string}[]; error?:string; requestId?:string; createdAt:string; source?:'canvas'}
export type Section = {id:string; kind:string; title:string; body:string; action?:string; href?:string}
export type Website = {id:string; version:number; widths:number[]; checks:{label:string;passed:boolean}[]; generatedBy:string}
export type Project = {id:string; name:string; brief:string; notes:string; style:string; sections:Section[]; website:Website|null; websiteVersion:number; updatedAt:string; mock:boolean}
export type Image = {id:string; name:string; mime:string; source:string; adopted:boolean; projectId:string; jobId?:string; vector?:boolean}
export type Capture = {id:string; projectId:string; title:string; url:string; headings:string[]; notes:string; at:string}
export type Export = {id:string; projectId:string; version?:number; at:string; name:string; status:'ok'|'failed'; error?:string}
export type CalendarItem = {id?:string; title:string; url:string; description:string; start:string; end:string; type:'design'|'meeting'; priority:'primary'|'secondary'; color:string; fromTime:string; toTime:string; owner:string; participants:string[]; updatedAt?:string}
export type Account = {status:'restoring'|'signedIn'|'signedOut'|'waiting'|'signingOut'; profile:{name:string}|null; issue?:string}
export type TeamState = {mode:'off'|'host'|'member'; hubUrl?:string; member?:{id:string;name:string}; members?:{id:string;name:string;joinedAt:string}[]; error?:string; syncedAt?:string; joinCode?:string; addresses?:string[]}
export type State = {team:TeamState; projects:Project[]; jobs:Job[]; assets:Image[]; captures:Capture[]; events:CalendarItem[]; notices:{id:string;text:string;target:string;read:boolean}[]; exports:Export[]; favoriteStyles:string[]; settings:{alphaProject:string;browserPath:string}; account:Account; port:number; dataRoot:string}
export type Page = 'canvas'|'apps'|'result'|'calendar'|'new-project'|'projects'|'project'|'tasks'|'website'|'inspiration'|'capture'|'assets'|'style'|'documents'|'export'|'service'|'settings'|'account'

declare global {
  interface Window {
    labs?: {
      account(action:'login'|'logout'|'cancel'|'state'):Promise<Account>;
      openExternal(url:string):Promise<void>;
      chooseBrowser():Promise<string>;
      showData():Promise<string>;
    }
  }
}
