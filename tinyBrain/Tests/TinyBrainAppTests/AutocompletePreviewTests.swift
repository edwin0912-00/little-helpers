import AppKit
import Carbon.HIToolbox
import XCTest
import TinyBrainCore
@testable import TinyBrain

@MainActor
final class AutocompletePreviewTests: XCTestCase {
    func testSavedSystemShortcutResumesOnlyWhenAccessibilityReturns() {
        XCTAssertFalse(AutocompleteController.shouldResume(savedEnabled: true, trusted: false, enabled: false))
        XCTAssertFalse(AutocompleteController.shouldResume(savedEnabled: false, trusted: true, enabled: false))
        XCTAssertFalse(AutocompleteController.shouldResume(savedEnabled: true, trusted: true, enabled: true))
        XCTAssertTrue(AutocompleteController.shouldResume(savedEnabled: true, trusted: true, enabled: false))
    }

    func testAutomaticPreviewIsOffByDefaultAndUsesAnIndependentCallback() {
        let controller = AutocompleteController()
        var explicitCalls = 0
        controller.propose = { _, _ in
            explicitCalls += 1
            return CompletionSuggestion(text: "remote", origin: "remote")
        }

        XCTAssertFalse(controller.automaticEnabled)
        XCTAssertNil(controller.automaticPropose)
        controller.setAutomaticEnabled(true)
        XCTAssertTrue(controller.automaticEnabled)
        XCTAssertNil(controller.automaticPropose, "The passive route must not fall back to the explicit callback")

        controller.automaticPropose = { _, _, _ in
            CompletionSuggestion(text: "local", origin: "local")
        }
        XCTAssertNotNil(controller.automaticPropose)
        XCTAssertEqual(explicitCalls, 0)
        controller.setAutomaticEnabled(false)
        XCTAssertFalse(controller.automaticEnabled)
    }

    func testTypingPolicyAcceptsTextEditsAndAllowsShiftTyping() {
        XCTAssertTrue(AutocompleteInputPolicy.shouldScheduleTypingPreview(
            keyCode: Int64(kVK_ANSI_A), flags: [], unicode: "a"
        ))
        XCTAssertTrue(AutocompleteInputPolicy.shouldScheduleTypingPreview(
            keyCode: Int64(kVK_ANSI_A), flags: .maskShift, unicode: "A"
        ))
        XCTAssertTrue(AutocompleteInputPolicy.shouldScheduleTypingPreview(
            keyCode: Int64(kVK_Delete), flags: [], unicode: "\u{8}"
        ))

        XCTAssertFalse(AutocompleteInputPolicy.shouldScheduleTypingPreview(
            keyCode: Int64(kVK_LeftArrow), flags: [], unicode: ""
        ))
        XCTAssertFalse(AutocompleteInputPolicy.shouldScheduleTypingPreview(
            keyCode: Int64(kVK_ANSI_A), flags: .maskCommand, unicode: "a"
        ))
        XCTAssertFalse(AutocompleteInputPolicy.shouldScheduleTypingPreview(
            keyCode: Int64(kVK_Tab), flags: [], unicode: "\t"
        ))
        XCTAssertFalse(AutocompleteInputPolicy.shouldScheduleTypingPreview(
            keyCode: Int64(kVK_Return), flags: [], unicode: "\r"
        ))
    }

    func testExternalExplicitRouteCanDisableRepeatOnLaterTyping() {
        let controller = AutocompleteController()
        XCTAssertTrue(controller.repeatExplicitCompletionAfterTyping)
        XCTAssertTrue(AutocompleteInputPolicy.shouldRepeatExplicitCompletion(armed: true, settingEnabled: true))

        controller.repeatExplicitCompletionAfterTyping = false
        XCTAssertFalse(AutocompleteInputPolicy.shouldRepeatExplicitCompletion(
            armed: true,
            settingEnabled: controller.repeatExplicitCompletionAfterTyping
        ))
        XCTAssertFalse(AutocompleteInputPolicy.shouldRepeatExplicitCompletion(armed: false, settingEnabled: true))
    }

