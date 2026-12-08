import {createContext,useContext} from 'react';
import type {Page,Project,State} from './types';

export type Workspace = {
  state:State; project:Project; selectProject:(id:string)=>void;
  page:Page; go:(page:Page)=>void; addCanvasTemplate:(id:string)=>void; refresh:()=>Promise<State>;
  notice:(message:string)=>void;
  jobId:string; setJobId:(id:string)=>void;
  localCalendar:boolean; setLocalCalendar:(value:boolean)=>void;
};
export const WorkspaceContext=createContext<Workspace|null>(null);
export function useWorkspace() {
  const workspace=useContext(WorkspaceContext);
  if(!workspace)throw new Error('工作区尚未加载。');
  return workspace;
}
