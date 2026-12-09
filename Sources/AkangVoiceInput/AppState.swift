import AppKit
import Combine
import Foundation
import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case home = "主页"
    case history = "历史记录"
    case dictionary = "词典"
    case expression = "表达方式"
    case voiceModels = "语音模型"
    case settings = "设置"
    case about = "关于"

    var id: Self { self }

    var icon: String {
        switch self {
        case .home: "house.fill"
        case .history: "clock"
        case .dictionary: "book.closed"
        case .expression: "text.quote"
        case .voiceModels: "waveform.badge.magnifyingglass"
        case .settings: "gearshape"
        case .about: "info.circle"
        }
    }
}

enum LanguagePreference: String, CaseIterable, Identifiable {
    case automatic = "自动识别"
    case mandarin = "普通话"
    case cantonese = "粤语"

    var id: Self { self }
}

/// Controls only the app interface. It deliberately does not alter speech
/// recognition or the user's prompt instructions, which may be written in any
/// language.
enum InterfaceLanguage: String, CaseIterable, Identifiable {
    case simplifiedChinese = "zh-Hans"
    case english = "en"

    var id: Self { self }

    var locale: Locale {
        Locale(identifier: rawValue)
    }

    var displayName: String {
        switch self {
        case .simplifiedChinese: "简体中文"
        case .english: "English"
        }
    }
}

struct HistoryItem: Identifiable, Hashable, Codable {
    let id: UUID
    let date: Date
    let text: String
    let recordingDuration: TimeInterval
    let processingDuration: TimeInterval
    let model: String
    var inputTokens: Int
    var outputTokens: Int
    var tokenUsageAvailable: Bool

    init(
        id: UUID = UUID(),
        date: Date,
        text: String,
        recordingDuration: TimeInterval,
        processingDuration: TimeInterval,
        model: String,
        inputTokens: Int = 0,
        outputTokens: Int = 0,
        tokenUsageAvailable: Bool? = nil
    ) {
        self.id = id
        self.date = date
        self.text = text
        self.recordingDuration = recordingDuration
        self.processingDuration = processingDuration
        self.model = model
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.tokenUsageAvailable = tokenUsageAvailable ?? (inputTokens > 0 || outputTokens > 0)
    }

    private enum CodingKeys: String, CodingKey {
        case id, date, text, recordingDuration, processingDuration, model, inputTokens, outputTokens
        case tokenUsageAvailable
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        date = try container.decode(Date.self, forKey: .date)
        text = try container.decode(String.self, forKey: .text)
        recordingDuration = try container.decode(TimeInterval.self, forKey: .recordingDuration)
        processingDuration = try container.decode(TimeInterval.self, forKey: .processingDuration)
        model = try container.decode(String.self, forKey: .model)
        inputTokens = try container.decodeIfPresent(Int.self, forKey: .inputTokens) ?? 0
        outputTokens = try container.decodeIfPresent(Int.self, forKey: .outputTokens) ?? 0
        tokenUsageAvailable = try container.decodeIfPresent(
            Bool.self,
            forKey: .tokenUsageAvailable
        ) ?? (inputTokens > 0 || outputTokens > 0)
    }
}

enum UsageEstimate {
    // China (Beijing) public list price for qwen3.5-omni-flash-realtime, CNY per million tokens.
    static let audioInputCNYPerMillion: Double = 27
    static let textOutputCNYPerMillion: Double = 20
    static let introductoryFreeQuotaTokens = 1_000_000

    static func estimatedCost(inputTokens: Int, outputTokens: Int) -> Double {
        Double(inputTokens) / 1_000_000 * audioInputCNYPerMillion
            + Double(outputTokens) / 1_000_000 * textOutputCNYPerMillion
    }
}

enum LiveTranscriptDelayPolicy {
    static let warningDelay: TimeInterval = 5
    static let warningMessage = "当前网络环境差，可能会花超出平时的更多时间，请耐心等待。"

    static func shouldWarn(capturedByteCount: Int, transcript: String) -> Bool {
        capturedByteCount >= AudioCapturePolicy.minimumPCM16ByteCount
            && transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct DictionaryEntry: Identifiable, Hashable, Codable {
    let id: UUID
    var term: String
    var pronunciation: String
    var replacement: String
    let createdAt: Date

    init(
        id: UUID = UUID(),
        term: String,
        pronunciation: String,
        replacement: String,
        createdAt: Date
    ) {
        self.id = id
        self.term = term
        self.pronunciation = pronunciation
        self.replacement = replacement
        self.createdAt = createdAt
    }
}

struct PromptProfile: Identifiable, Hashable, Codable {
    let id: UUID
    var name: String
    var instructions: String
    let createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        instructions: String,
        createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.instructions = instructions
        self.createdAt = createdAt
    }
}

enum VoiceSessionState: Equatable {
    case idle
    case requestingPermission
    case listening(startedAt: Date)
    case finishing

    var isListening: Bool {
        if case .listening = self { true } else { false }
    }

    var canCancel: Bool { isListening }

    var acceptsFinalText: Bool {
        self == .finishing
    }
}

enum VoiceInputNetworkErrorPresentation {
    static let noNetworkMessage = "检测到断网，请连接网络后再使用。"

    /// Do not label every failed WebSocket connection as an offline device. A
    /// provider outage or DNS failure can look similar. Only use the friendly
    /// offline copy for explicit system URL errors.
    static func isOffline(_ error: Error) -> Bool {
        let nsError = error as NSError
        guard nsError.domain == NSURLErrorDomain else {
            return false
        }
        let code = URLError.Code(rawValue: nsError.code)
        switch code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff:
            return true
        default:
            return false
        }
    }
}

enum ConnectionTestState: Equatable {
    case idle
    case testing
    case success
    case failure(String)

    var label: String {
        switch self {
        case .idle: "尚未测试"
        case .testing: "正在连接"
        case .success: "连接成功"
        case .failure(let message): "连接失败：\(message)"
        }
    }
}

private enum ConnectionTestProvider {
    case bailian
    case doubao
}

enum AppReadiness: Equatable {
    case needsCredentials
    case needsMicrophoneRequest
    case microphoneUnavailable
    case ready

    var label: String {
        switch self {
        case .needsCredentials: "待配置"
        case .needsMicrophoneRequest: "待首次录音"
        case .microphoneUnavailable: "麦克风未授权"
        case .ready: "已就绪"
        }
    }

