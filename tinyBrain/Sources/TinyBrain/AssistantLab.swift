import AppKit
import ApplicationServices
import SwiftUI
import TinyBrainCore

@MainActor final class AssistantSession:ObservableObject {
    @Published var text="" {
        didSet { draftStore?.saveAssistantDraft(context: context, text: text) }
    }
    @Published var context="" {
        didSet { draftStore?.saveAssistantDraft(context: context, text: text) }
    }
    weak var draftStore: DraftStore?
    @Published var suggestion=""
    @Published var status="Поставте курсор у редактор. Fn — доповнення; Fn×2 — відповідь."
    @Published var sources:[SearchHit]=[]
    @Published var style:ReplyStyle { didSet { preferences.set(style.rawValue,forKey:"assistant.style") } }
    @Published var useKnowledge:Bool { didSet { preferences.set(useKnowledge,forKey:"assistant.knowledge") } }
    @Published var shortRoute:String { didSet { preferences.set(shortRoute,forKey:"assistant.shortRoute") } }
    @Published var replyRoute:String { didSet { preferences.set(replyRoute,forKey:"assistant.replyRoute") } }
    @Published var codexRoute:String { didSet { preferences.set(codexRoute,forKey:"assistant.codexRoute") } }
    @Published var shortEffort:String { didSet { preferences.set(shortEffort,forKey:"assistant.shortEffort") } }
    @Published var replyEffort:String { didSet { preferences.set(replyEffort,forKey:"assistant.replyEffort") } }
    @Published var codexEffort:String { didSet { preferences.set(codexEffort,forKey:"assistant.codexEffort") } }
    @Published var shortFast:Bool { didSet { preferences.set(shortFast,forKey:"assistant.shortFast") } }
    @Published var replyFast:Bool { didSet { preferences.set(replyFast,forKey:"assistant.replyFast") } }
    @Published var codexFast:Bool { didSet { preferences.set(codexFast,forKey:"assistant.codexFast") } }
    @Published var externalKnowledgeAllowed=false
    var availableReplyModels:[ModelChoice]=[]
    @Published var busy=false
    @Published var armed=false
    @Published var action:AssistantAction = .complete
    weak var editor:AssistantTextView?
    private var task:Task<Void,Never>?
    private var revision=UUID()
    private var snapshot=""
    private var selection=NSRange(location:0,length:0)
    var store:BrainStore?
    private var runtime:Process?
    private let preferences:UserDefaults
    init(preferences:UserDefaults = .standard) {
        self.preferences=preferences
        style=preferences.string(forKey:"assistant.style").flatMap(ReplyStyle.init(rawValue:)) ?? .natural
        useKnowledge=preferences.object(forKey:"assistant.knowledge") as? Bool ?? true
        shortRoute=preferences.string(forKey:"assistant.shortRoute") ?? ""
        replyRoute=preferences.string(forKey:"assistant.replyRoute") ?? ""
        codexRoute=preferences.string(forKey:"assistant.codexRoute") ?? ""
        shortEffort=preferences.string(forKey:"assistant.shortEffort") ?? "auto"
        replyEffort=preferences.string(forKey:"assistant.replyEffort") ?? "auto"
        codexEffort=preferences.string(forKey:"assistant.codexEffort") ?? "auto"
        shortFast=preferences.bool(forKey:"assistant.shortFast")
        replyFast=preferences.bool(forKey:"assistant.replyFast")
        codexFast=preferences.bool(forKey:"assistant.codexFast")
    }

