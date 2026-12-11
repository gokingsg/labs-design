public extension WebsiteDraft {
    func block(id: String) -> WebsiteBlock? { blocks.first { $0.id == id } }

    func element(id: String, in blockID: String) -> BlockElement? {
        block(id: blockID)?.elements.first { $0.id == id }
    }

    func item(id: String, in elementID: String, block blockID: String) -> ElementItem? {
        element(id: elementID, in: blockID)?.items.first { $0.id == id }
    }

    /// 去重后的图片引用，按页面首次出现的顺序；不访问文件系统。
    var assetReferences: [String] {
        var seen: Set<String> = []
        var result: [String] = []
        func append(_ reference: String?) {
            if let reference, !reference.isEmpty, seen.insert(reference).inserted { result.append(reference) }
        }
        for block in blocks {
            for element in block.elements {
                append(element.asset)
                for item in element.items { append(item.asset) }
            }
        }
        return result
    }
}
