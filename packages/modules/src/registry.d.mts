import type {ReactElement} from 'react';
import type {ModuleSection} from '../catalog.mjs';
export function ModuleView(props:{section:ModuleSection;mode?:'structure'|'design';resolveAsset?:(ref:string)=>string|undefined}):ReactElement|null;
