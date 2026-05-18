import Foundation

struct ServerConfig: Codable, Equatable {
    var host: String
    var port: Int
    var username: String
    var password: String
    var remotePath: String
}

struct SyncRecord: Identifiable, Codable {
    let id: UUID
    let date: Date
    let localPath: String
    let remotePath: String
    let totalSize: Int64
    let fileCount: Int
    var status: SyncStatus
    var backupPath: String?
    
    enum SyncStatus: String, Codable {
        case success
        case failed
        case rolledBack
    }
}

class SyncProgress: ObservableObject {
    @Published var isSyncing = false
    @Published var totalSize: Int64 = 0
    @Published var transferredSize: Int64 = 0
    @Published var currentFile: String = ""
    @Published var fileProgress: Double = 0
    @Published var overallProgress: Double = 0
    @Published var message: String = ""
    
    var percentage: Double {
        guard totalSize > 0 else { return 0 }
        return Double(transferredSize) / Double(totalSize)
    }
}
