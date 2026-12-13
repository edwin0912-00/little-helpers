import XCTest
@testable import TinyBrainCore

final class LocalAssistantTests:XCTestCase {
    func testFnSingleDoubleHoldAndInterrupt() {
        var gesture = FnGesture()
        gesture.press(at:0); XCTAssertNil(gesture.release(at:0.1))
        XCTAssertNil(gesture.flush(at:0.3))
        XCTAssertEqual(gesture.flush(at:0.5),.complete)
        gesture.press(at:1); XCTAssertNil(gesture.release(at:1.1))
        gesture.press(at:1.2); XCTAssertEqual(gesture.release(at:1.25),.reply)
        XCTAssertNil(gesture.flush(at:2))
        gesture.press(at:3); XCTAssertNil(gesture.release(at:4)); XCTAssertNil(gesture.flush(at:5))
        gesture.press(at:6); _ = gesture.release(at:6.1); gesture.cancel(); XCTAssertNil(gesture.flush(at:7))
    }
    func testLocalProofAndPayloadBounds() throws {
        let local:[String:Any] = ["details":["format":"gguf"],"model_info":["general.architecture":"gemma"]]
        XCTAssertTrue(LocalAssistant.isLocal(status:["cloud":["disabled":true]],model:local))
        XCTAssertFalse(LocalAssistant.isLocal(status:["cloud":["disabled":false]],model:local))
        XCTAssertFalse(LocalAssistant.isLocal(status:[:],model:local))
        var remote=local; remote["remote_host"]="https://example.com"
        XCTAssertFalse(LocalAssistant.isLocal(status:["cloud":["disabled":true]],model:remote))
        let payload = LocalAssistant.context(before:String(repeating:"x",count:9000),after:"tail",screen:String(repeating:"y",count:20000),sources:[])
        XCTAssertLessThan(payload.count,12000)
        XCTAssertTrue(payload.contains("tail"))
    }
}
