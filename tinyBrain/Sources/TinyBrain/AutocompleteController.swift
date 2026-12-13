import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Combine
import TinyBrainCore

@MainActor
final class AutocompleteController: ObservableObject {
    @Published var enabled = false
    @Published var automaticEnabled = false
    @Published private(set) var automaticPreviewState: AutomaticPreviewState = .idle
    @Published var status = "Автодоповнення вимкнено"
    @Published var appName = ""
    @Published var lastSuggestion = ""

    var propose: ((String, String) async -> CompletionSuggestion?)?
    var automaticPropose: ((String, String, AutomaticTargetContext) async -> CompletionSuggestion?)?
    var reply: ((String, String, String) async -> CompletionSuggestion?)?
    var repeatExplicitCompletionAfterTyping = true
    var tinyVoiceBusy: () -> Bool = { false }
    private var armed=false
    private var armedElement:AXUIElement?
    private var gesture=FnGesture()
    private var gestureTask:Task<Void,Never>?

    private struct Snapshot {
        let element: AXUIElement
        let pid: pid_t
        let bundleID: String
        let windowID: UInt32
        let windowTitle: String
        let browserURL: URL?
        let isPrivateWindow: Bool?
        let privateWindowKnown: Bool?
        let selection: CFRange
        let fullValue: String
        let prefix: String
        let after: String
        let caretRect: CGRect
    }

    private struct ActiveSuggestion {
        var value: CompletionSuggestion
        var remaining: String
        let sourceSnapshot: Snapshot
        var snapshot: Snapshot
        var isReply=false
        var isAutomatic=false
    }

    private static let injectionTag: Int64 = 0x5442_524E // "TBRN"
    private static let excludedBundleFragments = [
        "tinybrain", "tinyvoice", "com.aed.whisper", "1password", "agilebits", "bitwarden",
        "lastpass", "dashlane", "keychainaccess", "com.apple.passwords",
        "com.apple.terminal", "iterm", "warp", "wezterm", "alacritty"
    ]

    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var clickMonitor: Any?
    private var localClickMonitor: Any?
    private var activationObserver: NSObjectProtocol?
    private var focusTimer: Timer?
    private var refreshTask: Task<Void, Never>?
    private var automaticTask: Task<Void, Never>?
    private var requestTask: Task<Void, Never>?
    private var insertionTask: Task<Void, Never>?
    private var requestID = 0
    private var automaticRequestPending = false
    private var pendingAutomaticSnapshot: Snapshot?
    private var active: ActiveSuggestion?
    private lazy var overlay = SuggestionOverlay()

    static func shouldResume(savedEnabled: Bool, trusted: Bool, enabled: Bool) -> Bool {
        savedEnabled && trusted && !enabled
    }

    func refreshPermissionState() {
        let trusted = AXIsProcessTrusted()
        if enabled && !trusted {
            stop()
            status = "Потрібен доступ Accessibility"
        } else if Self.shouldResume(
            savedEnabled: UserDefaults.standard.bool(forKey: "systemAutocompleteEnabled"),
            trusted: trusted, enabled: enabled
        ) {
            setEnabled(true)
        }
    }

    func setEnabled(_ value: Bool) {
        UserDefaults.standard.set(value,forKey:"systemAutocompleteEnabled")
        guard value else {
            stop()
            return
        }
        guard AXIsProcessTrusted() else {
            enabled = false
            status = "Потрібен доступ Accessibility"
            if automaticEnabled { automaticPreviewState = .blocked }
            return
        }
        enabled = true
        status = "Готово: Fn — підказки, Fn×2 — відповідь"
        installEventTap()
        if tap == nil {
            enabled = false
            status = "Не вдалося запустити клавіатурний монітор"
            if automaticEnabled { automaticPreviewState = .blocked }
            return
        }
        installClickMonitor()
        installFocusObservers()
        if automaticEnabled { automaticPreviewState = .idle }
    }

    func setAutomaticEnabled(_ value: Bool) {
        automaticEnabled = value
        guard !value else {
            if !enabled { automaticPreviewState = .blocked }
            return
        }
        if automaticTask != nil || automaticRequestPending || active?.isAutomatic == true {
            invalidateSuggestion(keepStatus: true)
        }
        automaticPreviewState = .idle
    }

