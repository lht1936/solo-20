import Foundation

class DataManager: ObservableObject {
    static let shared = DataManager()
    
    @Published var serverConfig: ServerConfig?
    @Published var syncHistory: [SyncRecord] = []
    
    private let configFile: URL
    private let historyFile: URL
    
    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let appDir = appSupport.appendingPathComponent("CloudSync")
        try? FileManager.default.createDirectory(at: appDir, withIntermediateDirectories: true)
        
        configFile = appDir.appendingPathComponent("config.json")
        historyFile = appDir.appendingPathComponent("history.json")
        
        loadConfig()
        loadHistory()
    }
    
    func saveConfig(_ config: ServerConfig) {
        serverConfig = config
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        if let data = try? encoder.encode(config) {
            try? data.write(to: configFile)
        }
    }
    
    func loadConfig() {
        if let data = try? Data(contentsOf: configFile),
           let config = try? JSONDecoder().decode(ServerConfig.self, from: data) {
            serverConfig = config
        }
    }
    
    func addSyncRecord(_ record: SyncRecord) {
        syncHistory.insert(record, at: 0)
        saveHistory()
    }
    
    func updateSyncRecord(_ record: SyncRecord) {
        if let index = syncHistory.firstIndex(where: { $0.id == record.id }) {
            syncHistory[index] = record
            saveHistory()
        }
    }
    
    private func saveHistory() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        if let data = try? encoder.encode(syncHistory) {
            try? data.write(to: historyFile)
        }
    }
    
    private func loadHistory() {
        if let data = try? Data(contentsOf: historyFile),
           let history = try? JSONDecoder().decode([SyncRecord].self, from: data) {
            syncHistory = history
        }
    }
}
