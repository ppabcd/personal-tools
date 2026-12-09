import SwiftUI

struct RootView: View {
    private static let popoverSize = CGSize(width: 340, height: 460)

    @EnvironmentObject private var popoverController: PopoverController
    @EnvironmentObject private var appLock: AppLock
    @EnvironmentObject private var cloudflareSetup: CloudflareSetupSession
    @EnvironmentObject private var availability: ToolAvailability
    @State private var selectedTool = Tool.twoFactor
    @State private var settingsError: String?
    @State private var isShowingBrowserExtension = false
    private let devToolboxInput: String

    /// The starting tab, and text already in the Dev toolbox: used for the README screenshots.
    init(initialTool: Tool = .twoFactor, devToolboxInput: String = "") {
        _selectedTool = State(initialValue: initialTool)
        self.devToolboxInput = devToolboxInput
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let settingsError {
                ErrorBanner(message: settingsError)
            }
            Divider()
            unlockedContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: Self.popoverSize.width, height: Self.popoverSize.height)
        .onChange(of: popoverController.presentationCount, prepareForPresentation)
        .onChange(of: availability.isMoneyEnabled) { leaveUnavailableTool() }
    }

    private var header: some View {
        HStack(spacing: 4) {
            ToolPicker(selection: $selectedTool)
            Spacer()
            SettingsMenu(errorMessage: $settingsError, onShowBrowserExtension: { isShowingBrowserExtension = true })
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var unlockedContent: some View {
        if !popoverController.isPresented {
            Color.clear
        } else if appLock.isLocked {
            LockedView(failureMessage: appLock.failureMessage, onUnlock: requestUnlock)
        } else {
            selectedToolView
        }
    }

    @ViewBuilder
    private var selectedToolView: some View {
        if cloudflareSetup.isActive {
            CloudflareSetupView()
        } else if isShowingBrowserExtension {
            BrowserExtensionView(onClose: { isShowingBrowserExtension = false })
        } else {
            toolView
        }
    }

    @ViewBuilder
    private var toolView: some View {
        switch selectedTool {
        case .twoFactor: TwoFactorView()
        case .emailCodes: EmailCodesView()
        case .transactions: TransactionsView()
        case .devToolbox: DevToolboxView(initialInput: devToolboxInput)
        }
    }

    private func leaveUnavailableTool() {
        if !availability.isAvailable(selectedTool) { selectedTool = .twoFactor }
    }

    private func prepareForPresentation() {
        appLock.relockIfIdle()
        guard appLock.isLocked else { return }
        requestUnlock()
    }

    private func requestUnlock() {
        Task {
            await popoverController.keepOpen(whileAwaiting: { await appLock.unlock() })
        }
    }
}
