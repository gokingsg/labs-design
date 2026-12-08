import { uiError } from './messages.js';
import { tr, t, useLang, getLang, toggleLang } from './i18n.js';
import { useEffect, useLayoutEffect, useRef, useState } from "react";
import {
  Home,
  Plus,
  LayoutTemplate,
  FolderOpen,
  ArrowUpRight,
  ArrowLeft,
  ArrowRight,
  Check,
  Search,
  Sparkles,
  ImagePlus,
  X,
  WandSparkles,
  Download,
  PencilLine,
  History,
  Image,
  PanelsTopLeft,
  RectangleVertical,
  RectangleHorizontal,
  Square,
  LoaderCircle,
  AlertCircle,
  Network,
  FileText,
  Languages,
} from "lucide-react";
import { assetUrl, assetSource } from "./flow/serviceClient.js";
import {readOriginalPNG} from './flow/vectorize.js';
import { fileToDataURL } from "./flow/alphaClient.js";
import { formats, styles, composeBrief } from "./flow/studioPresets.js";
import { FINAL_POLISH_PROMPT } from "../shared/refinement.js";
import { draftName } from "./studio/store.js";
import { useStudio } from "./studio/useStudio.js";
import "./studio.css";
import { embedded, labsNavigate } from "./labs-bridge.js";
const formatIcons = {
  keyvisual: PanelsTopLeft,
  poster: RectangleVertical,
  social: Square,
  banner: RectangleHorizontal,
};
const formatCopy = {
  keyvisual: ['Event key visual', 'Brand events · Launches'],
  poster: ['Promotional poster', 'Events · Recruitment'],
  social: ['Social graphic', 'Content sharing · Community'],
  banner: ['Banner', 'Editorial covers · Banners']
};
const styleCopy = {
  auto: ['Freeform', 'Follow your idea'],
  editorial: ['Editorial minimalism', 'Whitespace · Precise typography'],
  electric: ['Future spectrum', 'Gradients · Tech'],
  natural: ['Natural calm', 'Organic · Warm textures'],
  bold: ['Bold color contrast', 'High contrast · Eye-catching'],
  luxury: ['Gilded edition', 'Dark tones · Subtle sheen']
};
const categories = {
  全部:'All', 简约:'Minimal', 科技:'Tech', 自然:'Nature', 活力:'Vibrant', 质感:'Texture'
};
const workflowNames = {
  'visual-generate':['Generate key visual concepts','生成主视觉方案'],
  'visual-refine':['Refine the key visual','修改主视觉'],
  'visual-fusion':['Blend foreground and background','前景背景融合'],
  'visual-separate':['Separate foreground and background','前景背景分离'],
  'visual-vectorize':['PNG to SVG','PNG 转 SVG']
};
const fieldLabels = new Map(Object.entries({
  '活动需求':'Campaign brief', '创作需求':'Design brief', '主题与需求':'Theme and brief', '参考图片':'Reference image',
  '修改说明':'Edit instructions', '修改意见':'Requested changes', '原图':'Original image', '底图':'Base image',
  '前景元素':'Foreground elements', '融合要求':'Blending instructions', '创意原始需求':'Original creative brief',
  '创意参考图片':'Creative reference image', '风格场景描述':'Style and scene description',
  '人物场景描述':'Character and scene description', 'PNG 原图':'Original PNG', '背景图':'Background image', '前景图':'Foreground image',
  '精修指令':'Refinement instructions', '补充说明':'Additional instructions'
}));
const fieldLabel = field => tr(fieldLabels.get(field.label) || field.label, field.label);
const workflowName = workflow => workflowNames[workflow.id] ? tr(...workflowNames[workflow.id]) : workflow.name;
const versionLabel = label => ({
  '生成方案':tr('Generated concepts','生成方案'), '修改结果':tr('Refinement','修改结果'), '终稿强化':tr('Final enhancement','终稿强化')
})[label] || label;
const formatName = f => tr(formatCopy[f.id][0], f.name);
const formatHint = f => tr(formatCopy[f.id][1], f.hint);
const styleName = style => tr(styleCopy[style.id][0], style.name);
const styleTag = style => tr(styleCopy[style.id][1], style.tag);
const versionCount = count => tr(`${count} ${count === 1 ? 'version' : 'versions'}`, `${count} 个版本`);
const findStyle = (id) => styles.find((s) => s.id === id) || styles[0];
function Icon({ as: Component, ...props }) {
  return (
    <Component size={19} strokeWidth={1.7} aria-hidden="true" {...props} />
  );
}
function PageHeading({ eyebrow, title, description, children }) {
  return (
    <div className="studio-page-heading">
      <div>
        {eyebrow && <p className="studio-eyebrow">{eyebrow}</p>}
        <h1 tabIndex={-1}>{title}</h1>
        {description && <p>{description}</p>}
      </div>
      {children}
    </div>
  );
}
function StyleSwatch({ style, compact = false }) {
  return (
    <div className={"style-banner " + (compact ? "compact" : "")}>
      <img
        src={`${import.meta.env.BASE_URL}style-banners/${style.id}.png`}
        alt={`${styleName(style)} · ${styleTag(style)}`}
        loading="lazy"
      />
      {compact && (
        <div>
          <b>{styleName(style)}</b>
          <span>{styleTag(style)}</span>
        </div>
      )}
    </div>
  );
}