    static func resolve(
        apiKeyConfigured: Bool,
        microphonePermission: MicrophonePermissionState
    ) -> Self {
        guard apiKeyConfigured else { return .needsCredentials }
        switch microphonePermission {
        case .authorized: return .ready
        case .notDetermined: return .needsMicrophoneRequest
        case .denied, .restricted: return .microphoneUnavailable
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var selectedSection: AppSection = .home
    @Published var selectedHistoryItem: HistoryItem?
    @Published var historyItems: [HistoryItem] = []
    @Published var dictionaryEntries: [DictionaryEntry] = []
    @Published var chineseDisplayName: String
    @Published var englishDisplayName: String
    @Published var iconTheme: AppIconTheme
    @Published var interfaceLanguage: InterfaceLanguage {
        didSet {
            UserDefaults.standard.set(interfaceLanguage.rawValue, forKey: Self.interfaceLanguageDefaultsKey)
            floatingPanel.updateInterfaceLanguage(interfaceLanguage)
        }
    }
    @Published var shortcutChoice: ShortcutChoice
    @Published private(set) var customShortcutBinding: CustomShortcutBinding?
    @Published var languagePreference: LanguagePreference {
        didSet { UserDefaults.standard.set(languagePreference.rawValue, forKey: Self.languageDefaultsKey) }
    }
    @Published var convertCantonese: Bool {
        didSet { UserDefaults.standard.set(convertCantonese, forKey: Self.cantoneseDefaultsKey) }
    }
    @Published var copyWhenNoInput: Bool {
        didSet { UserDefaults.standard.set(copyWhenNoInput, forKey: Self.copyDefaultsKey) }
    }
    @Published var showCompactTranscript: Bool {
        didSet {
            UserDefaults.standard.set(showCompactTranscript, forKey: Self.compactTranscriptDefaultsKey)
            floatingPanel.updateShowsCompactTranscript(showCompactTranscript)
        }
    }
    @Published var promptProfiles: [PromptProfile]
    @Published var selectedPromptProfileID: UUID
    @Published var promptInstructions: String {
        didSet {
            UserDefaults.standard.set(promptInstructions, forKey: Self.promptDefaultsKey)
            syncCurrentPromptProfile()
        }
    }
    @Published var launchAtLogin: Bool
    @Published var developerMode: Bool {
        didSet { UserDefaults.standard.set(developerMode, forKey: Self.developerModeDefaultsKey) }
    }
    @Published var crashReportingEnabled: Bool {
        didSet {
            UserDefaults.standard.set(
                crashReportingEnabled,
                forKey: Self.crashReportingEnabledDefaultsKey
            )
            handleCrashReportingPreferenceChanged()
        }
    }
    @Published private(set) var crashReportStatus = ""
    @Published var voiceSessionState: VoiceSessionState = .idle
    @Published var microphonePermission = MicrophonePermissionState.current
    @Published var errorMessage: String?
    @Published var noticeMessage: String?
    @Published var lastRecordingSummary = "尚未开始本地录音"
    @Published var apiKeyConfigured = KeychainStore.hasAPIKey()
    @Published var workspaceIDConfigured = KeychainStore.hasWorkspaceID()
    @Published var doubaoAPIKeyConfigured = KeychainStore.hasDoubaoAPIKey()
    @Published private(set) var crashReportTokenConfigured =
        CrashReportConfiguration.endpoint() != nil
    @Published private(set) var activeVoiceModelID: String
    @Published var accessibilityPermission = AccessibilityPermissionState.current
    @Published var inputMonitoringPermission = InputMonitoringPermissionState.current
    @Published var partialModelText = ""
    @Published var latestFinalText = ""
    @Published var lastInputTokens = 0
    @Published var lastOutputTokens = 0
    @Published private(set) var lastTokenUsageAvailable = false
    @Published var connectionTestState: ConnectionTestState = .idle
    @Published var doubaoConnectionTestState: ConnectionTestState = .idle
    @Published private(set) var funHotwordSyncMessage: String?
    @Published var diagnosticEntries: [DiagnosticEntry] = []
    @Published private(set) var previousRunEndedUnexpectedly = false
    @Published var updateState: AppUpdateState = .idle
    var modelServiceConfiguration: ModelServiceConfiguration {
        QwenRealtimeClient.serviceConfiguration
    }
    var readiness: AppReadiness {
        .resolve(
            apiKeyConfigured: activeProviderCredentialsConfigured,
            microphonePermission: microphonePermission
        )
    }
    var productDisplayName: String {
        AppBrand.productDisplayName(
            chineseName: chineseDisplayName,
            englishName: englishDisplayName
        )
    }
    private var recordingStartedAt: Date?
    private var processingStartedAt: Date?
    private var lastRecordingDuration: TimeInterval = 0
    private var responseTimeoutTask: Task<Void, Never>?
    private var liveTranscriptDelayTask: Task<Void, Never>?
    private var tailDrainTask: Task<Void, Never>?
    private var isDrainingTailAudio = false
    private var connectionTestTimeoutTask: Task<Void, Never>?
    private var testingConnection = false
    private var testingProvider: ConnectionTestProvider?
    private var noticeDismissTask: Task<Void, Never>?
    private var latestHistoryItemID: UUID?
    private var updateCheckTask: Task<Void, Never>?
    private var crashReportTask: Task<Void, Never>?
    private var downloadedUpdate: DownloadedUpdatePackage?
    private let persistenceStore: AppPersistenceStore
    private let crashDiagnosticStore: CrashDiagnosticStore
    private let crashReportService: CrashReportService
    private var previousRunForCrashReporting = PreviousRunDiagnostics(
        entries: [],
        endedUnexpectedly: false,
        startedAt: nil
    )
    private var didSchedulePreviousCrashReport = false
    private let runtimeDiagnosticsMonitor = RuntimeDiagnosticsMonitor()
    private let updateService = GitHubUpdateService()
    private static let interfaceLanguageDefaultsKey = "interfaceLanguage"
    private static let languageDefaultsKey = "languagePreference"
    private static let cantoneseDefaultsKey = "convertCantonese"
    private static let copyDefaultsKey = "copyWhenNoInput"
    private static let compactTranscriptDefaultsKey = "showCompactTranscript"
    private static let promptDefaultsKey = "voicePromptInstructions"
    private static let promptProfilesDefaultsKey = "voicePromptProfiles"
    private static let selectedPromptProfileDefaultsKey = "selectedVoicePromptProfileID"
    private static let developerModeDefaultsKey = "developerMode"
    private static let crashReportingEnabledDefaultsKey = "crashReportingEnabled"
    private static let displayNameDefaultsKey = "voiceDisplayName"
    private static let displayNameCustomizedDefaultsKey = "voiceDisplayNameCustomized"
    private static let chineseDisplayNameDefaultsKey = "voiceChineseDisplayName"
    private static let englishDisplayNameDefaultsKey = "voiceEnglishDisplayName"
    private static let activeVoiceModelDefaultsKey = "activeVoiceModelID"

    let floatingPanel = FloatingPanelController()
    let audioCapture = AudioCaptureService()
    let shortcutMonitor = GlobalShortcutMonitor()
    let realtimeClient: QwenRealtimeClient
    let doubaoRealtimeClient: DoubaoRealtimeClient

    init(
        persistenceStore: AppPersistenceStore = AppPersistenceStore(),
        crashDiagnosticStore: CrashDiagnosticStore = CrashDiagnosticStore(),
        crashReportService: CrashReportService = CrashReportService()
    ) {
        self.persistenceStore = persistenceStore
        self.crashDiagnosticStore = crashDiagnosticStore
        self.crashReportService = crashReportService
        let storedVoiceModelID = UserDefaults.standard.string(forKey: Self.activeVoiceModelDefaultsKey)
            ?? UserDefaults.standard.string(forKey: "activeBailianVoiceModelID")
        let supportedVoiceModelIDs = Set(ModelServiceConfiguration.voiceModelCatalog.compactMap { option in
            option.availability == .active ? option.id : nil
        })
        let resolvedVoiceModelID = storedVoiceModelID.flatMap { supportedVoiceModelIDs.contains($0) ? $0 : nil }
            ?? QwenRealtimeClient.defaultModel
        activeVoiceModelID = resolvedVoiceModelID
        realtimeClient = QwenRealtimeClient(modelID: ModelServiceConfiguration.bailianRealtime.modelID)
        doubaoRealtimeClient = DoubaoRealtimeClient()
        let storedDisplayName = UserDefaults.standard.string(forKey: Self.displayNameDefaultsKey)
        let hasExplicitDisplayNameCustomization = UserDefaults.standard.object(
            forKey: Self.displayNameCustomizedDefaultsKey
        ) as? Bool ?? storedDisplayName.map {
            !AppBrand.legacyDefaultDisplayNames.contains(
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        } ?? false
        let storedChineseDisplayName = UserDefaults.standard.string(forKey: Self.chineseDisplayNameDefaultsKey)
        let migratedChineseDisplayName = hasExplicitDisplayNameCustomization
            ? (storedDisplayName ?? AppBrand.chineseWordmark)
            : AppBrand.chineseWordmark
        chineseDisplayName = AppBrand.normalizedChineseWordmark(
            storedChineseDisplayName ?? migratedChineseDisplayName
        )
        englishDisplayName = AppBrand.normalizedEnglishWordmark(
            UserDefaults.standard.string(forKey: Self.englishDisplayNameDefaultsKey)
                ?? AppBrand.englishWordmark
        )
        iconTheme = AppIconTheme.resolved()
        interfaceLanguage = InterfaceLanguage(
            rawValue: UserDefaults.standard.string(forKey: Self.interfaceLanguageDefaultsKey) ?? ""
        ) ?? .simplifiedChinese
        convertCantonese = UserDefaults.standard.object(forKey: Self.cantoneseDefaultsKey) as? Bool ?? true
        copyWhenNoInput = UserDefaults.standard.object(forKey: Self.copyDefaultsKey) as? Bool ?? true
        showCompactTranscript = UserDefaults.standard.object(forKey: Self.compactTranscriptDefaultsKey) as? Bool ?? true
        let migratedInstructions = VoiceInputPrompt.migratedInstructions(
            from: UserDefaults.standard.string(forKey: Self.promptDefaultsKey)
        )
        let defaultProfiles = Self.defaultPromptProfiles(defaultInstructions: migratedInstructions)
        let storedProfiles = Self.migratedPromptProfiles(
            Self.loadPromptProfiles(),
            defaults: defaultProfiles
        )
        let resolvedPromptProfiles = storedProfiles.isEmpty
            ? defaultProfiles
            : storedProfiles + defaultProfiles.filter { candidate in
                !storedProfiles.contains { $0.name == candidate.name }
            }
        let storedSelectedID = UserDefaults.standard.string(forKey: Self.selectedPromptProfileDefaultsKey)
            .flatMap(UUID.init(uuidString:))
        let resolvedSelectedID = storedSelectedID.flatMap { candidate in
            resolvedPromptProfiles.contains { $0.id == candidate } ? candidate : nil
        } ?? resolvedPromptProfiles[0].id
        let resolvedPromptInstructions = resolvedPromptProfiles
            .first { $0.id == resolvedSelectedID }?.instructions
            ?? migratedInstructions
        promptProfiles = resolvedPromptProfiles
        selectedPromptProfileID = resolvedSelectedID
        promptInstructions = resolvedPromptInstructions
        launchAtLogin = LoginItemService.isEnabled
        developerMode = UserDefaults.standard.bool(forKey: Self.developerModeDefaultsKey)
        // Crash reporting is enabled for the controlled build. The legacy
        // preference is intentionally ignored so an old opt-out cannot disable
        // the built-in reporting path.
        crashReportingEnabled = true
        crashReportStatus = "已启用；异常退出后会在下次启动发送脱敏报告"
        let resolvedShortcutConfiguration = ShortcutPreferenceStore.load()
        shortcutChoice = resolvedShortcutConfiguration.choice
        customShortcutBinding = resolvedShortcutConfiguration.customBinding
        languagePreference = LanguagePreference(
            rawValue: UserDefaults.standard.string(forKey: Self.languageDefaultsKey) ?? ""
        ) ?? .automatic
        UserDefaults.standard.set(chineseDisplayName, forKey: Self.displayNameDefaultsKey)
        UserDefaults.standard.set(chineseDisplayName, forKey: Self.chineseDisplayNameDefaultsKey)
        UserDefaults.standard.set(englishDisplayName, forKey: Self.englishDisplayNameDefaultsKey)
        AkangVoiceInputTheme.apply(iconTheme)
        floatingPanel.updateDisplayName(chineseDisplayName)
        floatingPanel.updateInterfaceLanguage(interfaceLanguage)
        floatingPanel.updateShowsCompactTranscript(showCompactTranscript)
        floatingPanel.onCancelInput = { [weak self] in
            self?.cancelVoiceInput()
        }
        if storedProfiles.count != resolvedPromptProfiles.count {
            persistPromptProfiles()
        }
        if let snapshot = try? persistenceStore.load() {
            historyItems = snapshot.history.sorted { $0.date > $1.date }
            dictionaryEntries = snapshot.dictionary.sorted {
                $0.term.localizedCaseInsensitiveCompare($1.term) == .orderedAscending
            }
        }
        let previousRun = crashDiagnosticStore.beginRun()
        previousRunForCrashReporting = previousRun
        diagnosticEntries = previousRun.entries
        previousRunEndedUnexpectedly = previousRun.endedUnexpectedly
        if previousRun.endedUnexpectedly {
            recordDiagnostic("崩溃恢复", "检测到上次应用未正常退出；已保留上次运行诊断")
        }
        beginCrashReportingIfNeeded()

        audioCapture.onLevel = { [weak self] level in
            self?.floatingPanel.updateAudioLevel(level)
        }
        audioCapture.onPCM16Data = { [weak self] data in self?.appendAudioToActiveClient(data) }
        audioCapture.onNoiseDetected = { [weak self] in
            self?.floatingPanel.showListeningHint("智能开启降噪")
            self?.recordDiagnostic("降噪", "检测到环境噪声，智能开启降噪")
        }
        audioCapture.onConfigurationChanged = { [weak self] in
            self?.recordDiagnostic("音频设备", "音频引擎配置已变化")
        }
        runtimeDiagnosticsMonitor.onNetworkStatusChanged = { [weak self] status in
            Task { @MainActor in self?.recordDiagnostic("网络", status) }
        }
        runtimeDiagnosticsMonitor.start()
        configureClientCallbacks(realtimeClient)
        configureClientCallbacks(doubaoRealtimeClient)
        shortcutMonitor.start(configuration: shortcutConfiguration) { [weak self] in
            self?.toggleVoiceInput()
        }
        recordDiagnostic("应用", "启动完成，模型 \(activeVoiceModelID)")
    }

    private func configureClientCallbacks(_ client: QwenRealtimeClient) {
        client.onPartialText = { [weak self] text in self?.handleLiveTranscript(text) }
        client.onInputTranscript = { [weak self] text in self?.handleLiveTranscript(text) }
        client.onFinalText = { [weak self] text in self?.handleFinalText(text) }
        client.onUsage = { [weak self] input, output in
            self?.recordUsage(input: input, output: output)
        }
        client.onError = { [weak self] error in
            guard let self else { return }
            if self.testingConnection {
                self.finishConnectionTest(with: .failure(error.localizedDescription))
            } else {
                self.handleRealtimeError(error)
            }
        }
        client.onProtocolDiagnostic = { [weak self] message in
            self?.recordDiagnostic("Realtime 协议", message)
        }
        client.onSessionReady = { [weak self] in
            guard let self else { return }
            self.recordDiagnostic(
                "模型",
                "服务端会话已就绪：\(self.activeVoiceModelID)（\(self.realtimeProtocolLabel)）"
            )
            if self.testingConnection {
                self.finishConnectionTest(with: .success)
            }
        }
    }

    private func configureClientCallbacks(_ client: DoubaoRealtimeClient) {
        client.onPartialText = { [weak self] text in self?.handleLiveTranscript(text) }
        client.onInputTranscript = { [weak self] text in self?.handleLiveTranscript(text) }
        client.onFinalText = { [weak self] text in self?.handleFinalText(text) }
        client.onUsage = { [weak self] input, output in self?.recordUsage(input: input, output: output) }
        client.onError = { [weak self] error in self?.handleClientError(error) }
        client.onSessionReady = { [weak self] in self?.handleClientSessionReady() }
        client.onProtocolDiagnostic = { [weak self] message in self?.recordDiagnostic("豆包协议", message) }
    }

    private func recordUsage(input: Int, output: Int) {
        lastInputTokens = input
        lastOutputTokens = output
        lastTokenUsageAvailable = true
        if let itemID = latestHistoryItemID,
           let index = historyItems.firstIndex(where: { $0.id == itemID }) {
            historyItems[index].inputTokens = input
            historyItems[index].outputTokens = output
            historyItems[index].tokenUsageAvailable = true
            persistData()
        }
        recordDiagnostic("模型", "响应完成，输入 Token \(input)，输出 Token \(output)")
    }

    private func handleLiveTranscript(_ text: String) {
        guard voiceSessionState.isListening, !text.isEmpty else { return }
        partialModelText = text
        liveTranscriptDelayTask?.cancel()
        liveTranscriptDelayTask = nil
        floatingPanel.updateTranscript(text)
    }

    private func handleClientError(_ error: Error) {
        if testingConnection { finishConnectionTest(with: .failure(error.localizedDescription)) }
        else { handleRealtimeError(error) }
    }

    private func handleClientSessionReady() {
        let model = testingProvider == .doubao ? DoubaoRealtimeClient.modelID : activeVoiceModelID
        let label = testingProvider == .doubao ? "Doubao Streaming ASR 2.0 WebSocket" : realtimeProtocolLabel
        recordDiagnostic("模型", "服务端会话已就绪：\(model)（\(label)）")
        if testingConnection { finishConnectionTest(with: .success) }
    }

    func updateBrandNames(chineseName: String, englishName: String) {
        let resolvedChineseName = AppBrand.normalizedChineseWordmark(chineseName)
        let resolvedEnglishName = AppBrand.normalizedEnglishWordmark(englishName)
        let hasChanged = chineseDisplayName != resolvedChineseName || englishDisplayName != resolvedEnglishName
        chineseDisplayName = resolvedChineseName
        englishDisplayName = resolvedEnglishName
        UserDefaults.standard.set(resolvedChineseName, forKey: Self.displayNameDefaultsKey)
        UserDefaults.standard.set(true, forKey: Self.displayNameCustomizedDefaultsKey)
        UserDefaults.standard.set(resolvedChineseName, forKey: Self.chineseDisplayNameDefaultsKey)
        UserDefaults.standard.set(resolvedEnglishName, forKey: Self.englishDisplayNameDefaultsKey)
        floatingPanel.updateDisplayName(resolvedChineseName)
        if hasChanged {
            recordDiagnostic("自定义", "中英文品牌名称已更新")
        }
    }

    func openCurrentModelUsageDetails() {
        openUsageDetails(for: modelServiceConfiguration)
    }

    func openUsageDetails(for configuration: ModelServiceConfiguration) {
        recordDiagnostic("费用", "打开 \(configuration.providerName) 官方费用与额度页面")
        NSWorkspace.shared.open(configuration.usageDetailsURL)
    }

    func restoreDefaultBrandNames() {
        chineseDisplayName = AppBrand.chineseWordmark
        englishDisplayName = AppBrand.englishWordmark
        UserDefaults.standard.set(chineseDisplayName, forKey: Self.displayNameDefaultsKey)
        UserDefaults.standard.set(false, forKey: Self.displayNameCustomizedDefaultsKey)
        UserDefaults.standard.set(chineseDisplayName, forKey: Self.chineseDisplayNameDefaultsKey)
        UserDefaults.standard.set(englishDisplayName, forKey: Self.englishDisplayNameDefaultsKey)
        floatingPanel.updateDisplayName(chineseDisplayName)
        recordDiagnostic("自定义", "中英文品牌名称已恢复默认")
    }

    func updateIconTheme(_ theme: AppIconTheme) {
        guard iconTheme != theme else { return }
        iconTheme = theme
        UserDefaults.standard.set(theme.rawValue, forKey: AppIconTheme.defaultsKey)
        AkangVoiceInputTheme.apply(theme)
        applyDockIcon()
        InteractionLog.event("appearance.iconTheme.changed value=\(theme.rawValue)")
        showNotice("已切换为\(theme.title)主题")
    }

    private func applyDockIcon() {
        guard let image = iconTheme.image() else {
            InteractionLog.event("appearance.iconTheme.missingAsset value=\(iconTheme.rawValue)")
            return
        }
        NSApp.applicationIconImage = image
    }

    func toggleVoiceInput() {
        switch voiceSessionState {
        case .idle:
            Task { await startVoiceInput() }
        case .listening:
            stopVoiceInput()
        case .requestingPermission, .finishing:
            break
        }
    }

    func startVoiceInput() async {
        guard voiceSessionState == .idle else { return }
        AccessibilityTextInserter.trackFocusedElement()
        floatingPanel.prepareForNewSession(displayName: chineseDisplayName, interfaceLanguage: interfaceLanguage)
        voiceSessionState = .requestingPermission
        recordDiagnostic("录音", "请求开始语音输入")

        do {
            guard activeProviderCredentialsConfigured else {
                selectedSection = .voiceModels
                throw activeVoiceModelID == DoubaoRealtimeClient.modelID
                    ? DoubaoRealtimeError.missingCredentials
                    : QwenRealtimeError.missingCredentials
            }

            guard await audioCapture.requestPermission() else {
                microphonePermission = audioCapture.permissionState
                throw AudioCaptureError.microphoneDenied
            }
            microphonePermission = audioCapture.permissionState

            if activeVoiceModelID == "fun-asr-realtime" {
                await synchronizeFunHotwordsIfNeeded()
            }

            try connectActiveClient()
            recordDiagnostic(
                "连接",
                "已发起 \(realtimeProtocolLabel) 请求：模型 \(activeVoiceModelID)"
            )
            try await audioCapture.start()
            microphonePermission = audioCapture.permissionState
            let startedAt = audioCapture.startedAt ?? .now
            recordingStartedAt = startedAt
            processingStartedAt = nil
            partialModelText = ""
            floatingPanel.updateTranscript("")
            latestFinalText = ""
            lastInputTokens = 0
            lastOutputTokens = 0
            lastTokenUsageAvailable = false
            latestHistoryItemID = nil
            voiceSessionState = .listening(startedAt: startedAt)
            lastRecordingSummary = "正在采集并实时发送 16 kHz 单声道 PCM 音频"
            floatingPanel.updateAudioLevel(0)
            floatingPanel.show(state: .listening(startedAt: startedAt))
            recordDiagnostic("录音", "麦克风已开始采集 16 kHz 单声道 PCM")
            liveTranscriptDelayTask?.cancel()
            liveTranscriptDelayTask = Task { @MainActor [weak self] in
                try? await Task.sleep(
                    nanoseconds: UInt64(LiveTranscriptDelayPolicy.warningDelay * 1_000_000_000)
                )
                guard !Task.isCancelled, let self, case .listening = self.voiceSessionState else { return }
                guard LiveTranscriptDelayPolicy.shouldWarn(
                    capturedByteCount: self.audioCapture.capturedByteCount,
                    transcript: self.partialModelText
                ) else { return }
                self.floatingPanel.showListeningHint(
                    LiveTranscriptDelayPolicy.warningMessage,
                    autoDismissAfter: nil
                )
                self.recordDiagnostic("网络", "有效语音已采集，但实时文字等待超过 5 秒")
            }
        } catch {
            AccessibilityTextInserter.clearTrackedElement()
            microphonePermission = audioCapture.permissionState
            disconnectActiveClient()
            voiceSessionState = .idle
            errorMessage = error.localizedDescription
            recordDiagnostic("错误", error.localizedDescription)
            floatingPanel.hide()
        }
    }

    func stopVoiceInput() {
        guard case .listening(let startedAt) = voiceSessionState else { return }
        liveTranscriptDelayTask?.cancel()
        liveTranscriptDelayTask = nil
        tailDrainTask?.cancel()
        tailDrainTask = nil
        let duration = Date().timeIntervalSince(startedAt)
        lastRecordingDuration = duration
        voiceSessionState = .finishing
        isDrainingTailAudio = true
        processingStartedAt = .now
        floatingPanel.show(state: .processing)
        lastRecordingSummary = String(format: "录音 %.1f 秒，正在等待最终文字", duration)

        tailDrainTask = Task { @MainActor [weak self] in
            try? await Task.sleep(
                nanoseconds: UInt64(AudioCapturePolicy.stopTailDrainDuration * 1_000_000_000)
            )
            guard !Task.isCancelled, let self, self.voiceSessionState == .finishing else { return }
            self.tailDrainTask = nil
            // stop() synchronously drains queued MainActor PCM, pendingPCM, and
            // candidatePCM while isDrainingTailAudio is still true.
            self.audioCapture.stop()
            self.isDrainingTailAudio = false
            let capturedByteCount = self.audioCapture.capturedByteCount
            guard AudioCapturePolicy.hasEnoughAudio(byteCount: capturedByteCount) else {
                self.recordDiagnostic("录音", "未检测到足够的有效人声，已在本地清空本次输出")
                self.handleRealtimeError(AudioCaptureError.noValidSpeech)
                return
            }
            self.finishActiveClient()
            self.recordDiagnostic("录音", String(format: "停止采集，录音时长 %.2f 秒，等待最终文字", duration))
            self.responseTimeoutTask?.cancel()
            self.responseTimeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard !Task.isCancelled, let self, self.voiceSessionState == .finishing else { return }
                self.handleRealtimeError(QwenRealtimeError.server("等待最终文字超时，请重试"))
            }
        }
    }

    func cancelVoiceInput() {
        guard voiceSessionState.canCancel else { return }

        // Move to idle before stopping capture. AudioCaptureService.stop() drains
        // a final local PCM batch, and the idle guard ensures it is discarded.
        voiceSessionState = .idle
        isDrainingTailAudio = false
        tailDrainTask?.cancel()
        tailDrainTask = nil
        liveTranscriptDelayTask?.cancel()
        liveTranscriptDelayTask = nil
        responseTimeoutTask?.cancel()
        responseTimeoutTask = nil
        AccessibilityTextInserter.clearTrackedElement()
        audioCapture.stop()
        disconnectActiveClient()
        floatingPanel.hide()
        partialModelText = ""
        latestFinalText = ""
        latestHistoryItemID = nil
        recordingStartedAt = nil
        processingStartedAt = nil
        lastRecordingDuration = 0
        lastRecordingSummary = "本次语音输入已取消"
        recordDiagnostic("录音", "用户取消本次语音输入；未输出文字，未写入历史")
    }

    func saveBailianCredentials(apiKey: String, workspaceID: String) -> Bool {
        do {
            try KeychainStore.saveCredentials(apiKey: apiKey, workspaceID: workspaceID)
            apiKeyConfigured = KeychainStore.hasAPIKey()
            workspaceIDConfigured = KeychainStore.hasWorkspaceID()
            connectionTestState = .idle
            recordDiagnostic("凭证", "API Key 与 Workspace ID 已保存并完成本机回读校验")
            return apiKeyConfigured && workspaceIDConfigured
        } catch {
            apiKeyConfigured = KeychainStore.hasAPIKey()
            workspaceIDConfigured = KeychainStore.hasWorkspaceID()
            errorMessage = error.localizedDescription
            recordDiagnostic("凭证", "保存或回读校验失败：\(error.localizedDescription)")
            return false
        }
    }

    func saveBailianAPIKey(_ apiKey: String) -> Bool {
        do {
            try KeychainStore.saveAPIKey(apiKey)
            apiKeyConfigured = KeychainStore.hasAPIKey()
            connectionTestState = .idle
            recordDiagnostic("凭证", "阿里云 API Key 已保存并完成本机回读校验")
            return apiKeyConfigured
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func savedBailianAPIKey() -> String? {
        try? KeychainStore.readAPIKey()
    }

    func savedDoubaoAPIKey() -> String? {
        try? KeychainStore.readDoubaoAPIKey()
    }

    func activateBailianVoiceModel(_ modelID: String) {
        guard voiceSessionState == .idle, !testingConnection,
              ModelServiceConfiguration.voiceModelCatalog.contains(where: {
                  $0.id == modelID && $0.availability == .active
              }) else { return }
        activeVoiceModelID = modelID
        UserDefaults.standard.set(modelID, forKey: Self.activeVoiceModelDefaultsKey)
        if modelID != DoubaoRealtimeClient.modelID {
            realtimeClient.selectModel(modelID)
        }
        if modelID == "fun-asr-realtime" {
            Task { [weak self] in
                await self?.synchronizeFunHotwordsIfNeeded()
            }
        }
        connectionTestState = .idle
        doubaoConnectionTestState = .idle
        recordDiagnostic("模型", "已切换为 \(modelID)")
    }

    func saveDoubaoAPIKey(_ apiKey: String) -> Bool {
        do {
            try KeychainStore.saveDoubaoAPIKey(apiKey)
            doubaoAPIKeyConfigured = KeychainStore.hasDoubaoAPIKey()
            recordDiagnostic("凭证", "豆包 API Key 已保存并完成本机回读校验")
            return doubaoAPIKeyConfigured
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func removeDoubaoAPIKey() -> Bool {
        guard voiceSessionState == .idle, !testingConnection else { return false }
        do {
            try KeychainStore.removeDoubaoAPIKey()
            doubaoAPIKeyConfigured = false
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func removeBailianCredentials() -> Bool {
        guard voiceSessionState == .idle, !testingConnection else { return false }
        do {
            try KeychainStore.removeCredentials()
            apiKeyConfigured = false
            workspaceIDConfigured = false
            connectionTestState = .idle
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Connection tests belong to the card that invoked them, not to whichever
    /// model happens to be selected for recording at that moment.
    func testBailianConnection() {
        beginConnectionTest(for: .bailian)
    }

    func testDoubaoConnection() {
        beginConnectionTest(for: .doubao)
    }

    private func beginConnectionTest(for provider: ConnectionTestProvider) {
        guard voiceSessionState == .idle, !testingConnection else { return }
        let keyIsConfigured = provider == .doubao ? doubaoAPIKeyConfigured : apiKeyConfigured
        guard keyIsConfigured else {
            errorMessage = provider == .doubao
                ? DoubaoRealtimeError.missingCredentials.localizedDescription
                : QwenRealtimeError.missingCredentials.localizedDescription
            return
        }

        testingConnection = true
        testingProvider = provider
        setConnectionTestState(.testing, for: provider)
        recordDiagnostic(
            "连接测试",
            "开始验证 \(provider == .doubao ? "Doubao Streaming ASR 2.0 WebSocket" : realtimeProtocolLabel)"
        )

        do {
            if provider == .doubao {
                try doubaoRealtimeClient.connect()
            } else {
                try realtimeClient.connect(
                    instructions: VoiceInputPrompt.smart(
                        dictionaryEntries: dictionaryEntries,
                        customInstructions: promptInstructions
                    )
                )
            }
            connectionTestTimeoutTask?.cancel()
            connectionTestTimeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 12_000_000_000)
                guard !Task.isCancelled, let self, self.testingConnection else { return }
                self.finishConnectionTest(with: .failure("连接超时"))
            }
        } catch {
            finishConnectionTest(with: .failure(error.localizedDescription))
        }
    }

    private func finishConnectionTest(with state: ConnectionTestState) {
        connectionTestTimeoutTask?.cancel()
        connectionTestTimeoutTask = nil
        let provider = testingProvider
        testingProvider = nil
        testingConnection = false
        if provider == .doubao { doubaoRealtimeClient.disconnect() }
        else { realtimeClient.disconnect() }
        if let provider { setConnectionTestState(state, for: provider) }
        recordDiagnostic("连接测试", state.label)
    }

    private var activeProviderCredentialsConfigured: Bool {
        activeVoiceModelID == DoubaoRealtimeClient.modelID ? doubaoAPIKeyConfigured : apiKeyConfigured
    }

    private func connectActiveClient() throws {
        if activeVoiceModelID == DoubaoRealtimeClient.modelID {
            try doubaoRealtimeClient.connect()
        } else {
            try realtimeClient.connect(
                instructions: VoiceInputPrompt.smart(
                    dictionaryEntries: dictionaryEntries,
                    customInstructions: promptInstructions
                )
            )
        }
    }

    private func appendAudioToActiveClient(_ data: Data) {
        guard voiceSessionState.isListening || isDrainingTailAudio else { return }
        if activeVoiceModelID == DoubaoRealtimeClient.modelID {
            doubaoRealtimeClient.appendAudio(data)
        } else {
            realtimeClient.appendAudio(data)
        }
    }

    private func finishActiveClient() {
        if activeVoiceModelID == DoubaoRealtimeClient.modelID { doubaoRealtimeClient.finish() }
        else { realtimeClient.finish() }
    }

    private func disconnectActiveClient() {
        if activeVoiceModelID == DoubaoRealtimeClient.modelID { doubaoRealtimeClient.disconnect() }
        else { realtimeClient.disconnect() }
    }

    private func setConnectionTestState(_ state: ConnectionTestState, for provider: ConnectionTestProvider) {
        if provider == .doubao { doubaoConnectionTestState = state }
        else { connectionTestState = state }
    }

    var shortcutConfiguration: ShortcutConfiguration {
        ShortcutConfiguration(choice: shortcutChoice, customBinding: customShortcutBinding)
    }

    var shortcutLabel: String {
        shortcutConfiguration.label
    }

    @discardableResult
    func updateShortcut(_ choice: ShortcutChoice) -> Result<Void, ShortcutRegistrationError> {
        guard choice != .custom else {
            return .failure(ShortcutRegistrationError("请先录入自定义快捷键。"))
        }
        return applyShortcut(ShortcutConfiguration(choice: choice, customBinding: nil))
    }

    @discardableResult
    func updateCustomShortcut(
        _ binding: CustomShortcutBinding
    ) -> Result<Void, ShortcutRegistrationError> {
        let validation = binding.validation
        guard validation.canUse else {
            return .failure(ShortcutRegistrationError(validation.message))
        }
        return applyShortcut(ShortcutConfiguration(choice: .custom, customBinding: binding))
    }

    private func applyShortcut(
        _ configuration: ShortcutConfiguration
    ) -> Result<Void, ShortcutRegistrationError> {
        let result = shortcutMonitor.replace(with: configuration)
        switch result {
        case .success:
            do {
                try ShortcutPreferenceStore.save(configuration)
                shortcutChoice = configuration.choice
                customShortcutBinding = configuration.customBinding
                recordDiagnostic("快捷键", "已启用 \(configuration.label)")
                return .success(())
            } catch {
                _ = shortcutMonitor.replace(with: shortcutConfiguration)
                let registrationError = ShortcutRegistrationError(
                    "快捷键监听成功，但设置保存失败；旧快捷键已恢复。"
                )
                errorMessage = registrationError.message
                return .failure(registrationError)
            }
        case .failure(let error):
            errorMessage = error.message
            recordDiagnostic("快捷键", "启用失败：\(error.message)")
            return .failure(error)
        }
    }

    var currentVersion: String { BuildInfo.version }

    func startUpdateCheck() {
        guard !updateState.isBusy else {
            InteractionLog.event("update.check.ignored state=\(updateState.diagnosticLabel)")
            return
        }

        InteractionLog.event("update.check.started current=\(currentVersion)")
        updateState = .checking
        let updateService = updateService
        let currentVersion = currentVersion

        updateCheckTask = Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                await Self.fetchUpdateCheckResult(
                    updateService: updateService,
                    currentVersion: currentVersion
                )
            }.value

            guard let self, !Task.isCancelled else { return }
            self.applyUpdateCheckResult(result)
            self.updateCheckTask = nil
        }
    }

    private nonisolated static func fetchUpdateCheckResult(
        updateService: GitHubUpdateService,
        currentVersion: String
    ) async -> UpdateCheckResult {
        do {
            let release = try await updateService.fetchLatestRelease()
            return SemanticVersion(release.version) > SemanticVersion(currentVersion)
                ? .available(release)
                : .upToDate(release.version)
        } catch is CancellationError {
            return .failed("更新检查已取消，请重试。", diagnostic: "cancelled")
        } catch let error as URLError where error.code == .cancelled {
            return .failed("更新检查已取消，请重试。", diagnostic: "cancelled")
        } catch GitHubUpdateError.noPublishedRelease, GitHubUpdateError.noMacOSArchive {
            return .noDownloadAvailable
        } catch {
            return .failed(error.localizedDescription, diagnostic: error.localizedDescription)
        }
    }

    private func applyUpdateCheckResult(_ result: UpdateCheckResult) {
        switch result {
        case .available(let release):
            updateState = .available(release)
            InteractionLog.event("update.check.available latest=\(release.version) size=\(release.asset.byteCount)")
        case .upToDate(let version):
            updateState = .upToDate
            InteractionLog.event("update.check.upToDate latest=\(version)")
        case .noDownloadAvailable:
            updateState = .noDownloadAvailable
            InteractionLog.event("update.check.noDownloadAvailable")
        case .failed(let message, let diagnostic):
            updateState = .failed(message)
            InteractionLog.event("update.check.failed error=\(diagnostic)")
        }
    }

    func startAvailableUpdateDownload() {
        InteractionLog.event("update.download.tap state=\(updateState.diagnosticLabel)")
        guard case .available(let release) = updateState else {
            InteractionLog.event("update.download.ignored state=\(updateState.diagnosticLabel)")
            return
        }
        updateState = .downloading(downloadedByteCount: 0, totalByteCount: Int64(release.asset.byteCount))
        InteractionLog.event("update.download.started version=\(release.version) size=\(release.asset.byteCount)")
        showNotice("开始下载 \(release.displayVersion)，安装包 \(release.asset.formattedByteCount)")
        recordDiagnostic("更新", "开始下载 \(release.displayVersion)，\(release.asset.formattedByteCount)")

        Task { [weak self] in
            await self?.downloadAvailableUpdate(release)
        }
    }

    private func downloadAvailableUpdate(_ release: GitHubRelease) async {
        do {
            let package = try await updateService.downloadAndPrepare(release: release) { [weak self] event in
                Task { @MainActor [weak self] in
                    switch event {
                    case .receiving(let downloadedByteCount, let totalByteCount):
                        self?.updateState = .downloading(
                            downloadedByteCount: downloadedByteCount,
                            totalByteCount: totalByteCount
                        )
                    case .preparing:
                        self?.updateState = .preparing(release)
                        InteractionLog.event("update.download.preparing version=\(release.version)")
                    }
                }
            }
            downloadedUpdate = package
            updateState = .readyToRestart(package)
            InteractionLog.event("update.download.ready version=\(package.version)")
            showNotice("\(package.displayVersion) 下载完成，重启应用即可安装")
            recordDiagnostic("更新", "下载完成，等待重启安装")
        } catch {
            updateState = .failed(error.localizedDescription)
            InteractionLog.event("update.download.failed error=\(error.localizedDescription)")
            recordDiagnostic("更新", "下载失败：\(error.localizedDescription)")
        }
    }

    func installDownloadedUpdate() {
        InteractionLog.event("update.install.tap state=\(updateState.diagnosticLabel)")

        guard let downloadedUpdate else {
            InteractionLog.event("update.install.skipped reason=noPackage")
            showNotice("更新包尚未就绪，请重新下载")
            return
        }

        do {
            showNotice("正在准备安装 \(downloadedUpdate.displayVersion)，应用将重新启动")
            InteractionLog.event("update.install.schedule version=\(downloadedUpdate.version)")
            try updateService.scheduleInstallAndRestart(package: downloadedUpdate) { [weak self] in
                // The installer waits for this process to exit before replacing
                // the app bundle. Persist the intentional shutdown only after
                // the installer was started successfully.
                self?.markCleanShutdown()
            }
        } catch {
            InteractionLog.event("update.install.failed error=\(error.localizedDescription)")
            updateState = .failed(error.localizedDescription)
            showNotice("安装准备失败：\(error.localizedDescription)")
        }
    }

    func restoreDefaultPrompt() {
        promptInstructions = VoiceInputPrompt.defaultInstructions
        recordDiagnostic("提示词", "已恢复默认语音整理规则")
    }

    func selectPromptProfile(_ id: UUID) {
        guard let profile = promptProfiles.first(where: { $0.id == id }) else { return }
        selectedPromptProfileID = id
        UserDefaults.standard.set(id.uuidString, forKey: Self.selectedPromptProfileDefaultsKey)
        promptInstructions = profile.instructions
        recordDiagnostic("提示词", "已切换规则方案：\(profile.name)")
    }

    func announce(_ message: String) {
        showNotice(message)
    }

    @discardableResult
    func createPromptProfile(
        named name: String,
        instructions: String = "",
        activate: Bool = true
    ) -> PromptProfile {
        let cleanedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let profile = PromptProfile(
            name: cleanedName.isEmpty ? "新规则" : cleanedName,
            instructions: instructions
        )
        promptProfiles.append(profile)
        persistPromptProfiles()
        if activate {
            selectPromptProfile(profile.id)
        }
        return profile
    }

    @discardableResult
    func createAdjustedPromptProfile(from profile: PromptProfile) -> PromptProfile {
        createPromptProfile(
            named: "\(profile.name)（已调整）",
            instructions: profile.instructions,
            activate: true
        )
    }

    func nextCustomPromptProfileName() -> String {
        let baseName = "自定义表达"
        var index = 1
        var candidate = baseName
        while promptProfiles.contains(where: { $0.name == candidate }) {
            index += 1
            candidate = "\(baseName) \(index)"
        }
        return candidate
    }

    func updatePromptProfile(_ id: UUID, instructions: String) {
        let cleanedInstructions = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedInstructions.isEmpty,
              let index = promptProfiles.firstIndex(where: { $0.id == id }) else {
            return
        }
        promptProfiles[index].instructions = cleanedInstructions
        persistPromptProfiles()
        if selectedPromptProfileID == id {
            promptInstructions = cleanedInstructions
        }
        recordDiagnostic("提示词", "已更新规则方案：\(promptProfiles[index].name)")
    }

    func setSmartPromptProfile(from profile: PromptProfile) {
        guard let smartIndex = promptProfiles.firstIndex(where: { $0.name == "智能整理" }) else {
            return
        }

        promptProfiles[smartIndex].instructions = profile.instructions
        persistPromptProfiles()
        selectPromptProfile(promptProfiles[smartIndex].id)
        recordDiagnostic("提示词", "已将「\(profile.name)」设为智能整理")
    }

    func deletePromptProfile(_ id: UUID) {
        guard promptProfiles.count > 1,
              let index = promptProfiles.firstIndex(where: { $0.id == id }) else {
            return
        }
        promptProfiles.remove(at: index)
        persistPromptProfiles()
        if selectedPromptProfileID == id {
            selectPromptProfile(promptProfiles[min(index, promptProfiles.count - 1)].id)
        }
    }

    func renameSelectedPromptProfile(to name: String) {
        let cleanedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedName.isEmpty,
              let index = promptProfiles.firstIndex(where: { $0.id == selectedPromptProfileID }) else {
            return
        }
        promptProfiles[index].name = cleanedName
        persistPromptProfiles()
    }

    func deleteSelectedPromptProfile() {
        guard promptProfiles.count > 1,
              let index = promptProfiles.firstIndex(where: { $0.id == selectedPromptProfileID }) else {
            return
        }
        promptProfiles.remove(at: index)
        persistPromptProfiles()
        selectPromptProfile(promptProfiles[min(index, promptProfiles.count - 1)].id)
    }

    var selectedPromptProfileName: String {
        guard let profile = promptProfiles.first(where: { $0.id == selectedPromptProfileID }) else {
            return localizedPromptProfileName("智能整理")
        }
        return localizedPromptProfileName(profile.name)
    }

    func localizedPromptProfileName(_ name: String) -> String {
        guard interfaceLanguage == .english else { return name }
        return switch name {
        case "智能整理": "Smart Cleanup"
        case "原声直达": "Faithful Transcription"
        case "清晰表达": "Clear Writing"
        case "正式成文": "Formal Writing"
        case "要点速记": "Key Points"
        default: name
        }
    }

    private static func defaultPromptProfiles(defaultInstructions: String) -> [PromptProfile] {
        [
            PromptProfile(name: "智能整理", instructions: defaultInstructions),
            PromptProfile(
                name: "原声直达",
                instructions: """
                你是语音输入记录器。把用户语音整理成准确、自然、可直接发送的文字。
                保留用户的语言风格、语气和信息重点，补充必要的标点与分段。
                输出整理后的最终文字，不解释处理过程。
                """
            ),
            PromptProfile(
                name: "清晰表达",
                instructions: """
                你是语音输入表达助手。将零散口述组织成自然、完整、可直接发送的日常文字。
                保留用户的立场、语气和信息重点，补足必要衔接，使读者无需了解上下文也能清楚理解；根据语义自动分段和组织重点。
                输出整理后的最终文字，不解释处理过程。
                """
            ),
            PromptProfile(
                name: "正式成文",
                instructions: """
                你是正式书面表达助手。将用户语音整理为完整、克制、礼貌、可直接发送的书面文字。
                保留事实、立场和信息边界，使用清晰的逻辑和自然段落；适合邮件、工作沟通和对外说明。
                输出整理后的最终文字，不解释处理过程。
                """
            ),
            PromptProfile(
                name: "要点速记",
                instructions: """
                你是要点速记助手。将用户语音提炼为清晰、可执行的重点内容。
                先呈现结论，再按事项、待办或问题组织为简洁的编号要点；每一点只表达一个核心信息。
                输出整理后的最终文字，不解释处理过程。
                """
            )
        ]
    }

    private static func migratedPromptProfiles(
        _ storedProfiles: [PromptProfile],
        defaults: [PromptProfile]
    ) -> [PromptProfile] {
        let clearExpression = defaults.first { $0.name == "清晰表达" }
        let smartExpression = defaults.first { $0.name == "智能整理" }

        return storedProfiles.map { profile in
            if profile.name == "贴心润色", let clearExpression {
                return PromptProfile(
                    id: profile.id,
                    name: clearExpression.name,
                    instructions: clearExpression.instructions,
                    createdAt: profile.createdAt
                )
            }

            // Migrate only a known built-in smart rule. A custom rule that was
            // copied into "智能整理" remains the user's local source of truth.
            if profile.name == "智能整理",
               VoiceInputPrompt.isLegacyBuiltInInstructions(profile.instructions),
               let smartExpression {
                return PromptProfile(
                    id: profile.id,
                    name: smartExpression.name,
                    instructions: smartExpression.instructions,
                    createdAt: profile.createdAt
                )
            }

            return profile
        }
    }

    func updateLaunchAtLogin(_ enabled: Bool) {
        do {
            try LoginItemService.setEnabled(enabled)
            launchAtLogin = LoginItemService.isEnabled
        } catch {
            launchAtLogin = LoginItemService.isEnabled
            errorMessage = "无法更新开机启动：\(error.localizedDescription)"
        }
    }

    func saveDictionaryEntry(_ entry: DictionaryEntry) {
        if let index = dictionaryEntries.firstIndex(where: { $0.id == entry.id }) {
            dictionaryEntries[index] = entry
        } else {
            dictionaryEntries.append(entry)
        }
        dictionaryEntries.sort {
            $0.term.localizedCaseInsensitiveCompare($1.term) == .orderedAscending
        }
        persistData()
        synchronizeFunHotwordsInBackgroundIfActive()
    }

    func deleteDictionaryEntry(_ entry: DictionaryEntry) {
        dictionaryEntries.removeAll { $0.id == entry.id }
        persistData()
        synchronizeFunHotwordsInBackgroundIfActive()
    }

    /// Fun-ASR has no LLM prompt channel. Its provider-native enhancement is a
    /// hotword vocabulary, which we derive from the same local dictionary that
    /// Qwen receives as contextual instructions. This flow never asks the user
    /// for a Workspace ID: the public DashScope endpoint is API-key based.
    private func synchronizeFunHotwordsIfNeeded() async {
        guard apiKeyConfigured else { return }
        guard let apiKey = try? KeychainStore.readAPIKey(), !apiKey.isEmpty else { return }

        funHotwordSyncMessage = "正在同步个人词典热词…"
        recordDiagnostic("热词", "开始同步 Fun-ASR 个人词典（仅使用 API Key）")
        do {
            let result = try await FunASRHotwordService.synchronize(
                entries: dictionaryEntries,
                apiKey: apiKey
            )
            realtimeClient.setFunVocabularyID(result.vocabularyID)
            if result.vocabularyID != nil {
                funHotwordSyncMessage = "个人词典热词已就绪（\(result.entryCount) 条）"
                recordDiagnostic(
                    "热词",
                    "Fun-ASR 热词已\(result.changed ? "同步" : "复用")：\(result.entryCount) 条，词表 ID 已保存"
                )
            } else {
                funHotwordSyncMessage = nil
                recordDiagnostic("热词", "个人词典为空，Fun-ASR 将使用基础实时转写")
            }
        } catch {
            // Recording remains usable without a hotword list. Do not turn an
            // optional recognition enhancement into a hard dependency.
            realtimeClient.setFunVocabularyID(nil)
            funHotwordSyncMessage = "个人词典热词暂未同步，已使用基础识别"
            recordDiagnostic("热词", "同步失败，已降级为基础识别：\(error.localizedDescription)")
        }
    }

    private func synchronizeFunHotwordsInBackgroundIfActive() {
        guard activeVoiceModelID == "fun-asr-realtime", voiceSessionState == .idle else { return }
        Task { [weak self] in
            await self?.synchronizeFunHotwordsIfNeeded()
        }
    }

    func deleteHistoryItem(_ item: HistoryItem) {
        historyItems.removeAll { $0.id == item.id }
        if selectedHistoryItem?.id == item.id {
            selectedHistoryItem = nil
        }
        persistData()
    }

    func copyHistoryItem(_ item: HistoryItem) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.text, forType: .string)
        showNotice("已复制此条内容")
        recordDiagnostic("历史记录", "已复制一条历史文字")
    }

    func dismissNotice() {
        noticeDismissTask?.cancel()
        noticeDismissTask = nil
        noticeMessage = nil
    }

    func requestAccessibilityPermission() {
        recordDiagnostic("权限", "请求辅助功能权限")
        AccessibilityTextInserter.requestPermissionPrompt()
        Task { @MainActor [weak self] in
            for _ in 0..<30 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self else { return }
                self.accessibilityPermission = .current
                if self.accessibilityPermission == .authorized {
                    self.recordDiagnostic("权限", "辅助功能权限已授权")
                    return
                }
            }
        }
    }

    func handleMicrophonePermissionAction() {
        switch microphonePermission {
        case .notDetermined:
            recordDiagnostic("权限", "请求麦克风权限")
            Task { @MainActor [weak self] in
                guard let self else { return }
                let granted = await self.audioCapture.requestPermission()
                self.microphonePermission = self.audioCapture.permissionState
                self.recordDiagnostic("权限", granted ? "麦克风权限已授权" : "麦克风权限未授权")
            }
        case .denied, .restricted:
            openPrivacySettings(anchor: "Privacy_Microphone")
        case .authorized:
            break
        }
    }

    func openAccessibilitySettings() {
        openPrivacySettings(anchor: "Privacy_Accessibility")
    }

    func requestInputMonitoringPermission() {
        recordDiagnostic("权限", "请求输入监控权限")
        let probe = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: CGEventMask(1 << CGEventType.keyDown.rawValue),
            callback: { _, _, event, _ in Unmanaged.passUnretained(event) },
            userInfo: nil
        )
        if let probe {
            CFMachPortInvalidate(probe)
        }
        InputMonitoringPermissionState.request()
        inputMonitoringPermission = .current
        openInputMonitoringSettings()
        Task { @MainActor [weak self] in
            for _ in 0..<30 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self else { return }
                self.refreshPermissionStates()
                if self.inputMonitoringPermission == .authorized {
                    self.recordDiagnostic("权限", "输入监控权限已授权")
                    return
                }
            }
        }
    }

    func openInputMonitoringSettings() {
        openPrivacySettings(anchor: "Privacy_ListenEvent")
    }

    func revealCurrentApp() {
        recordDiagnostic("权限", "在 Finder 中定位当前运行副本")
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    func refreshPermissionStates() {
        microphonePermission = audioCapture.permissionState
        let previousAccessibilityPermission = accessibilityPermission
        accessibilityPermission = .current
        let previousInputMonitoringPermission = inputMonitoringPermission
        inputMonitoringPermission = .current
        if shortcutConfiguration.requiresInputMonitoring,
           previousInputMonitoringPermission != .authorized,
           inputMonitoringPermission == .authorized,
           (!shortcutConfiguration.requiresAccessibilityControl || accessibilityPermission == .authorized) {
            shortcutMonitor.start(configuration: shortcutConfiguration) { [weak self] in
                self?.toggleVoiceInput()
            }
            recordDiagnostic("权限", "输入监控权限已授权，快捷键监听已重启")
        }
        if shortcutConfiguration.requiresAccessibilityControl,
           previousAccessibilityPermission != .authorized,
           accessibilityPermission == .authorized,
           (!shortcutConfiguration.requiresInputMonitoring || inputMonitoringPermission == .authorized) {
            shortcutMonitor.start(configuration: shortcutConfiguration) { [weak self] in
                self?.toggleVoiceInput()
            }
            recordDiagnostic("权限", "辅助功能权限已授权，Fn 全局监听已重启")
        }
    }

    func copyDiagnosticReport() {
        let report = DiagnosticReportBuilder.build(
            entries: diagnosticEntries,
            readiness: readiness,
            microphonePermission: microphonePermission,
            accessibilityPermission: accessibilityPermission,
            model: activeVoiceModelID,
            inputTokens: lastInputTokens,
            outputTokens: lastOutputTokens
        )
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
        recordDiagnostic("诊断", "诊断报告已复制到剪贴板")
    }

    func clearDiagnostics() {
        diagnosticEntries.removeAll()
        crashDiagnosticStore.clear()
        recordDiagnostic("诊断", "当前会话诊断已清空")
    }

    func sendCrashReportTest() {
        guard crashReportingEnabled else {
            crashReportStatus = "自动崩溃上报当前不可用"
            return
        }
        guard crashReportTokenConfigured else {
            crashReportStatus = "当前版本未配置崩溃上报地址"
            return
        }
        crashReportTask?.cancel()
        crashReportStatus = "正在发送测试告警…"
        let entries = diagnosticEntries
        let service = crashReportService
        crashReportTask = Task { [weak self] in
            let result = await service.sendTestReport(entries: entries)
            guard !Task.isCancelled else { return }
            self?.crashReportStatus = result.displayMessage
        }
    }

    #if DEBUG
    func triggerCrashReportTest() -> Never {
        guard developerMode else {
            fatalError("Crash test is only available in developer mode")
        }
        recordDiagnostic("崩溃测试", "开始执行受控崩溃；下次启动应自动整理并上报")
        fatalError("Noboard controlled crash-reporting test")
    }
    #endif

    func retryPendingCrashReports() {
        guard crashReportingEnabled else {
            crashReportStatus = "自动崩溃上报当前不可用"
            return
        }
        guard crashReportTokenConfigured else {
            crashReportStatus = "当前版本未配置崩溃上报地址"
            return
        }
        crashReportTask?.cancel()
        crashReportStatus = "正在重试本机待发送报告…"
        let service = crashReportService
        crashReportTask = Task { [weak self] in
            let result = await service.flush()
            guard !Task.isCancelled else { return }
            self?.crashReportStatus = result.displayMessage
        }
    }

    func markCleanShutdown() {
        crashReportTask?.cancel()
        recordDiagnostic("应用", "正常退出")
        crashDiagnosticStore.markCleanShutdown()
        runtimeDiagnosticsMonitor.stop()
    }

    private func handleCrashReportingPreferenceChanged() {
        if crashReportingEnabled {
            if didSchedulePreviousCrashReport {
                retryPendingCrashReports()
            } else {
                beginCrashReportingIfNeeded()
            }
            return
        }

        crashReportTask?.cancel()
        crashReportStatus = "正在清除本机待发送报告…"
        let service = crashReportService
        crashReportTask = Task { [weak self] in
            let cleared = await service.clearPending()
            guard !Task.isCancelled else { return }
            self?.crashReportStatus = cleared
                ? "已关闭，并已清除本机待发送报告"
                : "已关闭；本机待发送报告清除失败"
        }
    }

    private func beginCrashReportingIfNeeded() {
        guard crashReportingEnabled, !didSchedulePreviousCrashReport else { return }
        didSchedulePreviousCrashReport = true
        crashReportStatus = previousRunForCrashReporting.endedUnexpectedly
            ? "正在整理并发送上次异常退出报告…"
            : "正在检查本机待发送报告…"
        let previousRun = previousRunForCrashReporting
        let service = crashReportService
        crashReportTask = Task { [weak self] in
            // Keep startup responsive: file scanning, the retry grace period,
            // and network delivery run in a utility task, not on MainActor.
            let result = await Task.detached(priority: .utility) {
                await service.capturePreviousRunAndFlush(previousRun)
            }.value
            guard !Task.isCancelled else { return }
            self?.crashReportStatus = result.displayMessage
        }
    }

    private func handleFinalText(_ text: String) {
        guard voiceSessionState.acceptsFinalText else {
            recordDiagnostic("模型", "忽略非等待结果状态下返回的迟到文字")
            return
        }
        liveTranscriptDelayTask?.cancel()
        liveTranscriptDelayTask = nil
        let finalText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !finalText.isEmpty else {
            handleRealtimeError(QwenRealtimeError.server("模型未返回文字"))
            return
        }

        latestFinalText = finalText
        let recordingDuration = lastRecordingDuration
        let processingDuration = processingStartedAt.map { Date().timeIntervalSince($0) } ?? 0
        let inserted = AccessibilityTextInserter.insertIntoFocusedElement(finalText)

        if inserted {
            floatingPanel.hide()
        } else {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(finalText, forType: .string)
            let fallbackReason: ClipboardFallbackReason = accessibilityPermission == .authorized
                ? .inputUnavailable
                : .accessibilityPermissionMissing
            floatingPanel.show(state: .clipboard(preview: finalText, reason: fallbackReason))
        }

        historyItems.insert(
            .init(
                date: .now,
                text: finalText,
                recordingDuration: recordingDuration,
                processingDuration: processingDuration,
                model: activeVoiceModelID,
                inputTokens: lastInputTokens,
                outputTokens: lastOutputTokens,
                tokenUsageAvailable: lastTokenUsageAvailable
            ),
            at: 0
        )
        latestHistoryItemID = historyItems[0].id
        persistData()
        recordDiagnostic(
            "输出",
            String(
                format: "完成，模型 %@，文字 %d 字，停止到结果 %.2f 秒，输出方式：%@",
                activeVoiceModelID,
                finalText.count,
                processingDuration,
                inserted ? "输入框" : "剪贴板"
            )
        )
        lastRecordingSummary = String(
            format: "完成：录音 %.1f 秒，停止到结果 %.2f 秒",
            recordingDuration,
            processingDuration
        )
        responseTimeoutTask?.cancel()
        responseTimeoutTask = nil
        voiceSessionState = .idle
        recordingStartedAt = nil
        processingStartedAt = nil
    }

    private func handleRealtimeError(_ error: Error) {
        guard voiceSessionState != .idle else {
            recordDiagnostic("模型", "忽略会话结束后的迟到错误：\(error.localizedDescription)")
            return
        }
        liveTranscriptDelayTask?.cancel()
        liveTranscriptDelayTask = nil
        tailDrainTask?.cancel()
        tailDrainTask = nil
        isDrainingTailAudio = false
        AccessibilityTextInserter.clearTrackedElement()
        audioCapture.stop()
        responseTimeoutTask?.cancel()
        responseTimeoutTask = nil
        disconnectActiveClient()
        let isOffline = VoiceInputNetworkErrorPresentation.isOffline(error)
        if isOffline {
            floatingPanel.showError(
                VoiceInputNetworkErrorPresentation.noNetworkMessage,
                autoDismissAfter: 4
            )
        } else {
            floatingPanel.hide()
        }
        voiceSessionState = .idle
        recordingStartedAt = nil
        processingStartedAt = nil
        errorMessage = isOffline
            ? VoiceInputNetworkErrorPresentation.noNetworkMessage
            : error.localizedDescription
        recordDiagnostic("错误", error.localizedDescription)
    }

    private func persistData() {
        do {
            try persistenceStore.save(
                AppDataSnapshot(history: historyItems, dictionary: dictionaryEntries)
            )
        } catch {
            errorMessage = "无法保存本地数据：\(error.localizedDescription)"
        }
    }

    private func syncCurrentPromptProfile() {
        guard let index = promptProfiles.firstIndex(where: { $0.id == selectedPromptProfileID }),
              promptProfiles[index].instructions != promptInstructions else {
            return
        }
        promptProfiles[index].instructions = promptInstructions
        persistPromptProfiles()
    }

    private func persistPromptProfiles() {
        guard let data = try? JSONEncoder().encode(promptProfiles) else { return }
        UserDefaults.standard.set(data, forKey: Self.promptProfilesDefaultsKey)
        UserDefaults.standard.set(selectedPromptProfileID.uuidString, forKey: Self.selectedPromptProfileDefaultsKey)
    }

    private static func loadPromptProfiles() -> [PromptProfile] {
        guard let data = UserDefaults.standard.data(forKey: promptProfilesDefaultsKey),
              let profiles = try? JSONDecoder().decode([PromptProfile].self, from: data) else {
            return []
        }
        return profiles.filter {
            !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !$0.instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    func showNotice(_ message: String) {
        noticeDismissTask?.cancel()
        noticeMessage = message
        noticeDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            self?.noticeMessage = nil
        }
    }

    private func openPrivacySettings(anchor: String) {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)"
        ) else { return }
        recordDiagnostic("权限", "打开 macOS 隐私与安全设置：\(anchor)")
        NSWorkspace.shared.open(url)
    }

    private func recordDiagnostic(_ category: String, _ message: String) {
        let entry = DiagnosticEntry(category: category, message: message)
        diagnosticEntries.append(entry)
        if diagnosticEntries.count > 100 {
            diagnosticEntries.removeFirst(diagnosticEntries.count - 100)
        }
        crashDiagnosticStore.append(entry)
    }

    private var realtimeProtocolLabel: String {
        switch activeVoiceModelID {
        case "fun-asr-realtime": "Fun-ASR WebSocket"
        case DoubaoRealtimeClient.modelID: "Doubao Streaming ASR 2.0 WebSocket"
        default: "Qwen 3.5 Omni Realtime WebSocket"
        }
    }
}
