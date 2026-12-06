//
//  SettingsClickyPage.swift
//  OpenClicky
//
//  Settings → Clicky's rows: who answers (the source and the Claude model), when the pointer
//  shows (one picker), agent mode with its workspace, and the voice: the language Clicky speaks
//  and listens in, who speaks the answers, fast voice with hands-free, and which inbox email
//  requests use. Voice was a page of its own; it is now Clicky's first group (SettingsLayout).
//

import AppKit
import Combine
import AVFoundation
import SwiftUI

extension SettingsCatalog {
    /// Who answers, the pointer, and agent mode.
    func clickyItems() -> [SettingsItem] {
        [
            SettingsItem(
                id: "clicky.answerSource",
                title: L.t("Answers come from"), detail: L.t("Automatic uses your own keys first, then plans you switched on, then the free credits."),
                keywords: ["provider", "model", "openai", "anthropic", "claude", "openrouter", "gemini", "groq", "mistral", "grok", "opencode", "codex", "subscription", "plan", "answers",
                           "回答", "模型", "供应商", "订阅", "套餐"],
                view: AnyView(AnswerSourceRow())),
            SettingsItem(
                id: "clicky.drawToExplain",
                title: DrawToExplainRow.title, detail: DrawToExplainRow.detail,
                keywords: ["draw", "drawing", "3d", "diagram", "explain", "teach", "stage", "picture", "sketch", "model",
                           "画", "画图", "3d", "图解", "解释", "教学", "图片", "草图"],
                view: AnyView(DrawToExplainRow(settings: settings))),
            SettingsItem(
                id: "clicky.nextQuestions",
                title: NextQuestionsRow.title, detail: NextQuestionsRow.detail,
                keywords: ["next", "questions", "follow", "follow-up", "pills", "suggest", "ask",
                           "下一个", "问题", "追问", "推荐", "提问"],
                view: AnyView(NextQuestionsRow(settings: settings))),
            SettingsItem(
                id: "clicky.suggestTasks",
                title: SuggestTasksRow.title, detail: SuggestTasksRow.detail,
                keywords: ["suggest", "suggestions", "offers", "jobs", "tasks", "proactive", "ideas", "morning", "agent", "cards",
                           "建议", "推荐", "任务", "主动", "点子", "卡片"],
                view: AnyView(SuggestTasksRow(settings: settings))),
            SettingsItem(
                id: "clicky.model",
                title: L.t("Claude model"), detail: L.t("When Claude answers: Sonnet is quicker, Opus thinks harder."),
                keywords: ["model", "claude", "sonnet", "opus", "smarter", "quicker", "模型", "更快", "更聪明"],
                view: AnyView(ClaudeModelRow(companionManager: companionManager))),
            SettingsItem(
                id: "clicky.onThisMac",
                title: OnThisMacRow.title, detail: OnThisMacRow.detail,
                keywords: ["apple intelligence", "on device", "local", "private", "offline", "this mac", "credits", "quick actions", "open app", "volume", "rewrite",
                           "本机", "离线", "本地", "隐私", "快速操作", "打开应用", "音量", "改写"],
                view: AnyView(OnThisMacRow(settings: settings))),
            SettingsItem(
                id: "clicky.pointer",
                title: L.t("Show the pointer"), detail: L.t("It flies to what Clicky means."),
                keywords: ["pointer", "cursor", "buddy", "orange", "visible", "hide", "always", "while the mouse moves", "after a shake", "shake", "while i talk",
                           "指针", "光标", "可见", "隐藏", "总是", "鼠标移动", "摇一摇"],
                view: AnyView(PointerShowsRow(companionManager: companionManager))),
            SettingsItem(
                id: "clicky.agentMode",
                title: L.t("Agent mode"), detail: L.t("Clicky can hand work to Codex."),
                keywords: ["agent", "codex", "tasks", "automation", "代理", "任务", "自动化"],
                view: AnyView(CompanionSwitchRow(
                    title: L.t("Agent mode"), detail: L.t("Clicky can hand work to Codex."),
                    publisher: companionManager.$isAgentModeEnabled.eraseToAnyPublisher(),
                    initialValue: companionManager.isAgentModeEnabled,
                    set: { [companionManager] in companionManager.setAgentModeEnabled($0) }))),
            SettingsItem(
                id: "clicky.workspace",
                title: L.t("Workspace"), detail: L.t("Where agents keep their files."),
                keywords: ["workspace", "folder", "codex", "files", "directory", "工作区", "文件夹", "文件", "目录"],
                view: AnyView(AgentWorkspaceRow())),
        ]
    }