function ProjectCards({ projects, onOpen }) {
  return (
    <div className="studio-projects">
      {projects.map((p) => {
        const v =
          p.versions.find((v) => v.id === p.versionId) || p.versions.at(-1);
        const cover =
          v?.candidates.find((c) => c.id === p.selected) || v?.candidates[0];
        return (
          <button
            key={p.id}
            onClick={() => onOpen(p.id)}
            className="project-card"
          >
            {cover ? (
              <img src={assetUrl(cover)} alt={p.title} />
            ) : (
              <div className="project-placeholder">
                <Icon as={Image} />
              </div>
            )}
            <div>
              <b>{p.title}</b>
              <span>
                {versionCount(p.versions.length)}
                <Icon as={ArrowRight} size={16} />
              </span>
            </div>
          </button>
        );
      })}
    </div>
  );
}
/* Labs（T38）：应用库首页列出可运行的功能，画板「封装为应用」发布的功能标为「画板发布」。 */
function FunctionList({ api }) {
  const { workflows, start, loading } = api;
  return (
    <section className="studio-section labs-functions">
      <div className="section-heading">
        <h2>可用功能</h2>
        <button className="studio-text-button" onClick={() => labsNavigate("canvas")}>在专业工作台发布新功能<Icon as={ArrowRight} size={15} /></button>
      </div>
      {loading && !workflows.length ? <p className="studio-muted">正在读取功能…</p> :
        <div className="labs-function-grid">{workflows.map((w) => {
          const latest = w.versions.at(-1);
          const builtin = Object.hasOwn(workflowNames, w.id);
          return (
            <button key={w.id} onClick={() => start({ workflowId: w.id, version: latest.version, inputs: {}, definition: latest })}>
              <span className="labs-function-tag">{builtin ? "内置" : "画板发布"}</span>
              <b>{workflowName(w)}</b>
              <small>{builtin ? "版本 " + latest.version : "版本 " + latest.version + " · " + (latest.fields?.length || 0) + " 个输入"}</small>
            </button>
          );
        })}</div>}
    </section>
  );
}
function HomePage({ api }) {
  const { state, start, navigate } = api;
  return (
    <>
      <section className="studio-welcome">
        <PageHeading
          eyebrow={tr("YOUR DESIGN SPACE", "设计工作室")}
          title={tr("Turn your ideas into your next design.", "让想法，成为下一份好设计。")}
          description={tr("Start with a brief, choose a style, and refine the direction you like.", "从需求出发，选择风格，再把喜欢的方向慢慢打磨好。")}
        />
        <div className="studio-inline-actions">
          <button className="studio-primary" onClick={() => start()}>
            <Icon as={Plus} />
            {tr("Start designing", "开始创作")}
          </button>
          <button
            className="studio-secondary"
            onClick={() => navigate("templates")}
          >
            <Icon as={LayoutTemplate} />
            {tr("Browse style templates", "浏览风格模板")}
          </button>
        </div>
      </section>
      {embedded && <FunctionList api={api} />}
      <section className="studio-section">
        <div className="section-heading">
          <h2>{tr("What would you like to make?", "你想做什么？")}</h2>
          <span>{tr("Choose a format to open its creation page.", "选择类型，进入独立创作页面")}</span>
        </div>
        <div className="studio-format-launchers">
          {formats.map((f) => (
            <button key={f.id} onClick={() => start({ format: f.id })}>
              <span className="icon-tile">
                <Icon as={formatIcons[f.id]} size={25} />
              </span>
              <b>{formatName(f)}</b>
              <small>{formatHint(f)}</small>
              <Icon as={ArrowUpRight} size={16} />
            </button>
          ))}
        </div>
      </section>
      <section className="studio-section">
        <div className="section-heading">
          <h2>{tr("Recent work", "最近作品")}</h2>
          <button
            className="studio-text-button"
            onClick={() => navigate("projects")}
          >
            {tr("All projects", "全部作品")}
            <Icon as={ArrowRight} size={15} />
          </button>
        </div>
        {state.projects.length ? (
          <ProjectCards
            projects={state.projects.slice(0, 3)}
            onOpen={(id) => navigate("edit", id)}
          />
        ) : (
          <div className="studio-empty">
            <Icon as={FolderOpen} size={36} />
            <h3>{tr("Your first design starts with an idea", "第一份作品，从一个想法开始")}</h3>
            <p>{tr("Your designs will appear here after generation.", "完成生成后，你的作品会出现在这里。")}</p>
          </div>
        )}
      </section>
    </>
  );
}
function TemplatesPage({ api }) {
  const [filter, setFilter] = useState("全部"),
    [search, setSearch] = useState(""),
    [selected, setSelected] = useState("auto");
  const chosen = findStyle(selected),
    filtered = styles.filter(
      (s) =>
        (filter === "全部" || s.category === filter) &&
        [styleName(s), styleTag(s)].join(" ").toLocaleLowerCase().includes(search.trim().toLocaleLowerCase()),
    );
  return (
    <>
      <PageHeading
        eyebrow={tr("STYLE LIBRARY", "风格库")}
        title={tr("Style templates", "风格模板")}
        description={tr("Explore lighting, color, and texture to find a style for this design.", "从光影、配色和质感出发，找到适合这次创作的氛围。")}
      />
      <div className="template-toolbar">
        <div className="studio-filters" aria-label={tr("Style categories", "风格分类")}>
          {Object.keys(categories).map((f) => (
            <button
              key={f}
              aria-pressed={filter === f}
              onClick={() => setFilter(f)}
            >
              {tr(categories[f], f)}
            </button>
          ))}
        </div>
        <label className="studio-search">
          <Icon as={Search} size={17} />
          <input
            aria-label={tr("Search styles", "搜索风格")}
            placeholder={tr("Search styles", "搜索风格")}
            value={search}
            onChange={(e) => setSearch(e.target.value)}
          />
        </label>
      </div>
      <div className="studio-template-grid">
        {filtered.map((s) => (
          <button
            key={s.id}
            className={"style-card " + (selected === s.id ? "selected" : "")}
            aria-pressed={selected === s.id}
            onClick={() => setSelected(s.id)}
          >
            <StyleSwatch style={s} />
            <div className="style-card-caption">
              <div>
                <b>{styleName(s)}</b>
                <small>{styleTag(s)}</small>
              </div>
              {selected === s.id && <Icon as={Check} />}
            </div>
          </button>
        ))}
      </div>
      {!filtered.length && (
        <div className="studio-empty">
          <Icon as={Search} size={32} />
          <h3>{tr("No matching styles", "没有找到匹配的风格")}</h3>
          <button
            className="studio-secondary"
            onClick={() => {
              setSearch("");
              setFilter("全部");
            }}
          >
            {tr("Clear filters", "清除筛选")}
          </button>
        </div>
      )}
      <div className="template-selection">
        <div>
          <span>{tr("Selected style", "已选风格")}</span>
          <b>{styleName(chosen)}</b>
          <small>{styleTag(chosen)}</small>
        </div>
        <button
          className="studio-primary"
          onClick={() => api.start({ style: selected })}
        >
          {tr("Create with this style", "使用此风格创作")}
          <Icon as={ArrowRight} />
        </button>
      </div>
    </>
  );
}
function CreatePage({ api, draft }) {
  const {
    workflows,
    loading,
    pending,
    state,
    updateDraft,
    submit,
    setError,
    navigate,
  } = api;
  const [uploading, setUploading] = useState(false);
  const firstInput = useRef(null);
  const workflow = workflows.find((w) => w.id === draft.workflowId);
  const liveDefinition = workflow?.versions.find(
    (v) => v.version === draft.version,
  );
  const definition =
    liveDefinition ||
    draft.definition ||
    (draft.workflowId === "visual-generate"
      ? {
          fields: [
            {
              key: "main.brief",
              label: "创作需求",
              type: "text",
              required: true,
            },
            {
              key: "main.refs",
              label: "参考图片",
              type: "image",
              required: false,
            },
          ],
        }
      : draft.workflowId === "visual-refine"
        ? {
            fields: [
              {
                key: "main.instruction",
                label: "修改意见",
                type: "text",
                required: true,
              },
              {
                key: "main.image",
                label: "原图",
                type: "image",
                required: true,
              },
            ],
          }
        : null);
  useEffect(() => {
    if (
      liveDefinition &&
      JSON.stringify(liveDefinition) !== JSON.stringify(draft.definition)
    )
      updateDraft(draft.id, { definition: liveDefinition });
  }, [liveDefinition, draft.id, draft.definition, updateDraft]);
  const isGenerate = draft.workflowId === "visual-generate";
  const blocked = uploading || pending || !!state.task;
  const patch = (values) => updateDraft(draft.id, values);
  const setInput = (key, value) =>
    updateDraft(draft.id, (current) => ({
      inputs: { ...current.inputs, [key]: value },
    }));

  async function upload(key, file) {
    if (!file) return;
    setUploading(true);
    try {
      if (!file.type.startsWith("image/")) throw new Error(tr("Choose an image file.", "请选择图片文件"));
      if (file.size > 20 * 1024 * 1024)
        throw new Error(tr("Choose an image no larger than 20 MB.", "图片太大，请选择 20 MB 以内的图片。"));
      setInput(key, await (file.type==='image/png'?readOriginalPNG(file,Infinity):fileToDataURL(file)));
    } catch (e) {
      setError(e.message);
    } finally {
      setUploading(false);
    }
  }
  function generate(e) {
    e.preventDefault();
    if (!definition || blocked) return;
    const inputs = {};
    for (const f of definition.fields) {
      const value = draft.inputs[f.key] ?? f.default;
      if (
        f.required &&
        (value === undefined ||
          value === null ||
          (typeof value === "string" && !value.trim()))
      ) {
        setError(tr(`Enter ${fieldLabel(f)}.`, `请填写${fieldLabel(f)}。`));
        return;
      }
      if (value !== undefined && value !== "") inputs[f.key] = value;
    }
    if (isGenerate)
      inputs["main.brief"] = composeBrief(inputs["main.brief"] || "", draft);
    submit({
      workflowId: draft.workflowId,
      version: draft.version,
      inputs,
      draftId: draft.id,
      title: draftName(draft, getLang()),
      operation: "生成方案",
    });
  }
  return (
    <>
      <PageHeading
        eyebrow={tr("NEW DESIGN", "新设计")}
        title={tr("Create a design", "创建作品")}
        description={tr("Describe what you need and choose a visual direction. After generation, you can continue in the editor.", "填写需求、确定视觉方向，生成后再进入作品编辑。")}
      >
        <span className="studio-badge">
          <Icon as={FileText} size={14} />
          {tr("Inputs and reference images are autosaved", "输入与参考图自动保留")}
        </span>
      </PageHeading>
      <form className="studio-create-grid" onSubmit={generate}>
        <div className="studio-create-main">
          <section className="studio-panel">
            <div className="panel-heading">
              <span>01</span>
              <h2>{tr("Design brief", "创作需求")}</h2>
            </div>
            <label htmlFor="design-title">
              {tr("Project name", "作品名称")}<span className="optional">{tr("Optional", "可选")}</span>
            </label>
            <input
              ref={firstInput}
              id="design-title"
              placeholder={draftName({ ...draft, title: "" }, getLang())}
              maxLength={80}
              value={draft.title}
              onChange={(e) => patch({ title: e.target.value })}
            />
            <label htmlFor="workflow">{tr("Workflow", "创作功能")}</label>
            <select
              id="workflow"
              disabled={loading || uploading || pending}
              value={draft.workflowId}
              onChange={(e) => {
                const w = workflows.find((w) => w.id === e.target.value);
                patch({
                  workflowId: w.id,
                  version: w.versions.at(-1).version,
                  inputs: {},
                  definition: w.versions.at(-1),
                });
              }}
            >
              {loading || !workflows.length ? (
                <option value={draft.workflowId}>
                  {draft.workflowId === "visual-generate"
                    ? tr("Generate key visual concepts", "生成主视觉方案")
                    : draft.workflowId === "visual-refine"
                      ? tr("Refine the key visual", "修改主视觉")
                      : tr("Saved workflow", "已保存的创作功能")}
                </option>
              ) : (
                workflows.map((w) => (
                  <option key={w.id} value={w.id}>
                    {workflowName(w)}
                  </option>
                ))
              )}
            </select>
            {workflow?.versions.length > 1 && (
              <>
                <label htmlFor="workflow-version">{tr("Workflow version", "功能版本")}</label>
                <select
                  id="workflow-version"
                  value={draft.version}
                  onChange={(e) =>
                    patch({
                      version: Number(e.target.value),
                      inputs: {},
                      definition: workflow.versions.find(
                        (v) => v.version === Number(e.target.value),
                      ),
                    })
                  }
                >
                  {workflow.versions.map((v) => (
                    <option key={v.version} value={v.version}>
                      {tr(`Version ${v.version}`, `版本 ${v.version}`)}
                    </option>
                  ))}
                </select>
              </>
            )}
            {!loading && !definition && (
              <p role="status">
                {tr("This workflow is temporarily unavailable. Choose another workflow or reconnect to the service.", "暂时无法使用这个功能，请选择其他功能或重新连接服务。")}
              </p>
            )}
            {definition?.fields
              .filter((f) => f.type === "text")
              .map((f) => (
                <div key={f.key}>
                  <label htmlFor={"field-" + f.key}>
                    {fieldLabel(f)}
                    {!f.required && <span className="optional">{tr("Optional", "可选")}</span>}
                  </label>
                  <textarea
                    id={"field-" + f.key}
                    required={f.required}
                    maxLength={
                      f.key.endsWith(".instruction")
                        ? 2000
                        : isGenerate
                          ? 3000
                          : 4000
                    }
                    rows={6}
                    value={draft.inputs[f.key] ?? f.default ?? ""}
                    onChange={(e) => setInput(f.key, e.target.value)}
                    placeholder={
                      f.key.endsWith(".instruction")
                        ? tr("Example: keep the subject and change the background to deep blue.", "例如：保留主体，背景改为深蓝色。")
                        : tr("Describe the purpose, theme, required copy, and the feeling you want to convey.", "写下用途、主题、需要出现的文案，以及希望传达的感觉。")
                    }
                  />
                </div>
              ))}
          </section>
          {definition?.fields.some((f) => f.type === "image") && (
            <section className="studio-panel">
              <div className="panel-heading">
                <span>02</span>
                <h2>{tr("References and assets", "参考与素材")}</h2>
              </div>
              {definition.fields
                .filter((f) => f.type === "image")
                .map((f) => {
                  const value = draft.inputs[f.key];
                  return (
                    <div className="upload-field" key={f.key}>
                      <label htmlFor={"upload-" + f.key}>
                        {fieldLabel(f)}
                        {!f.required && <span className="optional">{tr("Optional", "可选")}</span>}
                      </label>
                      <div className="studio-upload-box">
                        {value ? (
                          <>
                            <img
                              src={
                                typeof value === "string"
                                  ? value
                                  : assetUrl({ id: value.fileId, ...value })
                              }
                              alt={tr(`${fieldLabel(f)} preview`, `${fieldLabel(f)}预览`)}
                            />
                            <button
                              type="button"
                              disabled={uploading}
                              className="studio-secondary"
                              onClick={() => setInput(f.key, undefined)}
                            >
                              <Icon as={X} size={16} />
                              {tr("Remove image", "移除图片")}
                            </button>
                          </>
                        ) : (
                          <>
                            <Icon as={ImagePlus} size={30} />
                            <b>{tr("Upload an image for reference", "上传图片作为创作参考")}</b>
                            <small>{tr("Up to 20 MB per image · autosaved", "图片不超过 20 MB · 自动保留")}</small>
                          </>
                        )}
                        <label
                          className="studio-upload-button"
                          htmlFor={"upload-" + f.key}
                        >
                          {uploading
                            ? tr("Preparing image…", "正在准备图片…")
                            : value
                              ? tr("Replace image", "替换图片")
                              : tr("Choose image", "选择图片")}
                        </label>
                        <input
                          className="studio-file-input"
                          id={"upload-" + f.key}
                          aria-label={fieldLabel(f)}
                          type="file"
                          accept="image/*"
                          disabled={uploading}
                          onChange={(e) => {
                            upload(f.key, e.target.files[0]);
                            e.target.value = "";
                          }}
                        />
                      </div>
                    </div>
                  );
                })}
              {isGenerate && (
                <>
                  <label htmlFor="reference-use">{tr("How to use the reference", "参考图用途")}</label>
                  <select
                    id="reference-use"
                    value={draft.reference}
                    disabled={
                      !definition.fields.some(
                        (f) => f.type === "image" && draft.inputs[f.key],
                      )
                    }
                    onChange={(e) => patch({ reference: e.target.value })}
                  >
                    <option value="inspiration">{tr("Draw on color and style", "借鉴色彩与风格")}</option>
                    <option value="layout">{tr("Draw on composition and layout", "借鉴构图与布局")}</option>
                    <option value="subject">{tr("Preserve the subject’s features", "保留主体特征")}</option>
                  </select>
                  <p className="studio-help">
                    {tr("Applies once you upload a reference. How closely it is matched varies with the result.", "上传参考图后生效，具体还原程度以生成结果为准。")}
                  </p>
                </>
              )}
            </section>
          )}
        </div>
        <aside className="studio-create-options">
          {isGenerate && (
            <section className="studio-panel">
              <div className="panel-heading">
                <span>03</span>
                <h2>{tr("Visual direction", "视觉方向")}</h2>
              </div>
              <label>{tr("Format", "创作类型")}</label>
              <div className="format-options">
                {formats.map((f) => (
                  <button
                    type="button"
                    key={f.id}
                    aria-pressed={draft.format === f.id}
                    onClick={() => patch({ format: f.id })}
                  >
                    <Icon as={formatIcons[f.id]} />
                    {formatName(f)}
                  </button>
                ))}
              </div>
              <p className="studio-help">{tr("Guides composition without setting pixel dimensions.", "控制构图倾向，不指定输出像素尺寸。")}</p>
              <label htmlFor="style-select">{tr("Style", "风格")}</label>
              <select
                id="style-select"
                value={draft.style}
                onChange={(e) => patch({ style: e.target.value })}
              >
                {styles.map((s) => (
                  <option key={s.id} value={s.id}>
                    {styleName(s)} · {styleTag(s)}
                  </option>
                ))}
              </select>
              <StyleSwatch style={findStyle(draft.style)} compact />
            </section>
          )}
          <section className="studio-panel create-submit">
            <h2>{tr("Ready to bring your idea to life?", "准备好，让想法成形")}</h2>
            <p>
              {isGenerate
                ? tr("Generate three directions and pick one to refine.", "一次生成三个方向，选中喜欢的方案后可继续修改。")
                : tr("Run the selected workflow, then continue in the editor.", "根据当前功能生成结果，完成后进入作品编辑。")}
            </p>
            <button
              type="submit"
              className="studio-primary"
              disabled={blocked || !definition}
            >
              <Icon
                as={uploading || pending ? LoaderCircle : Sparkles}
                className={uploading || pending ? "spin" : ""}
              />
              {uploading
                ? tr("Preparing image", "正在准备图片")
                : pending
                  ? tr("Submitting", "正在提交")
                  : isGenerate
                    ? tr("Generate three directions", "生成三个方向")
                    : tr("Generate", "开始生成")}
            </button>
            {state.task ? (
              <button
                type="button"
                className="studio-text-button"
                onClick={() => navigate("edit", state.task.projectId)}
              >
                {tr("View the design in progress", "已有创作进行中，查看进度")}
                <Icon as={ArrowRight} size={16} />
              </button>
            ) : (
              <small>{tr("This usually takes under a minute. You can leave this page while it runs.", "通常需要几十秒，离开页面不会中断生成。")}</small>
            )}
          </section>
        </aside>
      </form>
    </>
  );
}
function ProjectsPage({ api }) {
  const [query, setQuery] = useState("");
  const projects = api.state.projects.filter((p) =>
    p.title.includes(query.trim()),
  );
  return (
    <>
      <PageHeading
        eyebrow={tr("YOUR COLLECTION", "作品集")}
        title={tr("My projects", "我的作品")}
        description={tr("Generated work is saved here automatically. Open a project to edit it or see earlier versions.", "生成的作品自动保存在这里，打开即可继续修改、查看历史版本。")}
      >
        <button className="studio-primary" onClick={() => api.start()}>
          <Icon as={Plus} />
          {tr("New project", "新建作品")}
        </button>
      </PageHeading>
      <section className="studio-section">
        <div className="section-heading">
          <h2>{tr("Generated projects", "已生成作品")}</h2>
          <label className="studio-search">
            <Icon as={Search} size={17} />
            <input
              aria-label={tr("Search projects", "搜索作品")}
              placeholder={tr("Search by project name", "搜索作品名称")}
              value={query}
              onChange={(e) => setQuery(e.target.value)}
            />
          </label>
        </div>
        {projects.length ? (
          <ProjectCards
            projects={projects}
            onOpen={(id) => api.navigate("edit", id)}
          />
        ) : (
          <div className="studio-empty">
            <Icon as={FolderOpen} size={36} />
            <h3>{query ? tr("No matching projects", "没有匹配的作品") : tr("No projects yet", "这里还没有作品")}</h3>
            <p>
              {query
                ? tr("Try a different search term.", "试试其他关键词。")
                : tr("Start designing and your results will be saved here.", "开始创作，生成的结果将保存在这里。")}
            </p>
          </div>
        )}
      </section>
    </>
  );
}
function ImageProgress({ operation, status, submitting, hasImage = false }) {
  const label = submitting
    ? tr("Submitting your design", "正在提交创作")
    : status === "queued"
      ? tr("Queued and starting soon", "已进入队列，即将开始")
      : operation === "终稿强化"
        ? tr("Enhancing image details", "正在强化画面细节")
        : operation === "修改结果"
          ? tr("Applying your changes", "正在应用你的修改")
          : tr("Generating your design concepts", "正在生成你的方案");
  return (
    <div className={`image-progress${hasImage ? " image-progress-overlay" : ""}`} role="status" aria-live="polite">
      <div className="image-progress-colors" aria-hidden="true" />
      <div className="image-progress-caption">
        <Icon as={Sparkles} size={28} />
        <strong>{label}</strong>
        <span>{hasImage ? tr("The new version will appear here. The original will be kept.", "新版本将在这里呈现，原图会保留。") : tr("Your design will appear here when it’s ready.", "让灵感慢慢成形，完成后会在这里呈现。")}</span>
        <small>{tr("You can leave this page while the task runs.", "可离开页面，任务将继续")}</small>
      </div>
    </div>
  );
}
function EditorPage({ api, project, id }) {
  const { state, job, pending, submit, updateProject, navigate } = api;
  const instruction = project?.instruction || "";
  const setInstruction = (value) => updateProject(id, { instruction: value });
  const task = state.task?.projectId === id ? state.task : null;
  const version =
    project?.versions.find((v) => v.id === project.versionId) ||
    project?.versions.at(-1);
  const selected =
    version?.candidates.find((c) => c.id === project.selected) ||
    version?.candidates[0];
  const busy = pending || !!state.task;
  const [submittingOperation, setSubmittingOperation] = useState(null);
  const imageBusy = !!task || !!submittingOperation;
  const progress = imageBusy ? <ImageProgress operation={task?.operation || submittingOperation} status={job?.id === task?.id ? job?.status : null} submitting={!!submittingOperation && !task} hasImage={!!selected} /> : null;
  async function refine(operation, text) {
    if (busy) return;
    setSubmittingOperation(operation);
    try { await submit({
      workflowId: "visual-refine",
      version: 1,
      inputs: { "main.image": assetSource(selected), "main.instruction": text },
      projectId: project.id,
      title: project.title,
      operation,
    }); } finally { setSubmittingOperation(null); }
  }
  return (
    <>
      <div className="editor-breadcrumb">
        <button
          className="studio-text-button"
          onClick={() => navigate("projects")}
        >
          <Icon as={ArrowLeft} size={16} />
          {tr("My projects", "我的作品")}
        </button>
        <span>/</span>
        <span>{tr("Edit design", "作品编辑")}</span>
      </div>
      <PageHeading
        title={project?.title || task?.title || tr("Edit design", "作品编辑")}
        description={tr("Choose a concept to refine. Enhance the final image once you’ve settled on a direction.", "选择一个方案，继续修改；确认方向后，再完成终稿强化。")}
      >
        {selected && (
          <a
            className="studio-secondary"
            href={selected.svgUrl ? assetUrl({url:selected.svgUrl})+'?download=1' : assetUrl(selected)}
            download={selected.svgUrl ? 'vectorized.svg' : undefined}
            target="_blank"
            rel="noreferrer"
          >
            <Icon as={Download} />
            {selected.svgUrl ? tr("Download SVG", "下载 SVG") : tr("Open or save the original", "打开原图 / 保存")}
          </a>
        )}
      </PageHeading>
      {!selected ? (
        <div className="studio-empty editor-empty" aria-busy={imageBusy}>
          {progress}
          {!imageBusy && <>
          <Icon as={task ? Image : AlertCircle} size={40} />
          <h3>{task ? tr("Your designs will appear here", "你的方案即将出现在这里") : tr("No designs to edit yet", "暂时没有可编辑的方案")}</h3>
          <p>
            {task
              ? tr("When generation finishes, choose a direction to continue.", "生成完成后，选择喜欢的方向继续创作。")
              : tr("Generation is incomplete. Return to the creation page to retry with your saved inputs.", "生成未完成，返回创作页面即可保留输入并重试。")}
          </p>
          <button
            className="studio-secondary"
            onClick={() => api.start()}
          >
            {tr("Back to creation", "返回创作")}
          </button>
          </>}
        </div>
      ) : (
        <div className="studio-editor-grid">
          <section className="editor-canvas">
            <div className="editor-preview" aria-busy={imageBusy}>
              {progress}
              <img
                src={assetUrl(selected)}
                alt={selected.title || tr("Currently selected design", "当前选中的方案")}
              />
            </div>
            <div className="editor-candidates" aria-label={tr("Choose a concept", "选择方案")}>
              {version.candidates.map((c, i) => (
                <button
                  key={c.id}
                  disabled={imageBusy}
                  aria-pressed={selected.id === c.id}
                  onClick={() => updateProject(id, { selected: c.id })}
                >
                  <img src={assetUrl(c)} alt="" />
                  <span>{tr(`Concept ${i + 1}`, `方案 ${i + 1}`)}</span>
                  {selected.id === c.id && <Icon as={Check} size={14} />}
                </button>
              ))}
            </div>
            <section className="version-timeline" aria-label={tr("Version history", "历史版本")}>
              <div className="section-heading">
                <h2>
                  <Icon as={History} size={17} /> {tr("Version history", "历史版本")}
                </h2>
                <span>{versionCount(project.versions.length)} · {tr('Select to switch', '点击切换')}</span>
              </div>
              <div className="version-thumbnails">
                {project.versions.map((v, i) => (
                  <button
                    key={v.id}
                    disabled={imageBusy}
                    aria-pressed={version.id === v.id}
                    onClick={() =>
                      updateProject(id, {
                        versionId: v.id,
                        selected: v.candidates[0].id,
                      })
                    }
                  >
                    <img src={assetUrl(v.candidates[0])} alt="" />
                    <span>
                      <b>{tr(`Version ${i + 1}`, `版本 ${i + 1}`)}</b>
                      <small>{versionLabel(v.label)}</small>
                    </span>
                    {version.id === v.id && <Icon as={Check} size={14} />}
                  </button>
                ))}
              </div>
            </section>
          </section>
          <aside className="editor-tools">
            <form
              className="studio-panel"
              onSubmit={(e) => {
                e.preventDefault();
                if (instruction.trim()) refine("修改结果", instruction.trim());
              }}
            >
              <div className="tool-heading">
                <span className="icon-tile">
                  <Icon as={PencilLine} />
                </span>
                <div>
                  <h2>{tr("Refine with feedback", "按意见修改")}</h2>
                  <p>{tr("Apply changes to the selected design", "基于当前选中的方案调整")}</p>
                </div>
              </div>
              <label htmlFor="edit-instruction">{tr("What would you like to change?", "你想修改什么？")}</label>
              <textarea
                id="edit-instruction"
                rows={6}
                value={instruction}
                maxLength={2000}
                required
                onChange={(e) => setInstruction(e.target.value)}
                placeholder={tr("Example: keep the subject, change the background to deep blue, and make the title stand out.", "例如：保留主体，把背景改为深蓝色，让标题更醒目。")}
              />
              <button
                type="submit"
                className="studio-primary"
                disabled={busy || !instruction.trim()}
              >
                <Icon as={WandSparkles} />
                {tr("Apply changes", "应用修改")}
              </button>
              <p className="studio-help">
                {tr("Each edit creates a new version. You can switch back to the original at any time.", "每次修改另存为新版本，可随时切回原方案。")}
              </p>
            </form>
            <section className="studio-panel polish-panel">
              <div className="tool-heading">
                <span className="icon-tile">
                  <Icon as={Sparkles} />
                </span>
                <div>
                  <h2>{tr("Final enhancement", "终稿强化")}</h2>
                  <p>{tr("The final step once you’ve chosen a direction", "方向确认后的最后一步")}</p>
                </div>
              </div>
              <p>{tr("Polish details and textures so the overall style feels more consistent.", "优化画面细节与材质表现，让整体风格更加统一。")}</p>
              <button
                className="studio-secondary"
                disabled={busy}
                onClick={() => refine("终稿强化", FINAL_POLISH_PROMPT)}
              >
                <Icon as={Sparkles} />
                {tr("Enhance selected design", "强化当前方案")}
              </button>
            </section>
            {state.task && !task && (
              <p className="studio-help">
                {tr("Another project is running. You can edit this one when it finishes.", "另一份作品正在生成，完成后即可修改。")}
              </p>
            )}
          </aside>
        </div>
      )}
    </>
  );
}
export default function Studio({ active }) {
  const lang = useLang();
  const api = useStudio(active);
  const { state, route, navigate, start, error, storageError, setError } = api;
  const shell = useRef(null);
  const { page, id } = route;
  const draft = state?.drafts.find((d) => d.id === id),
    project = state?.projects.find((p) => p.id === id);
  useLayoutEffect(() => {
    if (!active) return;
    shell.current?.scrollTo({ top: 0 });
    shell.current?.querySelector("h1")?.focus({ preventScroll: true });
  }, [page, id, active, !!state]);
  const title = {
    home: tr("Home", "首页"),
    create: tr("Create a design", "创建作品"),
    templates: tr("Style templates", "风格模板"),
    projects: tr("My projects", "我的作品"),
    edit: tr("Edit design", "作品编辑"),
  }[page];
  if (!state)
    return (
      <div className="studio-loading" role="status">
        <Icon as={LoaderCircle} className="spin" />
        {tr("Opening Studio…", "正在打开工作室…")}
      </div>
    );
  /* Labs（T38）：嵌入 Labs 时这里是「应用库」，导航用 Labs 工具栏，不再显示自己的侧栏、语言切换与页脚。 */
  const labsBar = embedded && (
    <header className="studio-labs-bar">
      <div><h1 className="studio-labs-title">应用库</h1><small>{tr("", "画板发布的功能与内置创作流程，结果可存入项目素材。")}</small></div>
      <nav aria-label="应用库分区">
        {[["home", "首页"], ["templates", "风格模板"], ["projects", "我的作品"]].map(([key, label]) => (
          <a key={key} href={"#studio/" + key} aria-current={page === key || (key === "projects" && page === "edit") ? "page" : undefined}>{label}</a>
        ))}
      </nav>
      <button className="studio-primary" onClick={() => start()}><Icon as={Plus} />开始创作</button>
    </header>
  );
  return (
    <div className={"studio" + (embedded ? " studio-embedded" : "")}>
      {!embedded && <aside className="studio-sidebar">
        <a href="#studio/home" className="studio-brand">
          <span>sea</span>Design Studio
        </a>
        <button className="studio-primary" onClick={() => start()}>
          <Icon as={Plus} />
          {tr("Start designing", "开始创作")}
        </button>
        <nav aria-label={tr("Studio navigation", "工作室导航")}>
          {[
            ["home", Home, tr("Home", "首页")],
            ["templates", LayoutTemplate, tr("Style templates", "风格模板")],
            ["projects", FolderOpen, tr("My projects", "我的作品")],
          ].map(([key, Component, label]) => (
            <a
              key={key}
              href={"#studio/" + key}
              aria-current={
                page === key || (key === "projects" && page === "edit")
                  ? "page"
                  : undefined
              }
            >
              <Icon as={Component} />
              {label}
            </a>
          ))}
        </nav>
        <div className="studio-sidebar-bottom">
          <button className="studio-text-button" type="button" onClick={toggleLang} title={t('btn.language')} aria-label={t('btn.language')}>
            <Icon as={Languages} size={16} /> {lang === 'en' ? 'EN' : '中文'}
          </button>
          <span>{tr("Advanced tools", "专业工具")}</span>
          <a href="#canvas">
            <Icon as={Network} />
            {tr("Workflow canvas", "节点画布")}
            <Icon as={ArrowUpRight} size={15} />
          </a>
          <small>{tr("Build your own design workflow", "搭建自己的设计工作流")}</small>
        </div>
      </aside>}
      <div className="studio-shell" ref={shell}>
        {labsBar}
        <main className="studio-main">
          {(error || storageError) && (
            <div className="studio-error" role="alert">
              <Icon as={AlertCircle} />
              <div title={error || storageError}>
                {uiError(error || storageError)}
                {error && (
                  <button
                    className="studio-text-button"
                    onClick={api.refreshWorkflows}
                  >
                    {tr("Reconnect to service", "重新连接服务")}
                  </button>
                )}
              </div>
              {error && (
                <button aria-label={tr("Dismiss error", "关闭错误")} onClick={() => setError("")}>
                  <Icon as={X} />
                </button>
              )}
            </div>
          )}
          {page === "home" ? (
            <HomePage api={api} />
          ) : page === "templates" ? (
            <TemplatesPage api={api} />
          ) : page === "projects" ? (
            <ProjectsPage api={api} />
          ) : page === "create" && draft ? (
            <CreatePage key={draft.id} api={api} draft={draft} />
          ) : page === "create" ? (
            <div className="studio-loading" role="status">{tr("Restoring your draft…", "正在恢复创作内容…")}</div>
          ) : (
            <EditorPage key={id} api={api} project={project} id={id} />
          )}
        </main>
        {!(page === "edit" && (state.task?.projectId === id || api.pending || state.lastCompleted?.projectId === id)) && <div className="studio-status-dock" role="status" aria-live="polite">
          {state.task || api.pending ? (
            <button
              onClick={() =>
                state.task && navigate("edit", state.task.projectId)
              }
              disabled={!state.task}
            >
              <Icon as={LoaderCircle} className="spin" />
              <span>
                {api.pending
                  ? tr("Submitting your design", "正在提交创作")
                  : state.task.operation === "生成方案"
                    ? tr("Generating concepts", "正在生成方案")
                    : state.task.operation === "终稿强化"
                      ? tr("Enhancing details", "正在强化细节")
                      : tr("Applying changes", "正在应用修改")}
              </span>
              <small>{tr("You can leave this page while the task runs.", "可离开页面，任务将继续")}</small>
              <Icon as={ArrowUpRight} size={16} />
            </button>
          ) : state.lastCompleted ? (
            <button
              onClick={() => navigate("edit", state.lastCompleted.projectId)}
            >
              <Icon as={Check} />
              <span>{tr("Design complete", "创作已完成")}</span>
              <small>{tr("View project", "查看作品")}</small>
              <Icon as={ArrowUpRight} size={16} />
            </button>
          ) : null}
        </div>}
        {!embedded && <footer className="studio-footer">
          Sea Design Studio<span>{tr("Create in your own direction.", "创作，自有方向。")}</span>
        </footer>}
      </div>
    </div>
  );
}