    func startRuntime() {
        guard runtime?.isRunning != true else { status="Локальний процес уже працює"; return }
        let process=Process(); process.executableURL=URL(fileURLWithPath:"/Applications/Ollama.app/Contents/Resources/ollama")
        process.arguments=["serve"]
        var env=ProcessInfo.processInfo.environment
        env["OLLAMA_HOST"]="127.0.0.1:11435"; env["OLLAMA_NO_CLOUD"]="1"
        env["OLLAMA_KEEP_ALIVE"]="2m"; env["OLLAMA_DEBUG_LOG_REQUESTS"]="false"
        for key in ["HTTP_PROXY","HTTPS_PROXY","ALL_PROXY","http_proxy","https_proxy","all_proxy"] { env.removeValue(forKey:key) }
        process.environment=env; process.standardOutput=FileHandle.nullDevice; process.standardError=FileHandle.nullDevice
        do { try process.run(); runtime=process; status="Запуск локального Ollama :11435. Перед кожним запитом перевіряється cloud.disabled." }
        catch { status="Не вдалося запустити наявний Ollama: \(error.localizedDescription)" }
    }
    func cancel() {
        revision=UUID(); task?.cancel(); task=nil; busy=false; suggestion=""; editor?.needsDisplay=true
    }
    func edited() {
        cancel()
        if armed { request(.complete,delay:true) }
    }
    func stop() { armed=false; cancel(); status="Скасовано" }
    func request(_ action:AssistantAction,delay:Bool=false) {
        guard let editor, !editor.hasMarkedText() else { return }
        cancel(); self.action=action
        let raw=editor.string as NSString, range=editor.selectedRange()
        guard range.length == 0, range.location <= raw.length else { status="Зніміть виділення й поставте курсор у місце вставлення"; return }
        snapshot=editor.string; selection=range
        let before=raw.substring(to:range.location), after=raw.substring(from:range.location)
        let needsBoundary = action == .complete && before.last?.isWhitespace != true
        let promptBefore = needsBoundary ? before + " " : before
        let context=self.context, style=self.style, token=revision
        let route = action == .reply ? replyRoute : shortRoute
        let choice = availableReplyModels.first(where: { $0.id == route })
        let effort = action == .reply ? replyEffort : shortEffort
        let fast = action == .reply ? replyFast : shortFast
        guard let choice else {
            status="Обрана модель відповіді недоступна. Оновіть канали або виберіть іншу."; armed=false; return
        }
        armed = action == .complete && choice.channel == .ollama
        guard !(before+context).trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {
            status="Додайте текст або контекст розмови"; armed=false; return
        }
        let canUseKnowledge = Self.shouldUseKnowledge(
            useKnowledge, replyChoice: choice,
            externalAllowed: action == .reply && externalKnowledgeAllowed
        )
        sources=canUseKnowledge ? ((try? store?.search(String((context+" "+before).suffix(1000)),limit:3)) ?? []) : []
        let sources=self.sources
        busy=true; status="Готую \(action == .complete ? "коротку підказку" : "відповідь") через \(choice.title)…"
        task=Task { [weak self] in
            do {
                if delay { try await Task.sleep(for:.milliseconds(400)) }
                let result=try await ModelChannels.generate(
                    action: action, using: choice, before: promptBefore, after: after,
                    context: context, sources: sources, style: style,
                    effort: effort == "auto" ? nil : effort, fast: fast,
                    requireTrustedProcess: delay
                )
                let insertion: String
                if action == .complete {
                    guard let normalized = CompletionBlocks.normalizeModelOutput(result, prefix: promptBefore, after: after) else {
                        throw ModelChannelError.invalidResponse("Модель не повернула безпечне продовження тексту.")
                    }
                    insertion = needsBoundary ? " " + normalized : normalized
                } else {
                    insertion = result
                }
                guard let self, !Task.isCancelled, token == self.revision, self.editor?.string == self.snapshot,
                      self.editor?.selectedRange() == self.selection else { return }
                let current=(try? self.store?.records()) ?? []
                guard sources.allSatisfy({ source in current.contains(where:{$0 == source.record}) }) else {
                    self.busy=false; self.status="Джерела змінились. Запустіть запит знову."; return
                }
                self.suggestion=insertion; self.busy=false
                self.status="\(choice.title) · \(sources.count) джерел · Tab — \(action == .reply ? "вставити відповідь" : "слово") · ⇧Tab — усе · Esc — скасувати"
                self.editor?.needsDisplay=true
            } catch {
                guard let self, !Task.isCancelled, token == self.revision else { return }
                self.busy=false; self.status=error.localizedDescription
            }
        }
    }
    func accept(all:Bool) {
        guard let editor, !suggestion.isEmpty, !editor.hasMarkedText(), editor.string == snapshot,
              editor.selectedRange() == selection else { cancel(); return }
        let split = all || action == .reply ? (head:suggestion,rest:"") : CompletionBlocks.nextWord(suggestion)
        let rest=split.rest; armed=false
        editor.insertText(split.head,replacementRange:selection)
        text=editor.string; snapshot=text; selection=editor.selectedRange(); suggestion=rest
        status=rest.isEmpty ? "Вставлено в редактор. Нічого не надіслано." : "Tab — наступне слово · ⇧Tab — решта"
        editor.needsDisplay=true
    }

