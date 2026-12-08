export const SEPARATION_ID = 'image.separate';
export const DEFAULT_FOREGROUND = '主要主体、所有人物、标题文字';
export function separationInstructions(subjects = DEFAULT_FOREGROUND) {
  const target = String(subjects).trim() || DEFAULT_FOREGROUND;
  return {
    foreground: `Extract only these foreground elements from the source image: ${target}. Retain all selected subjects, people and title lettering, their identities, exact wording, shapes, colors, sizes and original canvas positions. Remove the entire original background and replace it with a uniform solid pure white background. Keep the original canvas aspect ratio; do not crop, rearrange or enlarge the extracted elements. Return one fully opaque color image, never a mask, transparency, checkerboard, montage or labels. Do not invent content or redraw lettering unnecessarily.`,
    background: `Remove these foreground elements completely: ${target}. Reconstruct the background naturally in the removed regions using surrounding texture, lighting and perspective. Preserve original canvas aspect ratio, composition and all remaining background details. Do not add subjects, people, titles, logos or new text. Return only the clean background image.`
  };
}
export function separationPortValue(value, port) {
  if (value?.module !== SEPARATION_ID) return value;
  const index = value.candidates?.findIndex(c => c.role === port);
  if (!(index >= 0)) return undefined;
  return {...value, module:'image.layer', candidates:[value.candidates[index]], titles:[value.titles?.[index] || port]};
}
