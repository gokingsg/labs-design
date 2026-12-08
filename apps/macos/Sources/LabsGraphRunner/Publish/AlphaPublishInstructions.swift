import LabsGraphCore

/// Source copy: apps/node-canvas/{shared,server}/alpha-publish.js. These strings are
/// the handoff artifact, not instructions executed by Labs Design.
enum AlphaPublishInstructions {
    static let dependencies = [
        "slideSkeletons": "六个 PPT 关键页的结构骨架；若接口要求由前端传入，从项目已有实现取得。",
        "styleLibrary": "PPT 风格库及其许可；沿用线上或项目已有资源，不导出文档正文。",
        "keyLayouts": "关键页与整套版式的对应关系；从目标工作流或项目已有实现读取。",
        "slideDocument": "预览及离线 HTML 的组装规则；按工作流实际返回结构实现。",
        "palette": "浏览器本地五色取色逻辑；只交接能力定义，不携带当前图片或色板结果。",
    ]

    static func recipes(_ definitions: Set<String>) -> JSONValue {
        var result: [String: JSONValue] = [
            "graph": "manifest.edges 的 from/fromPort/to/toPort 是真实连线。相同输出供多个下游共享，不能重复运行共享上游。",
            "inputs": "文字、参考图、Logo、附件等由网站用户在运行时填写或上传，不使用画布里已有的内容作为默认值。文件分别上传到实际调用的目标 workflow，不假定跨 workflow 文件权限通用。",
            "auth": "通过 Alpha 链接读取最新发布信息。使用用户 Web App 接口及登录态（webapp=true、credentials:include）；检查运行权限用 /webapi/app/workflows/<id>，不用管理接口。403 WORKFLOW_APP_DISABLED 与无权限分别处理。",
        ]
        if definitions.contains("prompt.creative") { result["creative"] = [
            "inputs": "brief 取实际 brief 连线的运行时输入，refs 取实际图片连线；design_mode 取 params.designMode。网站自行管理本用户创意历史，不继承画布旧历史。",
            "outputs": "prompt 端口对应 Alpha 的 m1_prompt。同一次优化的相同结果原样传给所有相连的 brief。用户主动选择换个切入点时才重新运行。",
        ] }
        if !definitions.isDisjoint(with: ["design.slideStyle", "design.slideStyleAuto"]) { result["slideStyle"] = [
            "inputs": "brief、refs、palette_json 来自对应端口。skel_*、style_* 等实际接口以线上最新发布定义为准；资源正文不在本框架中，按 resourceDependencies 从已有来源接入。",
            "outputs": "展示工作流返回的方向、关键页预览和配色，等待用户明确选用；选用本身不自动触发整套生成。",
        ] }
        if definitions.contains("design.presentation") { result["deck"] = [
            "inputs": "brief 取实际连线；page_count 默认取 params.pageCount；style 取用户本轮选用的上游方向。把 DESIGN.md、theme_css、page_notes、示范页、素材声明按最新线上接口传入。只在整套阶段同步转换示范页与 CSS 的 data-page/data-kind。",
            "outputs": "按线上输出展示最终页、审查意见及初稿对比。plan/review 兼容对象或 JSON 字符串；预览、下载时绑定本次真实素材。",
            "html": "960×540；预览用隔离 iframe，下载为包含本次页面、样式及用到图片的自包含 HTML。不得用画布旧结果作网站展示数据。",
        ] }
        if definitions.contains("design.palette") { result["palette"] = "浏览器本地提取五色，支持编辑主辅色；图片及色板值均在网站使用时产生，不包含在框架中。" }
        return .object(result)
    }