    /// The language Clicky speaks and listens in, who speaks the answers (Kokoro
    /// and the Mac voice with their own rows), and fast voice with hands-free.
    func voiceItems() -> [SettingsItem] {
        let usesRealtime = AccountCapabilities.current().usesRealtime
        var items: [SettingsItem] = [
            SettingsItem(
                id: "clicky.language",
                title: L.t("Language"), detail: L.t("Clicky speaks and listens in this."),
                keywords: ["language", "english", "hindi", "tamil", "spanish", "french", "speak", "reply", "listen",
                           "语言", "英语", "说话", "回复", "收听"],
                view: AnyView(ReplyLanguageRow(settings: settings))),
            SettingsItem(
                id: "clicky.screenLanguage",
                title: L.t("Screen language"),
                detail: L.t("The language on buttons, menus, and settings. Changes the next time OpenClicky starts."),
                keywords: ["screen language", "app language", "interface", "ui", "chinese", "english", "简体中文", "中文", "界面语言", "语言"],
                view: AnyView(ScreenLanguageRow())),
            SettingsItem(
                id: "clicky.speechVoice",
                title: L.t("Voice"), detail: L.t("Who speaks the answers: the cloud voice, or this Mac’s own voice, free and offline."),
                keywords: ["voice", "speech", "tts", "text to speech", "elevenlabs", "eleven labs", "offline", "on device",
                           "mac voice", "premium voice", "siri", "credits", "allowance", "left",
                           "声音", "语音", "朗读", "离线", "本机", "免费"],
                view: AnyView(SpeechVoiceRows(openKeysPage: { [companionManager] in companionManager.showSettings(.account) }))),
        ]
        // Fast voice runs on OpenAI Realtime or Gemini Live, which need an own OpenAI or Gemini key;
        // without one its switch would do nothing, so the row shows the way to a key instead.
        if usesRealtime {
            items += [
                SettingsItem(
                    id: "clicky.fastVoice",
                    title: L.t("Fast voice"), detail: L.t("Talks back instantly, over OpenAI Realtime or Gemini Live."),
                    keywords: ["realtime", "voice", "fast", "openai", "gemini", "live", "快速语音", "实时", "语音", "即时"],
                    view: AnyView(CompanionSwitchRow(
                        title: L.t("Fast voice"), detail: L.t("Talks back instantly, over OpenAI Realtime or Gemini Live."),
                        publisher: companionManager.$isRealtimeVoiceEnabled.eraseToAnyPublisher(),
                        initialValue: companionManager.isRealtimeVoiceEnabled,
                        set: { [companionManager] in companionManager.setRealtimeVoiceEnabled($0) }))),
            ]
            // Only worth a choice when both can run here.
            let credentials = ProviderCredentials(settings: OpenClickyConfiguration.settings)
            if credentials.geminiKey != nil, credentials.openAIKey != nil || credentials.accountToken != nil {
                items.append(SettingsItem(
                    id: "clicky.realtimeProvider",
                    title: L.t("Fast voice with"), detail: L.t("Who talks back in fast voice and hands-free."),
                    keywords: ["realtime", "gemini", "openai", "live", "provider", "fast voice", "hands-free",
                               "快速语音", "实时", "供应商", "免提"],
                    view: AnyView(RealtimeProviderRow(changed: { [companionManager] in companionManager.realtimeProviderChanged() }))))
            }
        }
        // Hands-free works on every lane that can answer: instantly with fast voice, otherwise
        // the standard lane hears each turn on this Mac once the person stops talking.
        if usesRealtime || OpenClickyConfiguration.isConfigured {
            let detail = usesRealtime
                ? L.t("Hands-free: just talk, no keys. Instant with fast voice on.")
                : L.t("Hands-free: just talk, no keys. Clicky answers once you stop talking.")
            items.append(SettingsItem(
                id: "clicky.alwaysListening",
                title: L.t("Always listening"), detail: detail,
                keywords: ["hands-free", "hands free", "always on", "listening", "免提", "常听", "一直监听", "监听"],
                view: AnyView(CompanionSwitchRow(
                    title: L.t("Always listening"), detail: detail,
                    publisher: companionManager.$isAlwaysListening.eraseToAnyPublisher(),
                    initialValue: companionManager.isAlwaysListening,
                    set: { [companionManager] in companionManager.setAlwaysListening($0) }))))
        }
        if !usesRealtime {
            items.append(SettingsItem(
                id: "clicky.fastVoiceNeedsKey",
                title: L.t("Fast voice"), detail: L.t("Instant replies need your own OpenAI or Gemini key. Without one, Clicky answers in the standard voice."),
                keywords: ["realtime", "voice", "fast", "hands-free", "always listening", "openai", "gemini", "key",
                           "快速语音", "实时", "免提", "密钥", "即时回复"],
                view: AnyView(SettingsRow(title: L.t("Fast voice"), detail: L.t("Instant replies need your own OpenAI or Gemini key. Without one, Clicky answers in the standard voice.")) {
                    Button(L.t("Add Key…")) { companionManager.showSettings(.account) }
                        .pointerCursor()
                })))
        }
        // "Check my email" and "draft an email": which inbox they go to.
        items += [
            SettingsItem(
                id: "clicky.emailApp",
                title: L.t("Email"), detail: L.t("Which inbox “check my email” and “draft an email” use."),
                keywords: ["email", "mail", "gmail", "inbox", "draft", "apple mail", "邮件", "邮箱", "收件箱", "草稿"],
                view: AnyView(EmailAppRow())),
            SettingsItem(
                id: "clicky.emailNeverSent",
                title: L.t("Nothing is ever sent by voice."), keywords: ["send", "email", "发送", "邮件"],
                chrome: .footer,
                view: AnyView(Text(L.t("Nothing is ever sent by voice.")).font(SettingsLook.caption).foregroundStyle(.secondary))),
        ]
        return items
    }
}

