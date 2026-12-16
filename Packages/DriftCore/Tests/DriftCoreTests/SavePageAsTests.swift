import DriftCore
import Foundation
import Testing

struct SavePageAsTests {
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/1699"))
    func aPDFIsSavedAsItselfAndAWebPageGetsTheFormatSheet() {
        #expect(SavePageAs.action(contentType: "application/pdf") == .downloadDocument)
        #expect(SavePageAs.action(contentType: "Application/PDF; charset=binary") == .downloadDocument)
        #expect(SavePageAs.action(contentType: "text/html") == .chooseFormat)
        #expect(SavePageAs.action(contentType: "image/png") == .chooseFormat)
        #expect(SavePageAs.action(contentType: nil) == .chooseFormat)
    }

    @Test(.bug("https://github.com/VictorKildahl/cra/issues/1699"))
    func theProbeReadsTheDocumentsMIMEType() throws {
        #expect(SavePageAs.probe.method == "Runtime.evaluate")
        let params = try #require(JSONSerialization.jsonObject(with: Data(SavePageAs.probe.params.utf8)) as? [String: Any])
        #expect(params["expression"] as? String == "document.contentType")
        #expect(SavePageAs.contentType(fromProbeReply: #"{"result":{"type":"string","value":"application/pdf"}}"#) == "application/pdf")
        #expect(SavePageAs.contentType(fromProbeReply: #"{"exceptionDetails":{}}"#) == nil)
        #expect(SavePageAs.contentType(fromProbeReply: nil) == nil)
    }

    @Test(.bug("https://github.com/VictorKildahl/cra/issues/1699"))
    func theDownloadIsTheUsersClickOnALinkToThePageItself() throws {
        #expect(SavePageAs.download.method == "Runtime.evaluate")
        let params = try #require(JSONSerialization.jsonObject(with: Data(SavePageAs.download.params.utf8)) as? [String: Any])
        #expect(params["userGesture"] as? Bool == true)
        let js = try #require(params["expression"] as? String)
        #expect(js.contains("a.href=location.href") && js.contains("a.download=''") && js.contains("a.click()"))
    }
}
