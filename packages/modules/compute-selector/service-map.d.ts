export type ServiceMapDrawing = (position: number, motion: boolean, trace?: number) => void;

export function createServiceMap(svg: SVGSVGElement, prefix: string): ServiceMapDrawing;