    static func shouldUseKnowledge(_ enabled:Bool, replyChoice:ModelChoice?, externalAllowed:Bool) -> Bool {
        enabled && (replyChoice == nil || replyChoice?.channel == .ollama || externalAllowed)
    }
}

struct AssistantLab:View {
    @EnvironmentObject private var model:BrainModel
    @ObservedObject var session:AssistantSession
    @ObservedObject var controller:AutocompleteController
    private var primaryChoices:[ModelChoice] { Self.visiblePrimaryChoices(from:model.channelInventory.choices) }

    static func visiblePrimaryChoices(from choices:[ModelChoice]) -> [ModelChoice] {
        ModelRoutePolicy.visibleChoices(choices)
    }

    static func unavailableRouteLabel(selectedID:String, choices:[ModelChoice]) -> String? {
        guard !selectedID.isEmpty else { return nil }
        guard !ModelRoutePolicy.visibleChoices(choices).contains(where:{$0.id == selectedID}) else { return nil }
        guard let choice = choices.first(where:{$0.id == selectedID}) else { return "\(selectedID) · недоступна" }
        return "\(choice.channel.rawValue.capitalized) · \(choice.title) — локальний fallback прихований, поки доступна онлайн-модель"
    }

    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Text("Помічник · моделі").font(.title.bold())
                Text("Два маршрути покривають письмо й роботу з контекстом. Онлайн-моделі мають пріоритет; локальний варіант з’являється лише коли онлайн-канали недоступні.")
                    .font(.callout).foregroundStyle(.secondary)
                if !AXIsProcessTrusted() {
                    VStack(alignment:.leading,spacing:6) {
                        Label("Fn і Tab в інших програмах зараз не працюють: tinyBrain не має Accessibility", systemImage:"exclamationmark.triangle.fill")
                            .font(.callout.bold())
                        Text("Внутрішній редактор нижче працює окремо. Після дозволу macOS збережений системний перемикач відновиться при поверненні в tinyBrain.")
                            .font(.caption)
                        Button("Відкрити Accessibility") { controller.requestPermission() }
                    }
                    .padding(12)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .background(.orange.opacity(0.14),in:RoundedRectangle(cornerRadius:10))
                } else if !controller.enabled {
                    HStack {
                        Label("Системні Fn і Tab вимкнені",systemImage:"keyboard")
                        Button("Увімкнути") { controller.setEnabled(true) }
                    }
                    .font(.callout)
                } else if FnConflictGuard.tinyVoiceUsesFn() {
                    Label("Fn зайнятий tinyVoice; змініть клавішу одного застосунку",systemImage:"exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.orange)
                } else {
                    Label("Системні Fn і Tab: \(controller.status)",systemImage:"keyboard")
                        .font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Picker("Стиль",selection:$session.style) { ForEach(ReplyStyle.allCases,id:\.self) { Text($0.rawValue).tag($0) } }
                    Toggle("Знання",isOn:$session.useKnowledge)
                }.onChange(of:session.style) { _,_ in session.stop(); model.autocomplete.invalidateContext() }
                    .onChange(of:session.useKnowledge) { _,_ in session.stop(); model.autocomplete.invalidateContext() }
                VStack(alignment:.leading,spacing:12) {
                    Text("Основні маршрути").font(.title3.bold())
                    modelRole("Швидке письмо · Fn", symbol:"bolt.fill", detail:"Продовження, коротке доповнення й окрема перевірка тексту.",
                              selection:Binding(get:{session.shortRoute},set:{model.selectFastRoute($0)}))
                        .onChange(of:session.shortRoute) { _,_ in
                            session.stop(); session.shortEffort="auto"; session.shortFast=false
                            model.autocomplete.invalidateContext(); model.clearWritingSuggestion()
                            model.updateShortRouteRepeatPolicy()
                        }
                    if let fastChoice = model.fastChoice, fastChoice.channel != .ollama {
                        Text("Ручний Fn передає текст біля курсора до \(fastChoice.title). Фоновий preview залишається локальним.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    modelRole("Розумний мозок · Fn×2", symbol:"brain.head.profile", detail:"Відповіді, пам’ять, аналіз зустрічей та обговорення.",
                              selection:Binding(get:{session.replyRoute},set:{model.selectSmartRoute($0)}))
                        .onChange(of:session.replyRoute) { _,_ in
                            session.stop(); session.replyEffort="auto"; session.replyFast=false
                            session.externalKnowledgeAllowed=false
                            model.autocomplete.invalidateContext(); model.clearWritingSuggestion()
                        }
                    if let smartChoice = model.smartChoice, smartChoice.channel != .ollama {
                        Toggle("Дозволити зовнішній моделі уривки з моєї бази знань", isOn:$session.externalKnowledgeAllowed)
                            .font(.caption)
                            .onChange(of:session.externalKnowledgeAllowed) { _,_ in
                                session.stop(); model.autocomplete.invalidateContext(); model.clearWritingSuggestion()
                            }
                        Text("Дозвіл на уривки діє лише до закриття tinyBrain. Fn×2 може передати видимий контекст; фонове сканування локальне, а повний онлайн-аналіз матеріалу потребує окремого перегляду й підтвердження.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text("Контекст розмови / запит, на який відповідаємо").font(.headline)
                TextEditor(text:$session.context).font(.body).frame(height:85).padding(8)
                    .background(.quaternary,in:RoundedRectangle(cornerRadius:8))
                    .onChange(of:session.context) { _,_ in session.stop() }
                Text("Твій текст — підказка з’являється біля курсора").font(.headline)
                AssistantEditor(session:session).frame(height:170)
                    .overlay(RoundedRectangle(cornerRadius:8).stroke(.secondary.opacity(0.3)))
                HStack {
                    Button("Доповнити · Fn") { session.editor?.window?.makeFirstResponder(session.editor); session.request(.complete) }
                    Button("Відповісти · Fn×2") { session.editor?.window?.makeFirstResponder(session.editor); session.request(.reply) }
                        .disabled(model.smartChoice == nil)
                    Button("Скасувати") { session.stop() }.disabled(!session.busy && session.suggestion.isEmpty && !session.armed)
                    if session.busy { ProgressView().controlSize(.small) }
                }
                Text(session.status).font(.caption).textSelection(.enabled)
                if !session.suggestion.isEmpty {
                    Text("Повна пропозиція (ще не вставлена)").font(.caption.bold())
                    Text(session.suggestion).foregroundStyle(.secondary).textSelection(.enabled)
                    Button("Прийняти все") { session.accept(all:true) }
                }
                if !session.sources.isEmpty {
                    DisclosureGroup("Використаний контекст: \(session.sources.count) джерел") {
                        ForEach(session.sources) { hit in VStack(alignment:.leading) {
                            Text(hit.record.title).font(.caption.bold())
                            Text(hit.excerpt).font(.caption).textSelection(.enabled)
                        }.padding(.vertical,4) }
                    }
                }
                Divider()
                Text("В інших програмах автоматичний preview можна ввімкнути у «Підключеннях»; він працює локально й нічого не вставляє сам. Fn×2 читає видиме вікно за запитом. Окрема екранна пам’ять збирає контекст постійно лише після явного ввімкнення.")
                    .font(.caption).foregroundStyle(.secondary)
                DisclosureGroup("Розширені налаштування") {
                    VStack(alignment:.leading,spacing:10) {
                        if let choice = model.fastChoice {
                            Text("Швидке письмо · \(choice.title)").font(.subheadline.weight(.semibold))
                            routeOptions(choice,effort:$session.shortEffort,fast:$session.shortFast)
                        }
                        if let choice = model.smartChoice {
                            Text("Розумний мозок · \(choice.title)").font(.subheadline.weight(.semibold))
                            routeOptions(choice,effort:$session.replyEffort,fast:$session.replyFast)
                        }
                        if model.isRefreshingChannels {
                            ProgressView("Шукаю й перевіряю моделі…").controlSize(.small)
                        }
                        Text("Стан каналів").font(.subheadline.weight(.semibold))
                        LabeledContent("Claude",value:model.channelInventory.claudeStatus)
                        LabeledContent("Codex",value:model.channelInventory.codexStatus)
                        if !model.channelInventory.choices.contains(where:{$0.channel != .ollama}) {
                            LabeledContent("Локальний fallback",value:model.previewModel ?? "недоступний")
                            Text(model.modelStatus).font(.caption).foregroundStyle(.secondary)
                            Text("Фоновий preview використовує локальний Ollama з перевіркою cloud.disabled.")
                                .font(.caption).foregroundStyle(.secondary)
                            Button("Запустити локальний runtime") { session.startRuntime() }
                        }
                        Button(model.isRefreshingChannels ? "Перевіряю моделі…" : "Оновити моделі та канали") {
                            Task { await model.refreshModels(forceClaudeProbe:true) }
                        }.disabled(model.isRefreshingChannels)
                    }
                    .padding(.top,8)
                }
            }.padding(26)
        }.onAppear {
            syncAvailableRoutes()
            normalizeRouteOptions()
            model.updateShortRouteRepeatPolicy()
        }
        .onChange(of:model.channelInventory.choices) { _,_ in syncAvailableRoutes(); normalizeRouteOptions() }
        .onDisappear { session.stop() }
    }

    private func syncAvailableRoutes() {
        session.availableReplyModels = model.channelInventory.choices
    }

    private func normalizeRouteOptions() {
        if let quick = model.channelInventory.choices.first(where: { $0.id == session.shortRoute }) {
            if !quick.capabilities.reasoningEfforts.contains(session.shortEffort) { session.shortEffort="auto" }
            if !quick.capabilities.supportsFast { session.shortFast=false }
        }
        if let full = model.channelInventory.choices.first(where: { $0.id == session.replyRoute }) {
            if !full.capabilities.reasoningEfforts.contains(session.replyEffort) { session.replyEffort="auto" }
            if !full.capabilities.supportsFast { session.replyFast=false }
        }
    }

    @ViewBuilder private func modelRole(_ title:String, symbol:String, detail:String,selection:Binding<String>) -> some View {
        VStack(alignment:.leading,spacing:8) {
            Label(title,systemImage:symbol).font(.headline)
            Text(detail).font(.caption).foregroundStyle(.secondary)
            Picker(title,selection:selection) {
                if let unavailableLabel = Self.unavailableRouteLabel(
                    selectedID:selection.wrappedValue,choices:model.channelInventory.choices
                ) {
                    Text(unavailableLabel).tag(selection.wrappedValue).disabled(true)
                }
                if selection.wrappedValue.isEmpty {
                    Text("Не вибрано — потрібен вибір моделі").tag("")
                }
                ForEach(primaryChoices) { choice in
                    Text("\(choice.channel.rawValue.capitalized) · \(choice.title)").tag(choice.id)
                }
            }
            .labelsHidden()
            .disabled(primaryChoices.isEmpty)
            .accessibilityIdentifier(title == "Швидке письмо · Fn" ? "assistant.fastRoutePicker" : "assistant.smartRoutePicker")
            if let choice = model.channelInventory.choices.first(where:{$0.id == selection.wrappedValue}) {
                Label(choice.channel == .ollama ? "Локальний варіант" : "Онлайн · \(choice.channel.rawValue.capitalized)",
                      systemImage:choice.channel == .ollama ? "internaldrive" : "network")
                    .font(.caption).foregroundStyle(.secondary)
            } else if !selection.wrappedValue.isEmpty {
                Text("Модель недоступна; запит не буде тихо перенаправлено.")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(14)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background(.quaternary,in:RoundedRectangle(cornerRadius:12,style:.continuous))
    }

    @ViewBuilder private func routeOptions(_ choice: ModelChoice, effort: Binding<String>, fast: Binding<Bool>) -> some View {
        if choice.channel == .ollama {
            Label("Локально · без витрат кредитів", systemImage:"internaldrive")
                .font(.caption).foregroundStyle(.secondary)
        } else if choice.capabilities.reasoningEfforts.isEmpty {
            Text("Reasoning: модель ще не підтверджена")
                .font(.caption).foregroundStyle(.secondary)
        } else {
            Picker("Reasoning", selection:effort) {
                Text("Авто").tag("auto")
                ForEach(choice.capabilities.reasoningEfforts, id:\.self) { Text($0.capitalized).tag($0) }
            }
        }
        if choice.capabilities.supportsFast {
            Toggle("Fast · підвищене використання кредитів", isOn:fast)
                .font(.caption)
        } else if choice.channel != .ollama {
            Text("Fast: недоступний або не підтверджений для цієї моделі")
                .font(.caption).foregroundStyle(.secondary)
        }
        if choice.channel == .claude, choice.effectiveModel == nil {
            Button(model.isProbingClaude ? "Перевіряю Claude…" : "Перевірити можливості Claude") {
                Task { await model.probeClaude(alias: choice.model) }
            }
            .disabled(model.isProbingClaude)
            Text("Перевірка робить один синтетичний запит у стандартному режимі; Fast не вмикається.")
                .font(.caption2).foregroundStyle(.secondary)
            if let status = model.claudeProbeStatus { Text(status).font(.caption).foregroundStyle(.secondary) }
        }
    }
}

struct AssistantEditor:NSViewRepresentable {
    @ObservedObject var session:AssistantSession
    func makeNSView(context:Context)->NSScrollView {
        let scroll=NSScrollView(); scroll.hasVerticalScroller=true; scroll.borderType = .noBorder
        let editor=AssistantTextView(); editor.session=session; editor.delegate=editor
        editor.isRichText=false; editor.isAutomaticQuoteSubstitutionEnabled=false
        editor.font = .systemFont(ofSize:15); editor.textColor = .labelColor
        editor.backgroundColor = .textBackgroundColor; editor.textContainerInset=NSSize(width:12,height:12)
        editor.minSize=NSSize(width:0,height:170); editor.maxSize=NSSize(width:CGFloat.greatestFiniteMagnitude,height:CGFloat.greatestFiniteMagnitude)
        editor.isVerticallyResizable=true; editor.isHorizontallyResizable=false; editor.autoresizingMask = [.width]
        editor.textContainer?.widthTracksTextView=true; editor.string=session.text
        editor.setAccessibilityLabel("Редактор локального помічника")
        scroll.documentView=editor; session.editor=editor; return scroll
    }
    func updateNSView(_ view:NSScrollView,context:Context) { (view.documentView as? AssistantTextView)?.needsDisplay=true }
}

final class AssistantTextView:NSTextView,NSTextViewDelegate {
    weak var session:AssistantSession?
    private var gesture=FnGesture()
    private var timer:Task<Void,Never>?
    public private(set) var isGesturePending:Bool = false {
        didSet { if oldValue != isGesturePending { needsDisplay = true } }
    }
    func textDidChange(_ notification:Notification) { session?.text=string; session?.edited() }
    func textViewDidChangeSelection(_ notification:Notification) { cancelGesture(); session?.cancel() }
    override func resignFirstResponder()->Bool { cancelGesture(); session?.stop(); return super.resignFirstResponder() }
    override func keyDown(with event:NSEvent) {
        cancelGesture()
        if !hasMarkedText(), event.modifierFlags.intersection([.command,.control,.option]).isEmpty {
            if event.keyCode == 53 { session?.stop(); return }
            if event.keyCode == 48, session?.suggestion.isEmpty == false { session?.accept(all:event.modifierFlags.contains(.shift)); return }
        }
        super.keyDown(with:event)
    }
    func cancelGesture() {
        gesture.cancel()
        timer?.cancel()
        timer = nil
        if isGesturePending { isGesturePending = false }
    }
    override func flagsChanged(with event:NSEvent) {
        guard event.keyCode == 63 else { super.flagsChanged(with:event); return }
        if event.modifierFlags.contains(.function) {
            gesture.press(at:event.timestamp)
            isGesturePending = true
        } else {
            if let action=gesture.release(at:event.timestamp) {
                cancelGesture()
                session?.request(action)
            } else {
                timer?.cancel()
                timer=Task { @MainActor [weak self] in
                    try? await Task.sleep(for:.milliseconds(360))
                    guard !Task.isCancelled, let self else { return }
                    if let action=self.gesture.flush(at:ProcessInfo.processInfo.systemUptime) {
                        self.isGesturePending = false
                        self.session?.request(action)
                    } else {
                        self.isGesturePending = false
                    }
                }
            }
        }
    }
    override func draw(_ dirtyRect:NSRect) {
        super.draw(dirtyRect)
        guard let window, selectedRange().length == 0, !hasMarkedText() else { return }

        // 1. Draw inline ghost suggestion
        if let session, !session.suggestion.isEmpty {
            let screen=firstRect(forCharacterRange:selectedRange(),actualRange:nil)
            if screen.width > 0 || screen.height > 0 {
                let rect=convert(window.convertFromScreen(screen),from:nil)
                let remaining=(string as NSString).substring(from:min(selectedRange().location,(string as NSString).length))
                let y=remaining.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? rect.minY : rect.maxY+3
                let area=NSRect(x:rect.minX+2,y:y,width:max(30,bounds.width-rect.minX-16),height:max(20,bounds.height-y-8))
                let attributes:[NSAttributedString.Key:Any]=[.font:font ?? NSFont.systemFont(ofSize:15),.foregroundColor:NSColor.secondaryLabelColor]
                (session.suggestion as NSString).draw(with:area,options:[.usesLineFragmentOrigin,.truncatesLastVisibleLine],attributes:attributes)
            }
        }

        // 2. Draw gesture feedback indicator when Fn is pending
        if isGesturePending {
            let screen=firstRect(forCharacterRange:selectedRange(),actualRange:nil)
            if screen.width > 0 || screen.height > 0 {
                let rect=convert(window.convertFromScreen(screen),from:nil)
                let badgeText = " [Fn…]"
                let badgeFont = NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold)
                let badgeAttributes: [NSAttributedString.Key: Any] = [
                    .font: badgeFont,
                    .foregroundColor: NSColor.systemBlue
                ]
                let badgeArea = NSRect(
                    x: rect.minX + 2,
                    y: rect.minY - 2,
                    width: 60,
                    height: 16
                )
                (badgeText as NSString).draw(
                    with: badgeArea,
                    options: [.usesLineFragmentOrigin],
                    attributes: badgeAttributes
                )
            }
        }
    }
}
