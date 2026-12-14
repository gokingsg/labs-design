import Foundation
import LabsWebsiteCore
import LabsWebsiteRender
var ids = WebsiteIDGenerator.sequential()
var a = BlockPresets.makeBlock("cards",ids:&ids)!
a.elements = [BlockElement(id:ids.make("el"),kind:.items,display:.cards,items:[ElementItem(id:ids.make("itm"),title:"原卡片标题",text:"卡片正文",href:"https://example.com")])]
var d = WebsiteDraft(blocks:[a])
var e=a.elements[0]
e.display = .gallery
_ = try WebsiteEditor.apply(.updateElement(block:a.id,e),to:&d,ids:&ids)
print(WebsiteValidation.issues(d,availableAssets:[]))
struct Styles: Decodable { var styles: [SiteStyle] }; let style = try JSONDecoder().decode(Styles.self,from:Data(contentsOf:URL(fileURLWithPath:"Sources/LabsWebsiteCore/Resources/styles.json"))).styles[0]
print(SiteBuilder.files(draft:d,style:style,projectName:"测试示例",resolveAsset:{_ in nil}).html)