    func requestPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if AXIsProcessTrustedWithOptions(options) {
            if UserDefaults.standard.bool(forKey: "systemAutocompleteEnabled") {
                setEnabled(true)
            } else {
                status = "Accessibility дозволено. Увімкніть системні підказки."
            }
        } else {
            status = "Додайте \(Bundle.main.bundleURL.lastPathComponent) кнопкою «+» у Accessibility та увімкніть доступ."
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    func revealAppForPermission() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    func stop() {
        enabled = false
        armed=false; gesture.cancel(); gestureTask?.cancel()
        refreshTask?.cancel()
        automaticTask?.cancel()
        requestTask?.cancel()
        refreshTask = nil
        automaticTask = nil
        requestTask = nil
        invalidateSuggestion()
        automaticPreviewState = automaticEnabled ? .blocked : .idle

        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        if let localClickMonitor { NSEvent.removeMonitor(localClickMonitor) }
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
        focusTimer?.invalidate()
        tap = nil
        tapSource = nil
        clickMonitor = nil
        localClickMonitor = nil
        activationObserver = nil
        focusTimer = nil
        appName = ""
        status = "Автодоповнення вимкнено"
    }

    private func installEventTap() {
        guard tap == nil else { return }
        let mask = CGEventMask(
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue)
        )
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let controller = Unmanaged<AutocompleteController>.fromOpaque(context).takeUnretainedValue()
            let consumed = MainActor.assumeIsolated {
                controller.handleEvent(type: type, event: event)
            }
            return consumed ? nil : Unmanaged.passUnretained(event)
        }
        tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        )
        guard let tap else { return }
        tapSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        if let tapSource { CFRunLoopAddSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func installClickMonitor() {
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if clickMonitor == nil {
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
                Task { @MainActor in self?.armed=false; self?.invalidateSuggestion() }
            }
        }
        if localClickMonitor == nil {
            localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
                self?.armed=false; self?.invalidateSuggestion()
                return event
            }
        }
    }

    private func installFocusObservers() {
        if activationObserver == nil {
            activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.armed=false; self?.gesture.cancel(); self?.gestureTask?.cancel(); self?.invalidateSuggestion() }
            }
        }
        if focusTimer == nil {
            let timer = Timer(timeInterval: 0.35, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.clearIfFocusChanged() }
            }
            RunLoop.main.add(timer, forMode: .common)
            focusTimer = timer
        }
    }

    private func clearIfFocusChanged() {
        guard let expected = active?.snapshot ?? pendingAutomaticSnapshot else { return }
        guard !tinyVoiceBusy(),
              let current = focusedSnapshot(freshBrowserCheck: false, skipBrowserAppleScript: true),
              sameContext(expected, current) else {
            invalidateSuggestion(keepStatus: true)
            return
        }
        if let active {
            self.active?.snapshot = current
            overlay.show(
                active.remaining,
                source: active.value.origin,
                at: current.caretRect,
                mode: active.isReply ? .deep : .quick,
                asPill: current.after.prefix { !$0.isNewline }.contains { !$0.isWhitespace },
                animate: false
            )
        } else {
            pendingAutomaticSnapshot = current
        }
    }

    private func handleEvent(type: CGEventType, event: CGEvent) -> Bool {
        if event.getIntegerValueField(.eventSourceUserData) == Self.injectionTag { return false }
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        if type == .flagsChanged, event.getIntegerValueField(.keyboardEventKeycode) == 63 {
            let voice=UserDefaults(suiteName:"com.aed.whisper")
            let key=voice?.string(forKey:"trigger.key") ?? "fn"
            guard key != "fn", !(key == "custom" && voice?.integer(forKey:"trigger.custom.keyCode") == 63) else {
                status="Fn зайнятий tinyVoice. Змініть клавішу одного застосунку."; return false
            }
            guard event.flags.intersection([.maskCommand,.maskControl,.maskAlternate,.maskShift]).isEmpty else {
                gesture.cancel(); gestureTask?.cancel(); return false
            }
            let time=ProcessInfo.processInfo.systemUptime
            if event.flags.contains(.maskSecondaryFn) { gesture.press(at:time) }
            else if let action=gesture.release(at:time) {
                gestureTask?.cancel(); armed=false; refresh(action:action)
            } else {
                gestureTask?.cancel(); gestureTask=Task { @MainActor [weak self] in
                    try? await Task.sleep(for:.milliseconds(360)); guard !Task.isCancelled, let self else { return }
                    if let action=self.gesture.flush(at:ProcessInfo.processInfo.systemUptime) {
                        guard let current=self.focusedSnapshot() else { return }
                        self.armed=true; self.armedElement=current.element; self.refresh(action:action)
                    }
                }
            }
            return false
        }
        if type == .flagsChanged {
            let nonShift = event.flags.intersection([
                .maskControl, .maskAlternate, .maskCommand, .maskSecondaryFn
            ])
            if !nonShift.isEmpty {
                invalidateSuggestion()
            } else if !event.flags.contains(.maskShift), active == nil {
                scheduleRefresh()
            }
            return false
        }
        guard type == .keyDown else { return false }
        gesture.cancel(); gestureTask?.cancel()

        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        if keyCode == 53 { // Escape
            let consumed = active != nil || requestTask != nil || automaticTask != nil || armed
            armed=false
            invalidateSuggestion()
            return consumed
        }
        if keyCode == 48 { // Tab / Shift-Tab
            let disallowed = event.flags.intersection([
                .maskCommand, .maskControl, .maskAlternate, .maskSecondaryFn
            ])
            guard disallowed.isEmpty, active != nil else {
                invalidateSuggestion()
                return false
            }
            let isShift = event.flags.contains(.maskShift)
            // Immediately consume Tab on the event tap thread to prevent watchdog timeout.
            // Dispatch heavy AX & AppleScript validation asynchronously onto MainActor.
            insertionTask?.cancel()
            insertionTask = Task { @MainActor [weak self] in
                await self?.performAcceptance(all: isShift)
            }
            return true
        }

        var unicodeCount = 0
        var unicodeUnits = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(
            maxStringLength: unicodeUnits.count,
            actualStringLength: &unicodeCount,
            unicodeString: &unicodeUnits
        )
        let typedText = String(decoding: unicodeUnits.prefix(min(unicodeCount, unicodeUnits.count)), as: UTF16.self)
        let isTyping = AutocompleteInputPolicy.shouldScheduleTypingPreview(
            keyCode: keyCode,
            flags: event.flags,
            unicode: typedText
        )
        invalidateSuggestion()
        if isTyping {
            if AutocompleteInputPolicy.shouldRepeatExplicitCompletion(
                armed: armed,
                settingEnabled: repeatExplicitCompletionAfterTyping
            ) {
                scheduleRefresh()
            } else if armed {
                armed = false
            }
            if automaticEnabled { scheduleAutomaticPreview() }
        }
        return false
    }

    private func scheduleRefresh(after delay: Duration = .milliseconds(400)) {
        guard AutocompleteInputPolicy.shouldRepeatExplicitCompletion(
            armed: armed,
            settingEnabled: repeatExplicitCompletionAfterTyping
        ) else { return }
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    private func scheduleAutomaticPreview() {
        automaticTask?.cancel()
        guard automaticEnabled else { return }
        guard enabled else {
            automaticPreviewState = .blocked
            return
        }
        guard automaticPropose != nil else {
            automaticPreviewState = .blocked
            return
        }

        pendingAutomaticSnapshot = nil
        automaticPreviewState = .preparing
        automaticTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .milliseconds(40))
            guard !Task.isCancelled,
                  self.automaticEnabled,
                  let current = self.focusedSnapshot() else {
                if !Task.isCancelled { self.cancelAutomaticPreview(blocked: true) }
                return
            }
            self.pendingAutomaticSnapshot = current

            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled,
                  self.automaticEnabled,
                  let stable = self.focusedSnapshot(),
                  self.sameContext(current, stable) else {
                if !Task.isCancelled { self.cancelAutomaticPreview(blocked: false) }
                return
            }
            self.automaticTask = nil
            self.requestAutomaticPreview(for: stable)
        }
    }

    private func requestAutomaticPreview(for snapshot: Snapshot) {
        guard automaticEnabled, enabled, let automaticPropose else {
            cancelAutomaticPreview(blocked: true)
            return
        }
        guard !tinyVoiceBusy() else {
            status = "Пауза: tinyVoice працює"
            cancelAutomaticPreview(blocked: true)
            return
        }
        guard !Self.modifiersAreActive(CGEventSource.flagsState(.combinedSessionState)) else {
            cancelAutomaticPreview(blocked: false)
            return
        }

        requestTask?.cancel()
        requestID += 1
        let id = requestID
        automaticRequestPending = true
        pendingAutomaticSnapshot = snapshot
        automaticPreviewState = .preparing
        status = "Готую локальну підказку…"
        let target = AutomaticTargetContext(bundleID: snapshot.bundleID, windowID: snapshot.windowID)
        requestTask = Task { [weak self] in
            let suggestion = await automaticPropose(snapshot.prefix, snapshot.after, target)
            guard !Task.isCancelled, let self, id == self.requestID else { return }
            self.automaticRequestPending = false
            self.pendingAutomaticSnapshot = nil
            self.requestTask = nil
            guard self.automaticEnabled,
                  !self.tinyVoiceBusy(),
                  let current = self.focusedSnapshot(freshBrowserCheck: true),
                  self.sameContext(snapshot, current) else {
                self.cancelAutomaticPreview(blocked: false)
                return
            }
            guard let suggestion, !suggestion.text.isEmpty else {
                self.automaticPreviewState = .idle
                if self.status == "Готую локальну підказку…" { self.status = "Немає локальної підказки" }
                return
            }
            self.active = ActiveSuggestion(
                value: suggestion,
                remaining: suggestion.text,
                sourceSnapshot: current,
                snapshot: current,
                isAutomatic: true
            )
            self.lastSuggestion = suggestion.text
            self.overlay.show(
                suggestion.text,
                source: suggestion.origin,
                at: current.caretRect,
                mode: .quick,
                asPill: current.after.prefix { !$0.isNewline }.contains { !$0.isWhitespace }
            )
            self.automaticPreviewState = .ready
            self.status = "Tab — слово · ⇧Tab — усе · Esc — сховати"
        }
    }

    private func cancelAutomaticPreview(blocked: Bool) {
        automaticTask?.cancel()
        automaticTask = nil
        if automaticRequestPending {
            requestID += 1
            requestTask?.cancel()
            requestTask = nil
            automaticRequestPending = false
        }
        pendingAutomaticSnapshot = nil
        if active?.isAutomatic == true {
            active = nil
            lastSuggestion = ""
            overlay.hide()
        }
        automaticPreviewState = blocked ? .blocked : .cancelled
    }

    private func refresh(action:AssistantAction = .complete) {
        guard enabled else { return }
        guard !tinyVoiceBusy() else {
            status = "Пауза: tinyVoice працює"
            invalidateSuggestion(keepStatus: true)
            return
        }
        guard !Self.modifiersAreActive(CGEventSource.flagsState(.combinedSessionState)) else {
            invalidateSuggestion()
            return
        }
        guard let snapshot = focusedSnapshot() else {
            invalidateSuggestion(keepStatus: true)
            return
        }
        if armed, let armedElement, !CFEqual(armedElement,snapshot.element) {
            armed=false; invalidateSuggestion(); return
        }
        guard action == .reply ? reply != nil : propose != nil else {
            status = "Джерело підказок не підключено"
            invalidateSuggestion(keepStatus: true)
            return
        }

        invalidateSuggestion(keepStatus: true)
        requestID += 1
        let id = requestID
        status = "Шукаю підказку…"
        requestTask = Task { [weak self] in
            guard let self else { return }
            let suggestion = action == .reply
                ? await self.reply?(snapshot.prefix, snapshot.after, snapshot.bundleID)
                : await self.propose?(snapshot.prefix, snapshot.after)
            guard !Task.isCancelled, id == self.requestID else { return }
            guard !self.tinyVoiceBusy(), let current = self.focusedSnapshot(), self.sameContext(snapshot, current) else {
                self.invalidateSuggestion(keepStatus: true)
                return
            }
            guard let suggestion, !suggestion.text.isEmpty else {
                if self.status == "Шукаю підказку…" { self.status = "Немає підказки" }
                return
            }
            self.active = ActiveSuggestion(
                value: suggestion,
                remaining: suggestion.text,
                sourceSnapshot: current,
                snapshot: current,
                isReply: action == .reply
            )
            self.lastSuggestion = suggestion.text
            self.overlay.show(
                suggestion.text,
                source: suggestion.origin,
                at: current.caretRect,
                mode: action == .reply ? .deep : .quick,
                asPill: current.after.prefix { !$0.isNewline }.contains { !$0.isWhitespace }
            )
            self.status = "Tab — слово · ⇧Tab — усе · Esc — сховати"
        }
    }

    /// Asynchronously revalidates target invariants and performs text insertion.
    /// Runs on MainActor outside the raw CGEventTap callback thread to protect macOS watchdog timeouts.
    private func performAcceptance(all: Bool) async {
        guard !Task.isCancelled,
              enabled,
              !tinyVoiceBusy(),
              var active,
              let current = focusedSnapshot(freshBrowserCheck: true),
              sameContext(active.snapshot, current) else {
            invalidateSuggestion(keepStatus: true)
            return
        }

        // Fail-closed revalidation against immutable origin source snapshot (prevent tab/window switch races)
        guard active.sourceSnapshot.pid == current.pid,
              active.sourceSnapshot.bundleID == current.bundleID,
              active.sourceSnapshot.windowID == current.windowID,
              active.sourceSnapshot.browserURL == current.browserURL,
              active.sourceSnapshot.isPrivateWindow == current.isPrivateWindow,
              active.sourceSnapshot.privateWindowKnown == current.privateWindowKnown else {
            invalidateSuggestion(keepStatus: true)
            return
        }

        let expectedTarget = Self.makeTargetSnapshot(from: active.snapshot)
        let currentTarget = Self.makeTargetSnapshot(from: current)
        let validation = TargetSafetyValidator.validateForInsertion(
            expected: expectedTarget,
            current: currentTarget,
            tinyVoiceBusy: tinyVoiceBusy()
        )
        guard validation == .valid, !Task.isCancelled else {
            invalidateSuggestion(keepStatus: true)
            return
        }

        let accepted: String
        let remainder: String
        if all || active.isReply {
            accepted = active.remaining
            remainder = ""
        } else {
            let split = CompletionBlocks.nextWord(active.remaining)
            accepted = split.head
            remainder = split.rest
        }
        guard !accepted.isEmpty else {
            invalidateSuggestion()
            return
        }

        let replaceCharacters = active.value.replaceCharacters
        let removed = String(current.prefix.suffix(replaceCharacters))
        let removedUTF16 = (removed as NSString).length
        postDelete(count: replaceCharacters)
        postText(accepted)

        guard !remainder.isEmpty else {
            lastSuggestion = accepted
            self.active = nil
            overlay.hide()
            if active.isAutomatic { automaticPreviewState = .idle }
            status = "Вставлено"
            scheduleRefresh(after: .milliseconds(220))
            return
        }

        let prefix = String(current.prefix.dropLast(replaceCharacters)) + accepted
        let fullValue = (current.fullValue as NSString).replacingCharacters(
            in: NSRange(location: current.selection.location - removedUTF16, length: removedUTF16),
            with: accepted
        )
        active.value.replaceCharacters = 0
        active.remaining = remainder
        active.snapshot = Snapshot(
            element: current.element,
            pid: current.pid,
            bundleID: current.bundleID,
            windowID: current.windowID,
            windowTitle: current.windowTitle,
            browserURL: current.browserURL,
            isPrivateWindow: current.isPrivateWindow,
            privateWindowKnown: current.privateWindowKnown,
            selection: CFRange(
                location: current.selection.location
                    - removedUTF16
                    + (accepted as NSString).length,
                length: 0
            ),
            fullValue: fullValue,
            prefix: prefix,
            after: current.after,
            caretRect: CGRect(
                x: current.caretRect.maxX,
                y: current.caretRect.minY,
                width: 1,
                height: current.caretRect.height
            )
        )
        self.active = active
        lastSuggestion = remainder
        overlay.show(
            remainder,
            source: active.value.origin,
            at: active.snapshot.caretRect,
            mode: active.isReply ? .deep : .quick,
            asPill: true
        )
    }

    private func focusedSnapshot(freshBrowserCheck: Bool = true, skipBrowserAppleScript: Bool = false) -> Snapshot? {
        guard AXIsProcessTrusted() else {
            status = "Потрібен доступ Accessibility"
            return nil
        }
        guard !IsSecureEventInputEnabled() else {
            status = "Пауза: захищене введення"
            return nil
        }
        guard !Self.composingInputSourceIsActive() else {
            status = "Пауза: активний метод введення"
            return nil
        }

        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.15)
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            system,
            kAXFocusedUIElementAttribute as CFString,
            &focusedRef
        ) == .success,
        let focusedRef,
        CFGetTypeID(focusedRef) == AXUIElementGetTypeID() else {
            status = "Немає доступного текстового поля"
            return nil
        }
        let element = focusedRef as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.15)

        guard let role: String = Self.attribute(element, kAXRoleAttribute),
              ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(role),
              (Self.attribute(element, kAXSubroleAttribute) as String?) != "AXSecureTextField",
              !Self.looksCredentialRelated(element) else {
            status = "Це поле не підтримується"
            return nil
        }

        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success,
              pid != ProcessInfo.processInfo.processIdentifier,
              let application = NSRunningApplication(processIdentifier: pid) else { return nil }
        let bundleID = application.bundleIdentifier ?? ""
        appName = application.localizedName ?? bundleID
        let identity = (bundleID + " " + appName).lowercased()
        guard !Self.excludedBundleFragments.contains(where: identity.contains) else {
            status = "Пауза для \(appName)"
            return nil
        }

        let allowlistConfig = TargetAllowlistConfig.load(from: .standard)
        let verdict = allowlistConfig.isAllowed(bundleID: bundleID, appName: appName)
        guard verdict == .allowed,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
            switch verdict {
            case .deniedDisabled:
                status = "Автодоповнення вимкнено в налаштуваннях"
            case .deniedExcluded(let reason):
                status = reason
            case .deniedNotInAllowlist:
                status = "Програма '\(appName)' не в списку дозволених; поле має бути активним"
            case .deniedEmptyBundleID, .allowed:
                status = "Поле має належати активній дозволеній програмі"
            }
            return nil
        }

        var axWindowRef: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(element, kAXWindowAttribute as CFString, &axWindowRef)
        let axWindow = axWindowRef as! AXUIElement?
        let windowTitle: String = axWindow.flatMap { Self.attribute($0, kAXTitleAttribute) } ?? ""
        var browserURL: URL?
        var isPrivateWindow: Bool?
        var privateWindowKnown: Bool?

        guard let windowID = Self.resolveWindowID(pid: pid, axWindow: axWindow) else {
            status = "Не вдалося ідентифікувати активне вікно"
            return nil
        }

        // Strict browser privacy check BEFORE reading AXValue:
        if BrowserMetadataHelper.isKnownBrowser(bundleID: bundleID) {
            // In polling mode (skipBrowserAppleScript = true), if we already hold an active suggestion
            // with matching window identity, reuse its verified browser metadata to prevent AppleScript IPC spam.
            let heldSnapshot = active?.snapshot ?? pendingAutomaticSnapshot
            if !freshBrowserCheck,
               skipBrowserAppleScript,
               let heldSnapshot,
               heldSnapshot.pid == pid,
               heldSnapshot.windowID == windowID,
               heldSnapshot.windowTitle == windowTitle {
                browserURL = heldSnapshot.browserURL
                isPrivateWindow = heldSnapshot.isPrivateWindow
                privateWindowKnown = heldSnapshot.privateWindowKnown
            } else {
                let eval = BrowserMetadataHelper.inspectBrowser(
                    bundleID: bundleID,
                    windowTitle: windowTitle,
                    axWindow: axWindow,
                    appAllowed: true,
                    windowID: windowID
                )
                switch eval {
                case .success(let meta):
                    if meta.isPrivateWindow == true || meta.privateWindowKnown != true {
                        status = "Браузер у приватному або неперевіреному режимі — читання поля заборонено"
                        return nil
                    }
                    browserURL = meta.browserURL
                    isPrivateWindow = meta.isPrivateWindow
                    privateWindowKnown = meta.privateWindowKnown
                case .failure(let failure):
                    status = failure.description
                    return nil
                }
            }
        }

        guard !Self.hasMarkedText(element),
              let selection = selectedRange(element), selection.length == 0,
              let value: String = Self.attribute(element, kAXValueAttribute) else {
            status = "Пауза: виділення або композиція тексту"
            return nil
        }
        let nsValue = value as NSString
        guard selection.location >= 0, selection.location <= nsValue.length else { return nil }
        let beforeStart = max(0, selection.location - 1_200)
        let afterLength = min(300, nsValue.length - selection.location)
        let prefix = nsValue.substring(with: NSRange(
            location: beforeStart,
            length: selection.location - beforeStart
        ))
        let after = nsValue.substring(with: NSRange(location: selection.location, length: afterLength))
        guard !Self.looksMasked(prefix), let caretRect = caretRect(element, selection: selection) else {
            status = "Немає надійної позиції курсора"
            return nil
        }

        let appIdentity = TargetAppIdentity(pid: pid, bundleID: bundleID, appName: appName)
        let windowIdentity = TargetWindowIdentity(
            windowID: windowID,
            windowTitle: windowTitle,
            isFrontmost: true,
            isBrowser: BrowserMetadataHelper.isKnownBrowser(bundleID: bundleID),
            browserURL: browserURL,
            isPrivateWindow: isPrivateWindow,
            privateWindowKnown: privateWindowKnown
        )
        let elementIdentity = TargetElementIdentity(
            role: role,
            subrole: Self.attribute(element, kAXSubroleAttribute),
            title: Self.attribute(element, kAXTitleAttribute),
            placeholder: Self.attribute(element, kAXPlaceholderValueAttribute),
            elementDescription: Self.attribute(element, kAXDescriptionAttribute),
            isFocused: true,
            isEditable: true,
            axElement: element
        )
        let contentIdentity = TargetContentSnapshot(
            textValue: value,
            prefix: prefix,
            after: after,
            selectedRange: selection,
            caretRect: caretRect,
            isSecureField: (Self.attribute(element, kAXSubroleAttribute) as String?) == "AXSecureTextField" || Self.looksCredentialRelated(element),
            hasMarkedText: Self.hasMarkedText(element)
        )
        let candidate = TargetCandidate(element: elementIdentity, content: contentIdentity, isReplyTarget: true)
        let resolved = TargetResolver.resolveTarget(
            from: [candidate],
            app: appIdentity,
            window: windowIdentity,
            allowlist: allowlistConfig,
            tinyVoiceBusy: tinyVoiceBusy()
        )
        guard case .resolved = resolved else {
            switch resolved {
            case .needsUserFocus(let reason), .ambiguous(_, let reason), .noTarget(let reason):
                status = reason
            case .denied(let denial):
                switch denial {
                case .accessibilityNotGranted: status = "Потрібен доступ Accessibility"
                case .appNotAllowed(let id): status = "Програма '\(id)' не дозволена"
                case .sensitiveAppExcluded(let reason): status = reason
                case .secureField, .secureEventInputActive: status = "Пауза: захищене поле"
                case .activeIMEComposition: status = "Пауза: активний метод введення"
                case .browserPrivacyUnknown, .privateBrowserWindow, .browserURLInvalidOrSecret:
                    status = "Браузер у приватному режимі або неперевірена URL"
                case .tinyVoiceActive: status = "Пауза: tinyVoice записує звук"
                }
            case .resolved:
                break
            }
            return nil
        }

        return Snapshot(
            element: element,
            pid: pid,
            bundleID: bundleID,
            windowID: windowID,
            windowTitle: windowTitle,
            browserURL: browserURL,
            isPrivateWindow: isPrivateWindow,
            privateWindowKnown: privateWindowKnown,
            selection: selection,
            fullValue: value,
            prefix: prefix,
            after: after,
            caretRect: caretRect
        )
    }

    private func sameContext(_ expected: Snapshot, _ current: Snapshot) -> Bool {
        expected.pid == current.pid
            && expected.bundleID == current.bundleID
            && expected.windowID == current.windowID
            && expected.windowTitle == current.windowTitle
            && expected.browserURL == current.browserURL
            && expected.isPrivateWindow == current.isPrivateWindow
            && expected.privateWindowKnown == current.privateWindowKnown
            && expected.selection.location == current.selection.location
            && expected.selection.length == current.selection.length
            && expected.fullValue == current.fullValue
            && expected.prefix == current.prefix
            && expected.after == current.after
            && CFEqual(expected.element, current.element)
    }

    private func invalidateSuggestion(keepStatus: Bool = false) {
        let cancelledAutomatic = automaticTask != nil || automaticRequestPending || active?.isAutomatic == true
        requestID += 1
        automaticTask?.cancel()
        automaticTask = nil
        automaticRequestPending = false
        pendingAutomaticSnapshot = nil
        requestTask?.cancel()
        requestTask = nil
        insertionTask?.cancel()
        insertionTask = nil
        active = nil
        lastSuggestion = ""
        overlay.hide()
        if cancelledAutomatic {
            automaticPreviewState = automaticEnabled ? .cancelled : .idle
        }
        if enabled, !keepStatus { status = "Автодоповнення увімкнено" }
    }

    private func postDelete(count: Int) {
        guard count > 0 else { return }
        let source = CGEventSource(stateID: .hidSystemState)
        for _ in 0..<count {
            for down in [true, false] {
                guard let event = CGEvent(
                    keyboardEventSource: source,
                    virtualKey: 0x33,
                    keyDown: down
                ) else { continue }
                event.flags = []
                event.setIntegerValueField(.eventSourceUserData, value: Self.injectionTag)
                event.post(tap: .cghidEventTap)
            }
        }
    }
    func invalidateContext() {
        refreshTask?.cancel()
        invalidateSuggestion()
    }

    private func postText(_ text: String, chunkSize: Int = 16) {
        guard !text.isEmpty else { return }
        let source = CGEventSource(stateID: .hidSystemState)
        for chunk in CompletionBlocks.utf16Chunks(Array(text.utf16), chunkSize: chunkSize) {
            for down in [true, false] {
                guard let event = CGEvent(
                    keyboardEventSource: source,
                    virtualKey: 0,
                    keyDown: down
                ) else { continue }
                chunk.withUnsafeBufferPointer {
                    event.keyboardSetUnicodeString(
                        stringLength: $0.count,
                        unicodeString: $0.baseAddress
                    )
                }
                event.flags = []
                event.setIntegerValueField(.eventSourceUserData, value: Self.injectionTag)
                event.post(tap: .cghidEventTap)
            }
        }
    }

    private func selectedRange(_ element: AXUIElement) -> CFRange? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element,
            kAXSelectedTextRangeAttribute as CFString,
            &ref
        ) == .success,
        let ref,
        CFGetTypeID(ref) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        return AXValueGetValue(ref as! AXValue, .cfRange, &range) ? range : nil
    }

    private func caretRect(_ element: AXUIElement, selection: CFRange) -> CGRect? {
        var range = selection
        guard let rangeValue = AXValueCreate(.cfRange, &range) else { return nil }
        var rectRef: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            rangeValue,
            &rectRef
        ) == .success,
        let rectRef,
        CFGetTypeID(rectRef) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(rectRef as! AXValue, .cgRect, &rect),
              rect.height >= 4, rect.height < 200 else { return nil }
        let primary = NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.main
        rect.origin.y = (primary?.frame.height ?? 0) - rect.origin.y - rect.height
        rect.size.width = min(max(rect.width, 1), 2)
        return NSScreen.screens.contains(where: {
            $0.frame.insetBy(dx: -40, dy: -40).contains(CGPoint(x: rect.midX, y: rect.midY))
        }) ? rect : nil
    }

    private static func hasMarkedText(_ element: AXUIElement) -> Bool {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element,
            "AXTextInputMarkedRange" as CFString,
            &ref
        ) == .success,
        let ref,
        CFGetTypeID(ref) == AXValueGetTypeID() else { return false }
        var range = CFRange()
        return AXValueGetValue(ref as! AXValue, .cfRange, &range) && range.length > 0
    }

    private static func composingInputSourceIsActive() -> Bool {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let typeRef = TISGetInputSourceProperty(source, kTISPropertyInputSourceType) else {
            return false
        }
        let type = Unmanaged<CFString>.fromOpaque(typeRef).takeUnretainedValue() as String
        guard type == kTISTypeKeyboardInputMode as String else { return false }
        let mode = TISGetInputSourceProperty(source, kTISPropertyInputModeID).map {
            Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String
        }
        return mode != "com.apple.inputmethod.Roman"
    }

    private static func modifiersAreActive(_ flags: CGEventFlags) -> Bool {
        !flags.intersection([.maskShift, .maskControl, .maskAlternate, .maskCommand, .maskSecondaryFn]).isEmpty
    }

    private static func looksCredentialRelated(_ element: AXUIElement) -> Bool {
        let markers = [
            "password", "passcode", "passphrase", "credential", "пароль", "пін-код",
            "one-time code", "verification code", "код підтвердження"
        ]
        let labels = [
            attribute(element, kAXTitleAttribute) as String?,
            attribute(element, kAXDescriptionAttribute) as String?,
            attribute(element, kAXPlaceholderValueAttribute) as String?
        ].compactMap { $0?.lowercased() }.joined(separator: " ")
        return markers.contains(where: labels.contains)
    }

    private static func looksMasked(_ text: String) -> Bool {
        let tail = text.suffix(32)
        return tail.count >= 3 && tail.allSatisfy { "•●∙*".contains($0) }
    }

    private static func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &ref) == .success else { return nil }
        return ref as? T
    }

    /// Resolves the genuine CGWindowID for an application and its AX window using public CGWindowList APIs.
    /// Never uses private ABI shims like _AXUIElementGetWindow. Fails closed (returns nil) if unresolvable or ambiguous.
    static func resolveWindowID(pid: pid_t, axWindow: AXUIElement?) -> UInt32? {
        guard let windowInfoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }

        let pidWindows = windowInfoList.filter { info in
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t else { return false }
            return ownerPID == pid
        }

        guard !pidWindows.isEmpty else { return nil }

        // If axWindow is available, attempt to match using window frame/bounds
        if let axWindow {
            var posValue: CFTypeRef?
            var sizeValue: CFTypeRef?
            let hasPos = AXUIElementCopyAttributeValue(axWindow, kAXPositionAttribute as CFString, &posValue) == .success
            let hasSize = AXUIElementCopyAttributeValue(axWindow, kAXSizeAttribute as CFString, &sizeValue) == .success

            if hasPos, hasSize, let posValue, let sizeValue,
               CFGetTypeID(posValue) == AXValueGetTypeID(), CFGetTypeID(sizeValue) == AXValueGetTypeID() {
                var origin = CGPoint.zero
                var size = CGSize.zero
                if AXValueGetValue(posValue as! AXValue, .cgPoint, &origin) &&
                   AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) {
                    let axRect = CGRect(origin: origin, size: size)

                    // Find window matching bounds within a small tolerance for shadows/borders
                    let matches = pidWindows.filter { info in
                        guard let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                              let cgRect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else {
                            return false
                        }
                        let dx = abs(cgRect.origin.x - axRect.origin.x)
                        let dy = abs(cgRect.origin.y - axRect.origin.y)
                        let dw = abs(cgRect.width - axRect.width)
                        let dh = abs(cgRect.height - axRect.height)
                        return dx <= 25 && dy <= 25 && dw <= 25 && dh <= 25
                    }

                    if matches.count == 1, let winNum = matches[0][kCGWindowNumber as String] as? UInt32 {
                        return winNum
                    }
                    // Valid AX bounds were present but did not match exactly one window:
                    // MUST fail closed! Do NOT fall back to title or another window if geometry was contradictory.
                    return nil
                }
            }

            // Also check window title if bounds were absent
            if let axTitle: String = attribute(axWindow, kAXTitleAttribute), !axTitle.isEmpty {
                let titleMatches = pidWindows.filter { info in
                    guard let name = info[kCGWindowName as String] as? String else { return false }
                    return name == axTitle
                }
                if titleMatches.count == 1, let winNum = titleMatches[0][kCGWindowNumber as String] as? UInt32 {
                    return winNum
                }
                return nil
            }
        }

        // If no axWindow was supplied and exactly one on-screen window exists for this process, use it
        if axWindow == nil, pidWindows.count == 1, let winNum = pidWindows[0][kCGWindowNumber as String] as? UInt32 {
            return winNum
        }

        // Multiple, zero, or ambiguous matching windows: fail closed to prevent ambiguous targeting
        return nil
    }

    private static func makeTargetSnapshot(from snapshot: Snapshot) -> TargetSnapshot {
        let isBrowser = BrowserMetadataHelper.isKnownBrowser(bundleID: snapshot.bundleID)
        let app = TargetAppIdentity(
            pid: snapshot.pid,
            bundleID: snapshot.bundleID,
            appName: NSRunningApplication(processIdentifier: snapshot.pid)?.localizedName ?? snapshot.bundleID
        )
        let window = TargetWindowIdentity(
            windowID: snapshot.windowID,
            windowTitle: snapshot.windowTitle,
            isFrontmost: true,
            isBrowser: isBrowser,
            browserURL: snapshot.browserURL,
            isPrivateWindow: snapshot.isPrivateWindow,
            privateWindowKnown: snapshot.privateWindowKnown
        )
        let role: String = Self.attribute(snapshot.element, kAXRoleAttribute) ?? "AXTextField"
        let subrole: String? = Self.attribute(snapshot.element, kAXSubroleAttribute)
        let title: String? = Self.attribute(snapshot.element, kAXTitleAttribute)
        let placeholder: String? = Self.attribute(snapshot.element, kAXPlaceholderValueAttribute)
        let desc: String? = Self.attribute(snapshot.element, kAXDescriptionAttribute)
        let element = TargetElementIdentity(
            role: role,
            subrole: subrole,
            identifier: nil,
            title: title,
            placeholder: placeholder,
            elementDescription: desc,
            elementFrame: .zero,
            isFocused: true,
            isEditable: true,
            axElement: snapshot.element
        )
        let content = TargetContentSnapshot(
            textValue: snapshot.fullValue,
            prefix: snapshot.prefix,
            after: snapshot.after,
            selectedRange: snapshot.selection,
            caretRect: snapshot.caretRect,
            isSecureField: subrole == "AXSecureTextField" || looksCredentialRelated(snapshot.element),
            hasMarkedText: hasMarkedText(snapshot.element)
        )
        return TargetSnapshot(
            app: app,
            window: window,
            element: element,
            content: content
        )
    }
}