    static func task(_ manifest: JSONValue) -> String {
        func text(_ value: JSONValue?, _ key: String) -> String { value?[key]?.stringValue ?? "" }
        let nodes = manifest["nodes"]?.arrayValue ?? [], edges = manifest["edges"]?.arrayValue ?? []
        let byID = Dictionary(uniqueKeysWithValues: nodes.map { (text($0, "id"), $0) })
        func label(_ id: String) -> String { "\(text(byID[id], "ref"))「\(text(byID[id], "title"))」" }
        let project = manifest["project"]
        var lines = ["请在 Alpha 项目 \(text(project, "name"))（\(text(project, "id"))）搭建并上线“\(text(manifest, "name"))”的前端。",
                     "项目：\(text(project, "url"))", "", "先读取以下 Alpha 链接，核对各工作流最新已发布版本的开始输入、结束输出和文件接口；链接是接口定义的一手来源："]
        lines += (manifest["workflows"]?.arrayValue ?? []).map { "- \(text($0, "title"))：\(text($0, "url"))" }
        lines += ["", "请通过文件工具读取用户上传的 alpha-frontend-framework.json。该文件只包含功能框架：manifest 定义节点、端口、连线及运行设置，recipes 说明编排规则，resourceDependencies 声明静态依赖，不包含文件正文。只实现列出的节点和连线，不要求用户重新描述节点。不要把整份文件展开到聊天窗口。",
                  "", "节点与执行归属："]
        lines += nodes.map { n in
            "- \(label(text(n, "id")))：\(n["workflow"]?["url"]?.stringValue ?? "浏览器本地输入、计算或展示，无独立 Alpha 工作流。")"
        }
        lines += ["", "按以下端口传递数据（分支都必须保留）："]
        lines += edges.map { "- \(label(text($0, "from"))).\(text($0, "fromPort")) → \(label(text($0, "to"))).\(text($0, "toPort"))" }
        let fanouts = nodes.compactMap { node -> String? in
            let id = text(node, "id"), targets = edges.filter { text($0, "from") == id }
            guard targets.count > 1 else { return nil }
            return "- \(label(id))的同一次输出供 \(targets.map { label(text($0, "to")) }.joined(separator: "、")) 使用，不要在每个分支重复运行上游。"
        }
        if !fanouts.isEmpty { lines += ["", "共享结果："] + fanouts }
        let settings = nodes.compactMap { node -> String? in
            let detail: String
            switch text(node, "defId") {
            case "design.presentation": detail = "默认 \(Int(node["params"]?["pageCount"]?.doubleValue ?? 10)) 页"
            case "prompt.creative": detail = "设计模式 \(text(node["params"], "designMode"))"
            default: return nil
            }
            return "- \(label(text(node, "id")))：\(detail)。其余配置见本 JSON 的 manifest.nodes[].params。"
        }
        if !settings.isEmpty { lines += ["", "画布配置："] + settings }
        let selections = manifest["selections"]?.arrayValue ?? []
        if !selections.isEmpty {
            lines += ["", "人工选择步骤："] + selections.map {
                "- \(label(text($0, "afterNode")))返回方向后先展示候选与关键页预览，让用户明确选用。选用后由用户主动点击运行\(label(text($0, "beforeNode")))；不要自动挑第一项继续付费生成。"
            }
        }
        lines += ["", "实现要求（涉及某种节点的规则仅在本图含该节点时适用）：",
            "- 按连线取值，连线输入优先于节点内默认值；没有连线的输入转成页面表单。需求文字、图片等输入节点本身不调用模型。",
            "- 提示词优化的 prompt 对应 Alpha 输出 m1_prompt；将同一输出原样传给所有相连的 brief，不再额外改写、漏传或重复优化。",
            "- 引用图只能沿实际 refs/image 连线传递，不能因为节点共享文字就自动共享图像。每个目标工作流分别上传文件，不假定跨工作流文件引用通用。",
            "- 本框架没有导出原始需求、参考图、已生成内容、候选、历史或缓存。把这些值设计成网站运行时输入或输出，初始表单不填入画布旧数据。",
            "- 使用 Alpha 用户登录态与 Web App 接口（webapp=true），不嵌入 token，不连接用户电脑上的 localhost 服务。每次新运行读取最新已发布版本，不能运行 dev 或固定旧版本。",
            "- 使用流式事件显示真实状态，保留任务/运行记录并支持恢复；断流先查询原任务，不能自动重复提交付费生成。普通用户只需页面和工作流运行权限，不应被要求具备管理工作流的权限。",
            "- 工作流内部管理或加载的资源沿用线上来源。本框架只声明静态依赖，未携带骨架、风格库、图片或文件正文；如接口要求前端传入资源，从项目已有实现或配置取得，缺少来源时明确报告，不用虚构内容代替。",
            "- 把选中风格的 DESIGN.md、theme_css、page_notes、示范页和封面图片继续传到整套节点。整套 Alpha 入参的映射、data-page/data-kind 转换、素材顺序与离线HTML组装见 recipes。",
            "- 预览和下载必须绑定真实封面、Logo和内容图片；不要返回缺少图片变量的空白模板。提供最终页、审查意见及初稿对比，下载自包含 HTML。",
            "- 将生成的页面放进隔离预览，不授予页面脚本或同源权限。生成内容保留人工复核提示，不增加内容过滤或自动删改用户文字。",
            "- 使用现有工作流，不改动其提示词、模型、结构或已发布版本。不要自动运行付费工作流做测试；构建与夹具检查可以自行完成，真实联调由用户发起。",
            "- 网站沿用项目已有的访问范围和 Alpha 登录；检查网站、各工作流 Web App 是否启用，报告实际发布状态与访问链接，不能把构建上传当成已经上线。"]
        let requirements = text(manifest, "requirements")
        if !requirements.isEmpty { lines += ["", "页面要求：", requirements] }
        return (lines + ["", "请直接完成前端搭建与构建检查，并说明可预览地址、正式访问地址及仍需处理的事项。"]).joined(separator: "\n")
    }
}