/// Which inbox "check my email" and "draft an email" use: automatic (Apple Mail when it has
/// accounts here, else Gmail), Apple Mail, or Gmail. `emailApp` in shell.json.
struct EmailAppRow: View {
    static let footerText = "Nothing is ever sent by voice."
    @ObservedObject private var shellSettingsRevision = ShellSettingsRevision.shared

    /// The picker's tag for a saved setting; anything unknown shows as automatic.
    static func tag(forSetting setting: String?) -> String {
        guard let setting, EmailApp(rawValue: setting) != nil else { return "auto" }
        return setting
    }

    /// The setting a picked tag saves; automatic saves nothing.
    static func settingValue(forTag tag: String) -> String? {
        EmailApp(rawValue: tag)?.rawValue
    }

    var body: some View {
        let _ = shellSettingsRevision.revision
        SettingsRow(title: L.t("Email"), detail: L.t("Which inbox “check my email” and “draft an email” use. Automatic is Apple Mail when it’s set up, else Gmail.")) {
            Picker("", selection: Binding(
                get: { Self.tag(forSetting: OpenClickyConfiguration.settings.emailApp) },
                set: { tag in
                    OpenClickyConfiguration.update { $0.emailApp = Self.settingValue(forTag: tag) }
                    ShellSettingsRevision.shared.noteChanged()
                }
            )) {
                Text(L.t("Automatic")).tag("auto")
                Text("Apple Mail").tag("mail")
                Text(L.t("Gmail")).tag("gmail")
            }
            .labelsHidden().fixedSize()
            .pointerCursor()
        }
    }
}

/// Who runs fast voice and hands-free when both an OpenAI and a Gemini key (or an account) are
/// here: automatic (OpenAI first), OpenAI Realtime or Gemini Live. `realtimeProvider` in shell.json.
struct RealtimeProviderRow: View {
    let changed: () -> Void
    @ObservedObject private var shellSettingsRevision = ShellSettingsRevision.shared

    /// The picker's tag for a saved setting; anything unknown shows as automatic.
    static func tag(forSetting setting: String?) -> String {
        guard let setting, RealtimeVoiceProvider(rawValue: setting) != nil else { return "auto" }
        return setting
    }

    var body: some View {
        let _ = shellSettingsRevision.revision
        SettingsRow(title: L.t("Fast voice with"), detail: L.t("Who talks back in fast voice and hands-free. Automatic is OpenAI, whose pointing is tuned best.")) {
            Picker("", selection: Binding(
                get: { Self.tag(forSetting: OpenClickyConfiguration.settings.realtimeProvider) },
                set: { tag in
                    OpenClickyConfiguration.update { $0.realtimeProvider = RealtimeVoiceProvider(rawValue: tag)?.rawValue }
                    ShellSettingsRevision.shared.noteChanged()
                    changed()
                }
            )) {
                Text(L.t("Automatic")).tag("auto")
                ForEach(RealtimeVoiceProvider.allCases, id: \.rawValue) { provider in
                    Text(provider == .openAI ? "OpenAI Realtime" : "Gemini Live").tag(provider.rawValue)
                }
            }
            .labelsHidden().fixedSize()
            .pointerCursor()
        }
    }
}

/// A switch for one of the companion's own settings. It follows the one published value instead
/// of observing the whole companion manager, which republishes on every audio level.
private struct CompanionSwitchRow: View {
    let title: String
    let detail: String
    let publisher: AnyPublisher<Bool, Never>
    let set: (Bool) -> Void
    @State private var isOn: Bool

