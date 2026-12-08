// Shared by canvas execution and published server workflows.
export const FINAL_POLISH_ID = 'M2.finish';
export const FINAL_POLISH_PROMPT = '修复细节错误，强化质感风格';
export const isRefinement = id => id === 'M2' || id === FINAL_POLISH_ID;
