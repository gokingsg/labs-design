// 由 tests/fixtures/graph/export-graph-fixtures.mjs --swift 生成，请勿手改。

extension GraphTemplates {
    public static let all: [GraphTemplate] = [
        .init(id: "labs-fusion", name: "主视觉融合与强化", summary: "背景与前景融合后做终稿强化，输出候选图。", nodes: [
            .init(key: "bg", definitionID: "io.image", x: 0, y: 0),
            .init(key: "fg", definitionID: "io.image", x: 0, y: 260),
            .init(key: "fusion", definitionID: "image.fusion", x: 330, y: 110),
            .init(key: "finish", definitionID: "M2.finish", x: 660, y: 110),
            .init(key: "out", definitionID: "io.output", x: 990, y: 130),
        ], links: [
            .init("bg", "image", "fusion", "background"),
            .init("fg", "image", "fusion", "foreground"),
            .init("fusion", "image", "finish", "image"),
            .init("finish", "image", "out", "result"),
        ]),
        .init(id: "labs-presentation", name: "品牌演示", summary: "需求文字同时用于样式探索和整套演示稿，先定风格再生成。", nodes: [
            .init(key: "brief", definitionID: "io.brief", x: 0, y: 120),
            .init(key: "style", definitionID: "design.slideStyle", x: 330, y: 0),
            .init(key: "deck", definitionID: "design.presentation", x: 660, y: 120),
            .init(key: "out", definitionID: "io.output", x: 990, y: 140),
        ], links: [
            .init("brief", "text", "style", "brief"),
            .init("brief", "text", "deck", "brief"),
            .init("style", "style", "deck", "style"),
            .init("deck", "presentation", "out", "result"),
        ]),
        .init(id: "labs-kv", name: "主视觉生成与精修", summary: "需求文字生成三张主视觉方案，选中后精修。", nodes: [
            .init(key: "brief", definitionID: "io.brief", x: 0, y: 0),
            .init(key: "m1", definitionID: "M1", x: 330, y: 0),
            .init(key: "m2", definitionID: "M2", x: 660, y: 0),
            .init(key: "out", definitionID: "io.output", x: 990, y: 20),
        ], links: [
            .init("brief", "text", "m1", "brief"),
            .init("m1", "candidates", "m2", "image"),
            .init("m2", "image", "out", "result"),
        ]),
        .init(id: "labs-rationale", name: "主视觉与英文设计说明", summary: "生成主视觉后自动写出英文设计说明，便于对外交付。", nodes: [
            .init(key: "brief", definitionID: "io.brief", x: 0, y: 0),
            .init(key: "m1", definitionID: "M1", x: 330, y: 0),
            .init(key: "why", definitionID: "design.rationale", x: 660, y: 0),
            .init(key: "out", definitionID: "io.output", x: 990, y: 20),
        ], links: [
            .init("brief", "text", "m1", "brief"),
            .init("m1", "candidates", "why", "image"),
            .init("why", "description", "out", "result"),
        ]),
        .init(id: "labs-vector", name: "设计稿转 SVG", summary: "把 PNG 设计稿转成可编辑的 SVG，并提取五色色板。", nodes: [
            .init(key: "img", definitionID: "io.image", x: 0, y: 60),
            .init(key: "svg", definitionID: "image.vectorize", x: 330, y: 0),
            .init(key: "palette", definitionID: "design.palette", x: 330, y: 260),
            .init(key: "out", definitionID: "io.output", x: 660, y: 20),
        ], links: [
            .init("img", "image", "svg", "image"),
            .init("img", "image", "palette", "image"),
            .init("svg", "image", "out", "result"),
        ]),
    ]
}