    init(title: String, detail: String, publisher: AnyPublisher<Bool, Never>, initialValue: Bool, set: @escaping (Bool) -> Void) {
        self.title = title
        self.detail = detail
        self.publisher = publisher
        self.set = set
        _isOn = State(initialValue: initialValue)
    }

    var body: some View {
        SettingsRow(title: title, detail: detail) {
            SettingsSwitch(isOn: Binding(get: { isOn }, set: { set($0) }))
        }
        .onReceive(publisher) { isOn = $0 }
    }
}

/// When the pointer shows, as one picker: only while you talk (the old switch off), or with the
/// pointer on, always, while the mouse moves, or after a shake. Two settings underneath:
/// `isClickyCursorEnabled` and `pointerPresence`.
enum PointerShowsChoice: String, CaseIterable, Identifiable {
    case whileTalking, always, whileMoving, onShake
    var id: String { rawValue }

    var title: String {
        switch self {
        case .whileTalking: return L.t("While I talk")
        case .always: return L.t("Always")
        case .whileMoving: return L.t("While the mouse moves")
        case .onShake: return L.t("After a shake")
        }
    }

    /// The pointer's line under the picker.
    var detail: String {
        switch self {
        case .whileTalking: return L.t("Appears when you ask and leaves once Clicky is done.")
        case .always: return L.t("Follows the mouse everywhere.")
        case .whileMoving: return L.t("Fades a few seconds after the mouse rests.")
        case .onShake: return L.t("Hidden until you shake, or until Clicky needs it.")
        }
    }

    init(isPointerShown: Bool, presence: PointerPresence) {
        guard isPointerShown else { self = .whileTalking; return }
        switch presence {
        case .always: self = .always
        case .whileMoving: self = .whileMoving
        case .onShake: self = .onShake
        }
    }

    /// The presence this choice sets; nil for "while I talk", which only turns the pointer off
    /// and leaves the presence as it was for when it comes back on.
    var presence: PointerPresence? {
        switch self {
        case .whileTalking: return nil
        case .always: return .always
        case .whileMoving: return .whileMoving
        case .onShake: return .onShake
        }
    }
}

/// Follows the two settings on its own instead of observing the whole companion manager, which
/// republishes on every audio level.
private struct PointerShowsRow: View {
    let companionManager: CompanionManager
    @State private var presence: PointerPresence
    @State private var isPointerShown: Bool

    init(companionManager: CompanionManager) {
        self.companionManager = companionManager
        _presence = State(initialValue: companionManager.pointerPresence)
        _isPointerShown = State(initialValue: companionManager.isClickyCursorEnabled)
    }

    private var choice: PointerShowsChoice { PointerShowsChoice(isPointerShown: isPointerShown, presence: presence) }

    var body: some View {
        SettingsRow(title: L.t("Show the pointer"), detail: choice.detail) {
            Picker("", selection: Binding(get: { choice }, set: { newChoice in
                companionManager.setClickyCursorEnabled(newChoice != .whileTalking)
                if let newPresence = newChoice.presence { companionManager.setPointerPresence(newPresence) }
            })) {
                ForEach(PointerShowsChoice.allCases) { option in Text(option.title).tag(option) }
            }
            .labelsHidden()
            .fixedSize()
            .pointerCursor()
            .accessibilityLabel(L.t("Show the pointer"))
        }
        .onReceive(companionManager.$pointerPresence) { presence = $0 }
        .onReceive(companionManager.$isClickyCursorEnabled) { isPointerShown = $0 }
    }
}

/// Who answers questions: automatic, or one source that is set up. Shows who is answering now.
/// Settings → Clicky: draw to explain. A question a picture or a 3D model answers is drawn on the
/// screen while Clicky talks (the drawing stage); off, every question is answered in words.
struct DrawToExplainRow: View {
    @ObservedObject var settings: DictationSettings

    static var title: String { L.t("Draw to explain") }
    static var detail: String {
        L.t("When a picture or a 3D model explains it better, Clicky draws on your screen while it talks. Ask \"how does a jet engine work?\" to see it.")
    }

    var body: some View {
        SettingsRow(title: Self.title, detail: Self.detail) {
            SettingsToggle(settings: settings, keyPath: \.drawToExplain)
        }
    }
}

/// Settings → Clicky: next questions after an answer.
struct NextQuestionsRow: View {
    @ObservedObject var settings: DictationSettings

    static var title: String { L.t("Next questions") }
    static var detail: String {
        L.t("After an answer, the island offers up to three questions you might ask next. A click asks one. Uses one small extra request on your own key or plan, never the free credits.")
    }

