// Every field points into the original note, including dates that precede the owner.
const weekday = "(?:Mon(?:day)?|Tue(?:sday)?|Wed(?:nesday)?|Thu(?:rsday)?|Fri(?:day)?|Sat(?:urday)?|Sun(?:day)?)";
const month = "(?:Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|Jun(?:e)?|Jul(?:y)?|Aug(?:ust)?|Sep(?:t(?:ember)?)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?)";
const isoDate = "\\d{4}-\\d{1,2}-\\d{1,2}";
const calendar = `(?:${isoDate}|\\d{1,2}/\\d{1,2}(?:/\\d{2,4})?|${month}\\s+\\d{1,2}(?:st|nd|rd|th)?(?:,?\\s+\\d{4})?|\\d{1,2}(?:st|nd|rd|th)?\\s+${month}(?:\\s+\\d{4})?|(?:(?:next|this)\\s+)?${weekday}|today|tomorrow|next week|end of day)`;
const chineseCalendar = `(?:${isoDate}|(?:\\d{4}年)?\\d{1,2}月\\d{1,2}[日号]?|(?:本|这|下)?(?:周|星期|礼拜)[一二三四五六日天]|今天|明天|后天)`;
const leadingDate = new RegExp(`^(?:(?:by|on|before)\\s+)?(${calendar})\\s*,\\s*`, "id");
const trailingDate = new RegExp(`(?:,?\\s+(?:(?:by|on|before|due(?: on)?)\\s+)?)(${calendar})$`, "id");
const chineseLeadingDate = new RegExp(`^(?:在|于)?(${chineseCalendar})[前]?\\s*[，,]\\s*`, "du");
const chineseTrailingDate = new RegExp(`[，,]\\s*(?:截止(?:到|至)?|截至|最迟(?:在)?)\\s*(${chineseCalendar})(?:之?前)?$`, "du");

