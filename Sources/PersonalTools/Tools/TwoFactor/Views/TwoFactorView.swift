import SwiftUI

struct TwoFactorView: View {
    private enum Screen: Equatable {
        case list
        case add
        case edit(OTPAccount)
        case backup
    }

    @EnvironmentObject private var popoverController: PopoverController
    @EnvironmentObject private var store: AccountStore
    @State private var screen = Screen.list

    var body: some View {
        currentScreen
            .onAppear(perform: store.reload)
            .onDisappear(perform: store.forget)
            .onChange(of: popoverController.presentationCount) { screen = .list }
    }

    @ViewBuilder
    private var currentScreen: some View {
        switch screen {
        case .list:
            AccountListView(
                onAdd: { screen = .add },
                onEdit: { screen = .edit($0) },
                onOpenBackup: { screen = .backup }
            )
        case .add:
            AddAccountView(onClose: showList)
        case .edit(let account):
            EditAccountView(account: account, onClose: showList)
        case .backup:
            BackupView(onClose: showList)
        }
    }

    private func showList() {
        screen = .list
    }
}