    var body: some View {
        SettingsRow(title: Self.title, detail: Self.detail) {
            SettingsToggle(settings: settings, keyPath: \.nextQuestions)
        }
    }
}

/// Settings → Clicky: the day's suggested tasks. Off until switched on: the cards are written
/// from a summary of this Mac's recent work, and that summary goes to the answer source.
struct SuggestTasksRow: View {
    @ObservedObject var settings: DictationSettings

    static var title: String { L.t("Offer to take jobs on") }
    static var detail: String {
        L.t("Once a day Clicky offers up to six jobs it could do by itself, as cards you can accept, change or bin. To write them it sends your calendar's next days, your notes pad and the titles of your recent Claude Code and Codex sessions to whoever answers your questions. Needs your own key or plan.")
    }

    var body: some View {
        SettingsRow(title: Self.title, detail: Self.detail) {
            SettingsToggle(settings: settings, keyPath: \.suggestTasks)
        }
    }
}

/// Settings → Clicky → Answers: the local ask rung's switch. The detail says what the rung does and,
/// when Apple's model is not available on this Mac, why not (the switch is then disabled); a
/// person whose ⌃⌥ goes to the Realtime lane is told it does not apply to them. Read when drawn,
/// as the "Answers come from" row reads the credentials.
struct OnThisMacRow: View {
    @ObservedObject var settings: DictationSettings

    static var title: String { L.t("Simple requests stay on this Mac") }
    static var detail: String {
        L.t("Opening apps and websites, folders, volume, playback and rewrites are understood by Apple Intelligence on this Mac: no screenshot is sent and no answer credits are used.")
    }
    static var realtimeNote: String { L.t("Not used while your OpenAI key answers out loud.") }

    var body: some View {
        let unavailableReason = LocalAskModelAvailability.unavailableReason()
        let goesToRealtime = OpenClickyConfiguration.isConfigured && AccountCapabilities.current().usesRealtime
        SettingsRow(title: Self.title, detail: Self.detailShown(unavailableReason: unavailableReason, goesToRealtime: goesToRealtime)) {
            SettingsToggle(settings: settings, keyPath: \.answerSimpleRequestsOnThisMac)
                .disabled(unavailableReason != nil)
        }
    }

    static func detailShown(unavailableReason: String?, goesToRealtime: Bool) -> String {
        if let unavailableReason { return L.f("Not available: {0}.", unavailableReason) }
        return goesToRealtime ? detail + " " + realtimeNote : detail
    }
}

private struct AnswerSourceRow: View {
    @ObservedObject private var shellSettingsRevision = ShellSettingsRevision.shared

    var body: some View {
        let _ = shellSettingsRevision.revision
        let credentials = ProviderRouter.currentCredentials()
        let available = credentials.answerSourcesInOrder
        let picked = OpenClickyConfiguration.settings.answerSource.flatMap(AnswerSource.init(rawValue:))
        SettingsRow(title: L.t("Answers come from"), detail: L.f("Now: {0}", nowAnswering(credentials))) {
            Picker("", selection: Binding(
                get: { picked.map(\.rawValue) ?? "auto" },
                set: { choice in
                    OpenClickyConfiguration.update { $0.answerSource = choice == "auto" ? nil : choice }
                    ShellSettingsRevision.shared.noteChanged()
                }
            )) {
                Text(L.t("Automatic")).tag("auto")
                if !available.isEmpty { Divider() }
                ForEach(available) { source in Text(source.displayName).tag(source.rawValue) }
                // A pick that is no longer set up stays visible, so the menu does not jump.
                if let picked, !available.contains(picked) { Text(L.f("{0} (not set up)", picked.displayName)).tag(picked.rawValue) }
            }
            .labelsHidden().fixedSize()
            .pointerCursor()
        }
    }

    private func nowAnswering(_ credentials: ProviderCredentials) -> String {
        switch ProviderRouter.route(for: .claude, credentials: credentials) {
        case .anthropicDirect: return AnswerSource.anthropic.displayName
        case .backend: return AnswerSource.openClickyAccount.displayName
        case .answerProvider(let source): return source.displayName
        case .openAIDirect: return AnswerSource.openAI.displayName
        case .unavailable: return L.t("nothing set up yet")
        }
    }
}

