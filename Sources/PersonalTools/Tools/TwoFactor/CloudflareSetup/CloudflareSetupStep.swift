import Foundation

enum CloudflareSetupStep: Int, CaseIterable, Identifiable {
    case findZone
    case checkEmailRouting
    case deployWorker
    case publishWorker
    case routeAddress
    case prepareBucket
    case createBackupKey
    case firstBackup

    var id: Int { rawValue }

    var isBackup: Bool { rawValue >= CloudflareSetupStep.prepareBucket.rawValue }

    var title: String {
        switch self {
        case .findZone: "Find the domain"
        case .checkEmailRouting: "Check Email Routing"
        case .deployWorker: "Deploy the relay Worker"
        case .publishWorker: "Publish it on workers.dev"
        case .routeAddress: "Route the address to the Worker"
        case .prepareBucket: "Prepare the R2 bucket"
        case .createBackupKey: "Create a key for that bucket only"
        case .firstBackup: "Upload the first encrypted backup"
        }
    }
}