const commitment = "(?:needs? to|has to|plans? to|is going to|is to|will|must|should|shall|to)";
const assignment = new RegExp(`^(.+?)\\s+${commitment}\\s+(.+)$`, "idu");
const namedAction = /^(.+?)\s*[:：]\s*(.+)$/du;
// Without an explicit commitment, require a recognizable present-tense action.
const taskVerbs = (
  "add address analyze analyse answer approve archive arrange assess assign attend audit book " +
  "brief build buy call change check collect compare complete compile confirm contact coordinate " +
  "correct create deliver deploy design develop discuss distribute document draft edit email " +
  "estimate evaluate examine file fill finalize finalise finish fix follow gather hand host " +
  "implement import inspect install integrate investigate invite issue launch lead log make " +
  "merge migrate monitor notify obtain order organize organise outline pay plan post prepare " +
  "present print process proofread propose provide publish purchase reconcile record recover " +
  "register release remind remove renew reply report request research reserve resolve respond " +
  "revise review rewrite run schedule select send set share ship sign solve start submit test " +
  "track train transfer translate update upload validate verify visit write"
).split(" ");
function thirdPerson(verb) {
  if (/[^aeiou]y$/.test(verb)) return verb.slice(0, -1) + "ies";
  return verb + (/(?:ch|sh|s|x|z|o)$/.test(verb) ? "es" : "s");
}
const directAction = new RegExp(`^(.+?)\\s+((?:${taskVerbs.map(thirdPerson).join("|")})(?:\\s+.+)?)$`, "idu");
const imperative = new RegExp(`^(?:${taskVerbs.join("|")})\\b`, "iu");
const chineseAssignment = /^(.+?)\s*(?:将负责|会负责|负责|需要)\s*(.+)$/du;
const structured = /^\s*([^|｜]+?)\s*[|｜]\s*([^|｜]+?)\s*[|｜]\s*([^|｜]+?)\s*$/du;
const nameWord = /^[\p{Lu}\p{Lt}][\p{L}\p{M}’'-]*$/u;
const nameParticles = new Set("al bin binti da de del della den der di dos du la le van von".split(" "));
// A capital at the start of a sentence is insufficient evidence of a person's name.
const commonSubjects = new Set((
  "a an the i me my we us our you your he him his she her it its they them their " +
  "this that these those who someone somebody anyone anybody everyone everybody nobody " +
  "nothing something anything everything no all none there here please note notes " +
  "action actions task tasks item items meeting team teams group staff people company customer client " +
  "system product feature platform project process plan proposal design service budget launch " +
  "discussion decision issue problem goal report event request deadline update work document conclusion summary context agenda " +
  "engineering marketing sales operations finance manager owner lead schedule app bot " +
  "will would shall should can could must may might needs need plans has is was are were"
).split(" "));
const calendarName = new RegExp(`^(?:${weekday}|Today|Tomorrow)$`, "i");
const hanName = /^[\p{Script=Han}]{2,5}$/u;
const transliteratedName = /^[\p{Script=Han}]{1,7}(?:·[\p{Script=Han}]{1,7})+$/u;
const commonChineseSubjects = /我们|你们|他们|她们|大家|有人|所有人|任何人|无人|没人|自己|领导|经理|负责人|同事|团队|小组|公司|部门|客户|用户|系统|平台|会议|讨论|项目|产品|任务|计划|工作|报告|需求|问题|事情|这个|那个|这些|那些|需要|应该|可以|今天|明天|昨天|星期|周[一二三四五六日天]/u;
const nonActionStart = /^(?:i|we|you|she|he|it|they|there|here|this|that|those|these|not|never|be|being|have been|need(?:s)? to|going to|probably|maybe|nothing|something|anything|everything|no|the|a|an|to|by|on|before|at|with|about|for|is|are|was|were|and|or|will|must|should|can|could|might|would)\b/iu;
const independentVerbs = "attend call confirm deploy email follow-up investigate present publish register reply report respond ship sign submit test translate verify write".split(" ");
const standaloneActions = new Set([...independentVerbs, ...independentVerbs.map(thirdPerson)]);
const emptyAction = /^(?:do|take|action|do (?:it|that|this|something|nothing)|take action|have|整理|处理|跟进|做|无需处理|没有任务|无|无事可做)$/iu;

function isPerson(value) {
  if (transliteratedName.test(value)) return true;
  if (hanName.test(value)) return !commonChineseSubjects.test(value);
  const words = value.split(/\s+/u);
  return words.length <= 5 && !calendarName.test(value) && words.every((word, i) => {
    if (i > 0 && i < words.length - 1 && nameParticles.has(word)) return true;
    if (word === "May" || word === "Will") return true;
    return nameWord.test(word) && !commonSubjects.has(word.toLowerCase());
  });
}

function isAction(value) {
  if (emptyAction.test(value) || nonActionStart.test(value)) return false;
  if (/^[\p{Script=Han}]/u.test(value))
    return /[\p{Script=Han}]{2}/u.test(value) && !/^(?:不需要|无需|没有|不用|不必|不会)/u.test(value);
  if (!/\s/u.test(value)) return standaloneActions.has(value.toLowerCase());
  return /^[\p{L}][\p{L}\p{M}’'-]*\s+\S/u.test(value);
}

function fragment(note, base, indices, kind) {
  let start = base + indices[0];
  let end = base + indices[1];
  while (start < end && /\s/u.test(note[start])) start++;
  while (end > start && /\s/u.test(note[end - 1])) end--;
  return { start, end, text: note.slice(start, end), kind };
}

function extract(note, base, text) {
  const columns = structured.exec(text);
  if (columns) {
    const fields = ["who", "what", "when"].map((kind, i) =>
      fragment(note, base, columns.indices[i + 1], kind));
    const task = fields[1].text;
    // Explicit columns can also name a deliverable, for example "Q3 budget draft".
    const deliverable = /\b(?:brief|budget|checklist|copy|draft|guide|invoice|outline|plan|proposal|report|slides|summary)$/iu.test(task);
    const taskForm = imperative.test(task) || deliverable || /^[\p{Script=Han}]/u.test(task);
    return isPerson(fields[0].text) && isAction(task) && taskForm && fields[2].text ? fields : null;
  }

  let rest = text;
  let date;
  const first = leadingDate.exec(rest) || chineseLeadingDate.exec(rest);
  if (first) {
    date = fragment(note, base, first.indices[1], "when");
    rest = rest.slice(first[0].length);
    base += first[0].length;
  } else {
    const last = trailingDate.exec(rest) || chineseTrailingDate.exec(rest);
    if (last) {
      date = fragment(note, base, last.indices[1], "when");
      rest = rest.slice(0, last.index);
    }
  }

  const colon = namedAction.exec(rest);
  if (colon && !imperative.test(colon[2]) && !/^[\p{Script=Han}]/u.test(colon[2])) return null;
  const match = colon || assignment.exec(rest) || chineseAssignment.exec(rest) || directAction.exec(rest);
  if (!match) return null;
  const who = fragment(note, base, match.indices[1], "who");
  const what = fragment(note, base, match.indices[2], "what");
  if (!isPerson(who.text) || !isAction(what.text)) return null;
  return date ? [who, what, date] : [who, what];
}

export function* parseNotes(note) {
  let from = 0;
  const separators = /[\n。；;!?！？]+|\.(?=\s|$)|$/gu;
  for (const match of note.matchAll(separators)) {
    const sentence = note.slice(from, match.index);
    const left = sentence.search(/\S/u);
    if (left >= 0) yield extract(note, from + left, sentence.slice(left).trimEnd());
    from = match.index + match[0].length;
  }
}