/// Who speaks the answers (`speechVoice` in shell.json, SpeechVoiceChoice): Automatic, every
/// voice there is a key or an account for, Kokoro (picking it downloads it) and this Mac. The line
/// under it names who speaks now and what it costs. Kokoro and the Mac voice each get their own rows
/// under it; a group, so the form draws them as rows.
private struct SpeechVoiceRows: View {
    let openKeysPage: () -> Void
    @ObservedObject private var dictationSettings = DictationSettings.shared
    @ObservedObject private var shellSettingsRevision = ShellSettingsRevision.shared
    @ObservedObject private var kokoro = KokoroVoice.shared
    @StateObject private var billing = BillingStatusModel()

    var body: some View {
        let _ = shellSettingsRevision.revision
        let _ = kokoro.state
        let settings = OpenClickyConfiguration.settings
        let picked = SpeechVoiceChoice(stored: settings.speechVoice)
        let offered = SpeechVoiceChoice.offered(settings: settings, hasAccount: OpenClickyConfiguration.hasAccountToken,
                                                languageCode: ReplyLanguage.currentCode)
        Group {
            SettingsRow(title: L.t("Voice"), detail: L.f("Now: {0}", nowSpeakingSentence(picked: picked))) {
                Picker("", selection: Binding(
                    get: { picked },
                    set: { choice in
                        OpenClickyConfiguration.update { $0.speechVoice = choice.storedValue }
                        ShellSettingsRevision.shared.noteChanged()
                        // Picking Kokoro downloads it if it isn't yet, then warms it up.
                        if choice == .kokoro { KokoroVoice.shared.download() }
                        KokoroVoice.shared.warmUpIfSpeaking()
                    }
                )) {
                    ForEach(offered) { Text($0.title).tag($0) }
                }
                .labelsHidden().fixedSize()
                .pointerCursor()
            }
            .onAppear { billing.refresh() }
            if AccountVoiceGallery.isShown(hasAccount: OpenClickyConfiguration.hasAccountToken, speaking: SpeechVoiceChoice.current()) {
                AccountVoiceGallery(chosenID: AccountVoices.resolved(settings.accountVoiceID).id, freeVoiceSpeaks: true)
            }
            // Also while the automatic download runs, so it can be watched or cancelled.
            if picked == .kokoro || kokoro.state.isBusy { KokoroRows() }
            if SpeechVoiceChoice.current() == .mac || picked == .mac { MacVoiceRow() }
            if offered.count < SpeechVoiceChoice.allCases.count {
                SettingsRow(title: L.t("More voices"), detail: moreVoicesSentence) {
                    Button(L.t("Add a Key…"), action: openKeysPage)
                        .fixedSize()
                        .pointerCursor()
                }
            }
        }
    }

    /// Which keys bring more voices. Sarvam's voice speaks Indian languages, so it is named only in India.
    private var moreVoicesSentence: String {
        let vendors = dictationSettings.region.offersIndianOptions
            ? "OpenAI, ElevenLabs, Gemini, Google Cloud, Amazon Polly or Sarvam"
            : "OpenAI, ElevenLabs, Gemini, Google Cloud or Amazon Polly"
        return L.f("Add an {0} key under Keys & Account, and its voice shows up here.", vendors)
    }

    /// Who speaks now and what it costs, for the picked choice.
    private func nowSpeakingSentence(picked: SpeechVoiceChoice) -> String {
        let speaking = SpeechVoiceChoice.current()
        if picked != .automatic && picked != speaking {
            switch picked {
            case .kokoro: return L.t("this Mac’s voice until Kokoro is downloaded.")
            default: return L.f("this Mac’s voice: {0} needs its key under Keys & Account.", picked.title)
            }
        }
        switch speaking {
        case .openAI: return L.t("OpenAI, on your own key.")
        case .elevenLabs: return L.t("ElevenLabs, on your own key.")
        case .google: return L.t("Google Cloud, on your own key.")
        case .gemini: return L.t("Google Gemini, on your own key.")
        case .polly: return L.t("Amazon Polly, on your own key.")
        case .sarvam: return L.t("Sarvam, on your own key.")
        case .kokoro: return L.t("Kokoro, on this Mac. Free, offline, nothing counted.")
        case .mac, .automatic: return L.t("this Mac’s voice. Free, offline, nothing counted.")
        case .account: return freeVoiceSentence
        }
    }