    func testAutomaticTargetContextExposesOnlyBundleAndWindowIdentity() {
        let context = AutomaticTargetContext(bundleID: "com.apple.TextEdit", windowID: 42)
        XCTAssertEqual(context, AutomaticTargetContext(bundleID: "com.apple.TextEdit", windowID: 42))
        XCTAssertNotEqual(context, AutomaticTargetContext(bundleID: "com.apple.Notes", windowID: 42))
        XCTAssertNotEqual(context, AutomaticTargetContext(bundleID: "com.apple.TextEdit", windowID: 43))
    }

    func testAutomaticPreviewStateHasPlainAccessibilityLabels() {
        for state in [AutomaticPreviewState.idle, .preparing, .ready, .cancelled, .blocked] {
            XCTAssertFalse(state.accessibilityLabel.isEmpty)
        }
        XCTAssertTrue(AutomaticPreviewState.ready.accessibilityLabel.contains("Tab"))
        XCTAssertTrue(AutomaticPreviewState.cancelled.accessibilityLabel.contains("ціль змінилася"))
    }

    func testReduceMotionDisablesPreviewEntranceAnimation() {
        XCTAssertTrue(PreviewMotionPolicy.shouldAnimate(reduceMotion: false))
        XCTAssertFalse(PreviewMotionPolicy.shouldAnimate(reduceMotion: true))
    }

    func testStaleTextSelectionAndFocusCancelPreviewTargets() {
        let expected = snapshot(prefix: "hello", after: "", selection: CFRange(location: 5, length: 0))

        let changedText = snapshot(prefix: "hello!", after: "", selection: CFRange(location: 6, length: 0))
        XCTAssertEqual(
            TargetSafetyValidator.validateForInsertion(expected: expected, current: changedText),
            .staleContent(expectedPrefix: "hello", actualPrefix: "hello!")
        )

        let changedSelection = snapshot(prefix: "hello", after: "", selection: CFRange(location: 4, length: 0))
        XCTAssertEqual(
            TargetSafetyValidator.validateForInsertion(expected: expected, current: changedSelection),
            .staleSelection(expectedLocation: 5, actualLocation: 4)
        )

        let changedFocus = snapshot(
            prefix: "hello",
            after: "",
            selection: CFRange(location: 5, length: 0),
            elementID: "another-editor"
        )
        XCTAssertEqual(
            TargetSafetyValidator.validateForInsertion(expected: expected, current: changedFocus),
            .focusChanged(reason: "Element identifier changed")
        )
    }

    func testDistantEditInLongFieldCancelsInsertionEvenWhenCaretSlicesMatch() {
        let localPrefix = String(repeating: "x", count: 1_200)
        let selection = CFRange(location: 1_501, length: 0)
        let expected = snapshot(
            prefix: localPrefix, after: "tail", selection: selection,
            fullValue: "A" + String(repeating: "x", count: 1_500) + "tail"
        )
        let changed = snapshot(
            prefix: localPrefix, after: "tail", selection: selection,
            fullValue: "B" + String(repeating: "x", count: 1_500) + "tail"
        )
        XCTAssertEqual(
            TargetSafetyValidator.validateForInsertion(expected: expected, current: changed),
            .staleContent(expectedPrefix: localPrefix, actualPrefix: localPrefix)
        )
    }

    func testIMEAndSecureFieldsAreRejectedBeforePreviewAcceptance() {
        let expected = snapshot(prefix: "hello", after: "", selection: CFRange(location: 5, length: 0))
        let composing = snapshot(
            prefix: "hello",
            after: "",
            selection: CFRange(location: 5, length: 0),
            markedText: true
        )
        XCTAssertEqual(
            TargetSafetyValidator.validateForInsertion(expected: expected, current: composing),
            .activeIMECompositionDetected
        )

        let secure = snapshot(
            prefix: "hello",
            after: "",
            selection: CFRange(location: 5, length: 0),
            secure: true
        )
        XCTAssertEqual(
            TargetSafetyValidator.validateForInsertion(expected: expected, current: secure),
            .secureFieldDetected
        )
    }

