import {figmaStyles} from './figma-styles.mjs';

export const styles = {
  editorial: {name:'编辑部黑白', colors:['#222320','#62655c','#d7d9d0','#f6f6f1'], description:'标题用粗字重，正文用常规字重。'},
  green: {name:'植物与纸张', colors:['#284437','#547264','#d8e5d8','#f5f8f0'], description:'柔和绿调，适合活动与社区。'},
  amber: {name:'暖色展厅', colors:['#492d21','#845633','#efd6b2','#fff8ef'], description:'以暖色强调展览和活动信息。'},
  ...Object.fromEntries(figmaStyles.map(style=>[style.id,style]))
};

export const modules = {
  hero:'首屏', introduction:'项目介绍', agenda:'活动议程', gallery:'图文展示',
  team:'团队与嘉宾', quotes:'引用', faq:'常见问题', signup:'报名入口'
};
