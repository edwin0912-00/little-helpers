import XCTest
@testable import TinyBrainCore

final class RestrictedModelTests:XCTestCase {
    func testKnownSecretIsRefusedEvenWithAllowedLocalProof() async {
        let proof = LocalEgressRequest(sourceScope:.localOnly,endpoint:URL(string:"http://127.0.0.1:11434/api/chat"),redirectsDisabledVerified:true,proxyDisabledVerified:true,model:LocalModelProof(selectedModel:"fixture",localWeightsVerified:true,cloudDisabledVerified:true))
        do {
            _ = try await LocalModel.generateRestricted(model:"fixture",system:"fixture",prompt:"-----BEGIN PRIVATE KEY----- fixture",proof:proof)
            XCTFail("Known secret marker must suppress request")
        } catch { XCTAssertTrue(error.localizedDescription.contains("секрету")) }
    }
    func testRestrictedPromptIsRefusedBeforeNetworkWithoutLocalProof() async {
        let proof = LocalEgressRequest(sourceScope:.localOnly,endpoint:URL(string:"http://127.0.0.1:11434/api/chat"),redirectsDisabledVerified:true,proxyDisabledVerified:true,model:LocalModelProof(selectedModel:"fixture",localWeightsVerified:true,cloudDisabledVerified:false))
        do {
            _ = try await LocalModel.generateRestricted(model:"fixture",system:"fixture",prompt:"PRIVATE FIXTURE MUST NOT BE SENT",proof:proof)
            XCTFail("Missing daemon proof must refuse before network")
        } catch { XCTAssertTrue(error.localizedDescription.contains("заблокована")) }
    }
    func testProofCannotBeReusedForDifferentModelOrEndpoint() async {
        let proof = LocalEgressRequest(sourceScope:.localOnly,endpoint:URL(string:"http://127.0.0.1:1/api/chat"),redirectsDisabledVerified:true,proxyDisabledVerified:true,model:LocalModelProof(selectedModel:"fixture",localWeightsVerified:true,cloudDisabledVerified:true))
        do {
            _ = try await LocalModel.generateRestricted(model:"other",system:"fixture",prompt:"PRIVATE FIXTURE MUST NOT BE SENT",proof:proof)
            XCTFail("A mismatched proof must refuse before network")
        } catch { XCTAssertTrue(error.localizedDescription.contains("іншому")) }
    }
}
