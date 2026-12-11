# WC12b · 来源文案合并断行验收

## 交付

- 普通文案只合并同一抓取元素下、阅读顺序相邻的文本行；比较字号、字重、颜色、行距及左边或中心对齐，并排片段、不同父元素与隔着其他元素的文案不拼接。
- 同一链接或按钮内的文字按阅读顺序合并，包含嵌套样式文字。中日韩文字边界不插空格，拉丁词在换行处的连字符去掉后接续，其余边界用一个空格。
- 先合并再判断角色、去重、截断与限制条数。分段使用合并后的文案 ID 及包围盒；不同分段中的重复文案仍引用同一 ID。

## 复验

在仓库根目录运行 `pnpm typecheck`，通过。原生构建和测试：

```sh
cd apps/macos
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift build --build-tests
swift test --skip-build --filter 'WC12|WC13|WC14|WebsiteSourceModelTests|WebsiteCanvasModelTests|WC0'
LABS_WC12_LIVE=1 swift test --skip-build --filter 'WC12SourceCapturerTests/testLivePublicSites'
```

- 构建和所选测试命令均无警告。筛选回归：149 项，147 通过、0 失败、2 项按门禁跳过（WC02 可选样例、WC12 联网冒烟）。包括 WC11 的 `WebsiteSourceModelTests`、WC12、WC13、WC14 和 WC0 相关套件。未运行全量、钥匙串或账号套件。
- 新增 8 项提取测试，覆盖居中多行段落、合并后去重及分段 ID、中日韩文字、拉丁连字符、链接与按钮、不同样式与大行距、并排列、父节点和中间元素边界，以及合并后才截断。
- 单独打开联网门禁后，两个公开站点均完成采集。example.com 文案从 20 条降为 7 条，英文正文三行合为一条完整文案；Wikipedia 从 74 条降为 38 条，其中「English 7,275,000+ articles」为一条导航。见 [真实站点](真实站点.md)。

## 改动文件

- `apps/macos/Sources/LabsWebsiteCore/Sources/WebsiteCaptureTextRun.swift`：排版匹配、边界拼接、合并包围盒。
- `apps/macos/Sources/LabsWebsiteCore/Sources/WebsiteSourceExtractor.swift`：按父节点或控件收集文案，再走现有分类与分段流程。
- `apps/macos/Tests/LabsWebsiteCoreTests/WC12/WC12SourceExtractorTests.swift`：合并测试，以及用独立段落验证条数上限。
- `docs/evidence/WC12/真实站点.md`、`docs/evidence/WC12/验收-b.md`：实采结果及验收。

## 交接

- 不改抓取引擎、WC11 契约或存储格式；历史来源不重算，重新采集可得到合并后的文案。
- 普通段落的边界是序列化图层而非原始 DOM。若序列化已折叠父元素，提取器无法还原原始归属；保留了元素边界的普通行内强调也不会跨元素拼接。控件标签是例外，仅在同一控件内合并。`href` 仍受原有抓取字段限制。
- 连字符规则无法区分人为断行和原词本有连字符，按任务约定移除拉丁词换行边界的连字符。