    /// The free voice and what is left of its allowance.
    private var freeVoiceSentence: String {
        guard let summary = billing.summary, summary.isMetered, !summary.byok else { return L.t("ElevenLabs, through OpenClicky.") }
        if summary.isSwitchedOff { return L.t("ElevenLabs, on the free credits, which are used up for now. This Mac’s voice works meanwhile.") }
        // The voice has its own allowance in spoken characters, apart from the money one: it
        // can run out while most of the money is left.
        if summary.isUnconfirmed { return L.t("ElevenLabs, on the starter voice allowance. Add your email under Account to keep it.") }
        guard summary.ttsCharsLimit > 0 else { return L.t("ElevenLabs, on the free credits.") }
        let left = max(0, 100 - Int((Double(summary.ttsCharsMonth) / Double(summary.ttsCharsLimit) * 100).rounded()))
        if left == 0 { return L.t("ElevenLabs, on the free credits. This month’s voice allowance is used, so this Mac speaks until it comes back.") }
        return L.f("ElevenLabs, on the free credits. {0}% of this month’s voice allowance is left.", left)
    }
}

/// Kokoro's rows: the download (progress, cancel, retry), then which speaker, a preview, and
/// removing the download.
private struct KokoroRows: View {
    @ObservedObject private var kokoro = KokoroVoice.shared
    @ObservedObject private var shellSettingsRevision = ShellSettingsRevision.shared

    var body: some View {
        let _ = shellSettingsRevision.revision
        switch kokoro.state {
        case .notInstalled:
            SettingsRow(title: "Kokoro", detail: L.f("An open voice model that runs on this Mac, free and offline. {0} to download.", KokoroVoice.downloadSizeText)) {
                Button(L.t("Download")) { kokoro.download() }.fixedSize().pointerCursor()
            }
        case .downloading(let fraction):
            SettingsRow(title: L.t("Downloading Kokoro"), detail: L.f("{0}% of {1}. Answers keep the current voice until it’s ready.", Int((fraction * 100).rounded()), KokoroVoice.downloadSizeText)) {
                HStack(spacing: 8) {
                    ProgressView(value: fraction).frame(width: 120)
                    Button(L.t("Cancel")) { kokoro.cancelDownload() }.fixedSize().pointerCursor()
                }
            }
        case .unpacking:
            SettingsRow(title: L.t("Unpacking Kokoro"), detail: L.t("Almost there.")) { ProgressView().controlSize(.small) }
        case .failed(let message):
            SettingsRow(title: "Kokoro", detail: message) {
                Button(L.t("Try Again")) { kokoro.download() }.fixedSize().pointerCursor()
            }
        case .installed:
            let speakers = KokoroVoice.speakers.filter { $0.languageCode == ReplyLanguage.currentCode }
            let current = KokoroVoice.speaker(forLanguage: ReplyLanguage.currentCode, picked: OpenClickyConfiguration.settings.kokoroSpeaker)
            SettingsRow(title: L.t("Kokoro voice"), detail: L.t("The first answer after launch takes a few seconds while the model loads.")) {
                HStack(spacing: 8) {
                    Picker("", selection: Binding(
                        get: { current?.id ?? -1 },
                        set: { speakerID in
                            OpenClickyConfiguration.update { $0.kokoroSpeaker = speakerID }
                            ShellSettingsRevision.shared.noteChanged()
                            VoicePreview.shared.play(.kokoro)
                        }
                    )) {
                        ForEach(speakers) { Text($0.label).tag($0.id) }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 200)
                    .pointerCursor()
                    Button(L.t("Preview")) { VoicePreview.shared.play(.kokoro) }.fixedSize().pointerCursor()
                }
            }
            SettingsRow(title: L.t("Kokoro download"), detail: L.t("About 400 MB in Application Support.")) {
                Button(L.t("Remove")) {
                    kokoro.remove()
                    if SpeechVoiceChoice(stored: OpenClickyConfiguration.settings.speechVoice) == .kokoro {
                        OpenClickyConfiguration.update { $0.speechVoice = nil }
                        ShellSettingsRevision.shared.noteChanged()
                    }
                }
                .fixedSize()
                .pointerCursor()
            }
        }
    }
}

/// The Mac voice: which one, a preview, and where to download the better ones.
private struct MacVoiceRow: View {
    @State private var choices = MacVoice.choices()
    @State private var pickedID = MacVoice.currentVoice()?.identifier ?? ""

    var body: some View {
        Group {
            SettingsRow(title: L.t("Mac voice"), detail: L.t("Picking one says a line in it.")) {
                HStack(spacing: 8) {
                    Picker("", selection: Binding(
                        get: { pickedID },
                        set: { identifier in
                            pickedID = identifier
                            OpenClickyConfiguration.update { $0.macVoiceIdentifier = identifier }
                            VoicePreview.shared.play(.mac)
                        }
                    )) {
                        ForEach(choices) { Text($0.label).tag($0.id) }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 220)
                    .pointerCursor()
                    Button(L.t("Preview")) { VoicePreview.shared.play(.mac) }.fixedSize().pointerCursor()
                }
            }
            SettingsRow(title: L.t("Better voices"), detail: L.t("Premium and Enhanced voices are small models macOS downloads once, then they run offline. Get Voices opens Read & Speak (Spoken Content on older macOS): System voice, Manage Voices.")) {
                Button(L.t("Get Voices…")) {
                    openExternalLink("x-apple.systempreferences:com.apple.Accessibility-Settings.extension?SpokenContent")
                }
                .fixedSize()
                .pointerCursor()
            }
        }
        // A voice downloaded in System Settings shows up when the window comes back.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            choices = MacVoice.choices()
        }
    }
}