    func testPrivateOrUnverifiedBrowserTargetsAreRejected() {
        let url = URL(string: "https://example.com/document")!
        let expected = snapshot(
            prefix: "hello",
            after: "",
            selection: CFRange(location: 5, length: 0),
            isBrowser: true,
            browserURL: url,
            isPrivate: false,
            privateWindowKnown: true
        )
        let privateWindow = snapshot(
            prefix: "hello",
            after: "",
            selection: CFRange(location: 5, length: 0),
            isBrowser: true,
            browserURL: url,
            isPrivate: true,
            privateWindowKnown: true
        )
        XCTAssertEqual(
            TargetSafetyValidator.validateForInsertion(expected: expected, current: privateWindow),
            .focusChanged(reason: "Browser context changed")
        )

        let unknownWindow = snapshot(
            prefix: "hello",
            after: "",
            selection: CFRange(location: 5, length: 0),
            isBrowser: true,
            browserURL: url,
            isPrivate: false,
            privateWindowKnown: false
        )
        XCTAssertEqual(
            TargetSafetyValidator.validateForInsertion(expected: expected, current: unknownWindow),
            .focusChanged(reason: "Browser context changed")
        )
    }

    func testTabShiftTabEscapeAndEnterKeepExplicitAcceptanceRules() {
        XCTAssertEqual(
            GhostKeyInterpreter.interpret(keyCode: Int64(kVK_Tab), flags: [], suggestion: "hello there"),
            .acceptWord(accepted: "hello", remainder: " there")
        )
        XCTAssertEqual(
            GhostKeyInterpreter.interpret(keyCode: Int64(kVK_Tab), flags: .maskShift, suggestion: "hello there"),
            .acceptFull(accepted: "hello there")
        )
        XCTAssertEqual(
            GhostKeyInterpreter.interpret(keyCode: Int64(kVK_Escape), flags: [], suggestion: "hello"),
            .cancel(reason: "User pressed Escape")
        )
        XCTAssertEqual(
            GhostKeyInterpreter.interpret(keyCode: Int64(kVK_Return), flags: [], suggestion: "hello"),
            .passThrough(reason: "Enter does not accept suggestion; dismisses ghost without insertion")
        )
    }

    private func snapshot(
        prefix: String,
        after: String,
        selection: CFRange,
        fullValue: String? = nil,
        elementID: String = "editor",
        secure: Bool = false,
        markedText: Bool = false,
        isBrowser: Bool = false,
        browserURL: URL? = nil,
        isPrivate: Bool? = nil,
        privateWindowKnown: Bool? = nil
    ) -> TargetSnapshot {
        let app = TargetAppIdentity(pid: 123, bundleID: "com.apple.TextEdit", appName: "TextEdit")
        let window = TargetWindowIdentity(
            windowID: 42,
            windowTitle: "Untitled",
            isBrowser: isBrowser,
            browserURL: browserURL,
            isPrivateWindow: isPrivate,
            privateWindowKnown: privateWindowKnown
        )
        let element = TargetElementIdentity(
            role: "AXTextArea",
            identifier: elementID,
            isFocused: true,
            isEditable: true
        )
        let content = TargetContentSnapshot(
            textValue: fullValue ?? prefix + after,
            prefix: prefix,
            after: after,
            selectedRange: selection,
            caretRect: CGRect(x: 100, y: 100, width: 1, height: 18),
            isSecureField: secure,
            hasMarkedText: markedText
        )
        return TargetSnapshot(app: app, window: window, element: element, content: content)
    }
}
