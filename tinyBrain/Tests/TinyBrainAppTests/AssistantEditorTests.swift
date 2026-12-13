import AppKit
import XCTest
import TinyBrainCore
@testable import TinyBrain

@MainActor final class AssistantEditorTests:XCTestCase {
    func testTabAcceptsVisibleWordInAssistantEditor() {
        let session = AssistantSession(preferences: UserDefaults(suiteName: "assistant-tab-" + UUID().uuidString)!)
        let editor = AssistantTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 170))
        editor.session = session; editor.delegate = editor; session.editor = editor
        editor.string = ""; editor.setSelectedRange(NSRange(location: 0, length: 0))
        session.suggestion = "hello world"
        let tab = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                  timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                                  context: nil, characters: "\t", charactersIgnoringModifiers: "\t",
                                  isARepeat: false, keyCode: 48)!
        editor.keyDown(with: tab)
        XCTAssertEqual(editor.string, "hello")
        XCTAssertEqual(session.suggestion, " world")
    }

    func testShiftTabAcceptsAllAndEscapeDismissesWithoutInsertion() {
        let suite = "assistant-shift-tab-" + UUID().uuidString
        let preferences = UserDefaults(suiteName:suite)!
        defer { preferences.removePersistentDomain(forName:suite) }
        let session = AssistantSession(preferences:preferences)
        let editor = AssistantTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 170))
        editor.session = session; editor.delegate = editor; session.editor = editor
        editor.string = ""; editor.setSelectedRange(NSRange(location: 0, length: 0))
        session.suggestion = "all words"
        let shiftTab = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.shift],
                                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                                        context: nil, characters: "\t", charactersIgnoringModifiers: "\t",
                                        isARepeat: false, keyCode: 48)!
        editor.keyDown(with: shiftTab)
        XCTAssertEqual(editor.string, "all words")
        XCTAssertTrue(session.suggestion.isEmpty)

        session.suggestion = " not inserted"
        let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                                      context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                      isARepeat: false, keyCode: 53)!
        editor.keyDown(with: escape)
        XCTAssertEqual(editor.string, "all words")
        XCTAssertTrue(session.suggestion.isEmpty)
    }

    func testPrimaryModelPickersUseOnlineChoicesThenLocalFallback() {
        let local = ModelChoice(channel:.ollama,model:"qwen-local",title:"Qwen local")
        let online = ModelChoice(channel:.codex,model:"gpt-6-luna",title:"GPT-6 Luna")
        XCTAssertEqual(AssistantLab.visiblePrimaryChoices(from:[local,online]).map(\.id),[online.id])
        XCTAssertEqual(AssistantLab.visiblePrimaryChoices(from:[local]).map(\.id),[local.id])
        XCTAssertEqual(AssistantLab.unavailableRouteLabel(selectedID:"claude:gone",choices:[local,online]),
                       "claude:gone · недоступна")
        XCTAssertTrue(AssistantLab.unavailableRouteLabel(selectedID:local.id,choices:[local,online])?.contains("fallback прихований") == true)
    }

    func testAssistantEditorFnGesturesDispatchWithoutCallingModel() async throws {
        let suite = "assistant-fn-" + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let session = AssistantSession(preferences: prefs)
        let editor = AssistantTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 170))
        editor.session = session; editor.delegate = editor; session.editor = editor
        editor.string = "synthetic"; editor.setSelectedRange(NSRange(location: 9, length: 0))
        session.shortRoute = "missing:fixture"; session.replyRoute = "missing:fixture"
        func event(_ flags: NSEvent.ModifierFlags, _ time: TimeInterval) -> NSEvent {
            NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: flags,
                             timestamp: time, windowNumber: 0, context: nil,
                             characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 63)!
        }
        let start = ProcessInfo.processInfo.systemUptime
        editor.flagsChanged(with: event([.function], start - 0.08))
        editor.flagsChanged(with: event([], start))
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(session.action, .complete)
        XCTAssertTrue(session.status.contains("недоступна"), session.status)
        let second = ProcessInfo.processInfo.systemUptime
        editor.flagsChanged(with: event([.function], second - 0.26))
        editor.flagsChanged(with: event([], second - 0.18))
        editor.flagsChanged(with: event([.function], second - 0.08))
        editor.flagsChanged(with: event([], second))
        XCTAssertEqual(session.action, .reply)
    }

    func testChangedSelectionAndEscapeCannotInsertStaleSuggestion() {
        let suite="assistant-test-"+UUID().uuidString
        let prefs=UserDefaults(suiteName:suite)!
        defer { prefs.removePersistentDomain(forName:suite) }
        let session=AssistantSession(preferences:prefs), editor=AssistantTextView()
        editor.session=session; editor.delegate=editor; session.editor=editor
        editor.string="original"; editor.setSelectedRange(NSRange(location:8,length:0))
        session.suggestion="stale"; session.accept(all:true)
        XCTAssertEqual(editor.string,"original"); XCTAssertTrue(session.suggestion.isEmpty)
        session.suggestion="another"; session.armed=true; session.stop()
        XCTAssertFalse(session.armed); XCTAssertTrue(session.suggestion.isEmpty)
        XCTAssertEqual(editor.string,"original")
        session.style = .formal; session.useKnowledge=false
        session.shortRoute = "ollama:gemma4:e2b-it-qat"
        session.replyRoute = "claude:haiku"; session.externalKnowledgeAllowed = true
        session.shortEffort = "low"; session.replyEffort = "high"; session.shortFast = false; session.replyFast = true
        let reopened=AssistantSession(preferences:prefs)
        XCTAssertEqual(reopened.style,.formal); XCTAssertFalse(reopened.useKnowledge)
        XCTAssertEqual(reopened.replyRoute, "claude:haiku"); XCTAssertFalse(reopened.externalKnowledgeAllowed)
        XCTAssertEqual(reopened.shortRoute, "ollama:gemma4:e2b-it-qat")
        XCTAssertEqual(reopened.shortEffort, "low"); XCTAssertEqual(reopened.replyEffort, "high")
        XCTAssertFalse(reopened.shortFast); XCTAssertTrue(reopened.replyFast)
    }
    func testExternalKnowledgeNeedsSeparateConsent() {
        let cloud = ModelChoice(channel:.claude,model:"haiku",title:"Claude Haiku")
        XCTAssertFalse(AssistantSession.shouldUseKnowledge(true,replyChoice:cloud,externalAllowed:false))
        XCTAssertTrue(AssistantSession.shouldUseKnowledge(true,replyChoice:cloud,externalAllowed:true))
        XCTAssertTrue(AssistantSession.shouldUseKnowledge(true,replyChoice:nil,externalAllowed:false))
        XCTAssertFalse(AssistantSession.shouldUseKnowledge(false,replyChoice:cloud,externalAllowed:true))
    }
    func testEnteringAssistantDoesNotAnalyzeUnrelatedRecordOnModelRefresh() async throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let model=BrainModel(dataRoot:root,startsServices:false,loadModels:{["gemma4:12b-it-qat"]})
        _ = try model.store!.ingest(ImportBatch(records:[MemoryRecord(title:"Fixture",body:"Synthetic",kind:.note,sourcePath:"fixture",sourceID:"1")]))
        model.reload(); await model.refreshModels()
        XCTAssertEqual(model.selectedSection,.assistant); XCTAssertFalse(model.isAnalyzing)
        XCTAssertNil(model.recordWorkspace)
    }
}