/// Says one line in a voice, for the Preview buttons.
@MainActor
private final class VoicePreview {
    static let shared = VoicePreview()
    private var player: AVAudioPlayer?

    func play(_ voice: SpeechVoiceChoice) {
        Task {
            guard let data = try? await CloudVoiceSpeaker.audio(for: "hi, i'm clicky. this is how i sound.", voice: voice) else { return }
            player = try? AVAudioPlayer(data: data)
            player?.play()
        }
    }
}

/// The one language OpenClicky speaks and listens in (`language` in shell.json).
private struct ReplyLanguageRow: View {
    @ObservedObject var settings: DictationSettings
    @State private var languageCode = ReplyLanguage.currentCode

    var body: some View {
        SettingsRow(title: L.t("Language"), detail: L.t("Clicky speaks and listens in this. Dictation has its own, on the Dictation page.")) {
            Picker("", selection: Binding(
                get: { languageCode },
                set: { chosenCode in
                    languageCode = chosenCode
                    OpenClickyConfiguration.update { $0.language = chosenCode }
                }
            )) {
                ForEach(ReplyLanguage.choices(region: settings.region, currentCode: languageCode)) { choice in Text(choice.name).tag(choice.code) }
            }
            .labelsHidden().fixedSize()
            .pointerCursor()
        }
    }
}

/// The language on the screen (`app.language`), which can follow Clicky's own language or be
/// picked on its own. Nothing redraws until the next launch, as the detail says.
private struct ScreenLanguageRow: View {
    @State private var screenLanguage = UserDefaults.standard.string(forKey: AppLanguage.preferenceKey) ?? AppLanguage.defaultChoice

    var body: some View {
        SettingsRow(title: L.t("Screen language"),
                    detail: L.t("The language on buttons, menus, and settings. Changes the next time OpenClicky starts.")) {
            Picker("", selection: Binding(
                get: { screenLanguage },
                set: { chosenLanguage in
                    screenLanguage = chosenLanguage
                    UserDefaults.standard.set(chosenLanguage, forKey: AppLanguage.preferenceKey)
                }
            )) {
                ForEach(AppLanguage.choices, id: \.value) { choice in Text(choice.title).tag(choice.value) }
            }
            .labelsHidden().fixedSize()
            .pointerCursor()
        }
    }
}

private struct ClaudeModelRow: View {
    let companionManager: CompanionManager
    @State private var model: String

    init(companionManager: CompanionManager) {
        self.companionManager = companionManager
        _model = State(initialValue: companionManager.selectedModel)
    }

    var body: some View {
        SettingsRow(title: L.t("Claude model"), detail: L.t("When Claude answers: Sonnet is quicker, Opus thinks harder.")) {
            Picker("", selection: Binding(get: { model }, set: { companionManager.setSelectedModel($0) })) {
                Text(L.t("Sonnet")).tag("claude-sonnet-4-6")
                Text(L.t("Opus")).tag("claude-opus-4-6")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .tint(SettingsLook.accent)
            .pointerCursor()
        }
        .onReceive(companionManager.$selectedModel) { model = $0 }
    }
}

/// The agents' workspace folder (`workspace` in shell.json), with a folder picker.
private struct AgentWorkspaceRow: View {
    @ObservedObject private var shellSettingsRevision = ShellSettingsRevision.shared

    var body: some View {
        let _ = shellSettingsRevision.revision
        SettingsRow(title: L.t("Workspace"), detail: OpenClickyConfiguration.workspacePath.replacingOccurrences(of: NSHomeDirectory(), with: "~")) {
            HStack(spacing: 8) {
                Button(L.t("Show in Finder")) { NSWorkspace.shared.open(URL(fileURLWithPath: OpenClickyConfiguration.workspacePath)) }
                    .pointerCursor()
                Button(L.t("Change…"), action: chooseFolder)
                    .pointerCursor()
            }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: OpenClickyConfiguration.workspacePath)
        panel.prompt = L.t("Use Folder")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        OpenClickyConfiguration.update { $0.workspace = url.path }
        ShellSettingsRevision.shared.noteChanged()
    }
}