@MainActor
private enum SuggestionOverlayMode: Equatable {
    case quick
    case deep
}

@MainActor
private final class SuggestionOverlay {
    private let panel: NSPanel
    private let label = NSTextField(labelWithString: "")

    init() {
        panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        label.font = .systemFont(ofSize: 13)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.setAccessibilityElement(true)
        label.wantsLayer = true
        panel.contentView = label
    }

    func show(
        _ text: String,
        source: String,
        at caret: CGRect,
        mode: SuggestionOverlayMode,
        asPill: Bool,
        animate: Bool = true
    ) {
        let deep = mode == .deep
        let sourceName = source.isEmpty ? "Suggestion" : source
        label.stringValue = deep
            ? "Tab / Esc · ✦ \(sourceName) · Full reply\n\(text)"
            : "Tab · ✦ \(sourceName) · \(text)"
        label.setAccessibilityLabel(deep
            ? "Full reply from \(sourceName): \(text). Press Tab to insert or Escape to dismiss."
            : "Quick suggestion from \(sourceName): \(text). Press Tab to accept a word, Shift-Tab to accept all, or Escape to dismiss.")
        label.font = .systemFont(ofSize: deep ? 14 : 13, weight: deep ? .medium : .regular)
        label.textColor = deep ? .labelColor : .secondaryLabelColor
        label.maximumNumberOfLines = deep ? 5 : 1
        label.lineBreakMode = deep ? .byWordWrapping : .byTruncatingTail
        label.cell?.wraps = deep

        let pill = asPill || deep
        let padding = pill ? CGSize(width: deep ? 18 : 14, height: deep ? 14 : 7) : CGSize(width: 2, height: 2)
        label.backgroundColor = pill ? NSColor.windowBackgroundColor.withAlphaComponent(0.96) : .clear
        label.drawsBackground = pill
        label.layer?.cornerRadius = deep ? 10 : (pill ? 7 : 0)
        let widthLimit: CGFloat = deep ? 520 : 440
        let bounds = (label.stringValue as NSString).boundingRect(
            with: CGSize(width: widthLimit - padding.width, height: 220),
            options: deep ? [.usesLineFragmentOrigin, .usesFontLeading] : [],
            attributes: [.font: label.font!]
        )
        let width = deep ? widthLimit : min(widthLimit, ceil(bounds.width + padding.width))
        let height = max(caret.height, ceil(bounds.height + padding.height))
        let origin = pill
            ? CGPoint(x: caret.minX, y: caret.maxY + 5)
            : CGPoint(x: caret.maxX + 1, y: caret.minY)
        let frame = CGRect(origin: origin, size: CGSize(width: width, height: height))
        label.frame = CGRect(origin: .zero, size: CGSize(width: width, height: height))
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let shouldAnimate = animate && PreviewMotionPolicy.shouldAnimate(reduceMotion: reduceMotion)
        panel.alphaValue = shouldAnimate ? 0 : 1
        panel.setFrame(shouldAnimate ? frame.offsetBy(dx: 0, dy: -3) : frame, display: true)
        panel.orderFrontRegardless()
        if shouldAnimate {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.14
                panel.animator().alphaValue = 1
                panel.animator().setFrame(frame, display: true)
            }
        }
    }

    func hide() {
        panel.orderOut(nil)
    }
}
