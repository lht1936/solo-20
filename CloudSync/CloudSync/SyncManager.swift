import Foundation

class SyncManager: ObservableObject {
    static let shared = SyncManager()
    
    @Published var progress = SyncProgress()
    
    private init() {}
    
    private func executeCommand(_ command: String, arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [command] + arguments
        
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        
        try process.run()
        process.waitUntilExit()
        
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8) ?? ""
        
        if process.terminationStatus != 0 {
            throw NSError(domain: "SyncError", code: Int(process.terminationStatus), userInfo: [
                NSLocalizedDescriptionKey: output
            ])
        }
        
        return output
    }
    
    func calculateTotalSize(localPath: String) -> (size: Int64, fileCount: Int) {
        let fileManager = FileManager.default
        var totalSize: Int64 = 0
        var fileCount = 0
        
        if let enumerator = fileManager.enumerator(atPath: localPath) {
            while let element = enumerator.nextObject() as? String {
                let fullPath = (localPath as NSString).appendingPathComponent(element)
                let attrs = try? fileManager.attributesOfItem(atPath: fullPath)
                if let size = attrs?[.size] as? Int64 {
                    totalSize += size
                    fileCount += 1
                }
            }
        } else {
            let attrs = try? fileManager.attributesOfItem(atPath: localPath)
            if let size = attrs?[.size] as? Int64 {
                totalSize = size
                fileCount = 1
            }
        }
        
        return (totalSize, fileCount)
    }
    
    private func createBackup(config: ServerConfig, backupName: String) throws -> String {
        let backupPath = "\(config.remotePath)_backup_\(backupName)"
        let sshCommand = "if [ -d '\(config.remotePath)' ]; then cp -r '\(config.remotePath)' '\(backupPath)'; fi"
        
        _ = try executeCommand("ssh", arguments: [
            "-o", "StrictHostKeyChecking=no",
            "-p", "\(config.port)",
            "\(config.username)@\(config.host)",
            sshCommand
        ])
        
        return backupPath
    }
    
    private func removeBackup(config: ServerConfig, backupPath: String) throws {
        let sshCommand = "rm -rf '\(backupPath)'"
        _ = try executeCommand("ssh", arguments: [
            "-o", "StrictHostKeyChecking=no",
            "-p", "\(config.port)",
            "\(config.username)@\(config.host)",
            sshCommand
        ])
    }
    
    func rollback(config: ServerConfig, backupPath: String, originalPath: String) throws {
        DispatchQueue.main.async {
            self.progress.message = "正在回滚..."
            self.progress.isSyncing = true
        }
        
        defer {
            DispatchQueue.main.async {
                self.progress.isSyncing = false
            }
        }
        
        let sshCommand = "rm -rf '\(originalPath)' && cp -r '\(backupPath)' '\(originalPath)'"
        _ = try executeCommand("ssh", arguments: [
            "-o", "StrictHostKeyChecking=no",
            "-p", "\(config.port)",
            "\(config.username)@\(config.host)",
            sshCommand
        ])
        
        try removeBackup(config: config, backupPath: backupPath)
        
        DispatchQueue.main.async {
            self.progress.message = "回滚完成"
        }
    }
    
    func syncFile(config: ServerConfig, localPath: String, completion: @escaping (Result<(backupPath: String, totalSize: Int64, fileCount: Int), Error>) -> Void) {
        DispatchQueue.main.async {
            self.progress.message = "准备同步..."
            self.progress.isSyncing = true
        }
        
        let (totalSize, fileCount) = calculateTotalSize(localPath: localPath)
        
        DispatchQueue.main.async {
            self.progress.totalSize = totalSize
            self.progress.transferredSize = 0
        }
        
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyyMMdd_HHmmss"
        let backupName = dateFormatter.string(from: Date())
        
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                DispatchQueue.main.async {
                    self.progress.message = "创建服务器备份..."
                }
                
                let backupPath = try self.createBackup(config: config, backupName: backupName)
                
                DispatchQueue.main.async {
                    self.progress.message = "正在同步文件..."
                }
                
                let isDirectory = (try? URL(fileURLWithPath: localPath).resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                
                let rsyncArgs: [String]
                if isDirectory {
                    rsyncArgs = [
                        "-avz",
                        "--progress",
                        "-e", "ssh -o StrictHostKeyChecking=no -p \(config.port)",
                        "\(localPath)/",
                        "\(config.username)@\(config.host):\(config.remotePath)/"
                    ]
                } else {
                    rsyncArgs = [
                        "-avz",
                        "--progress",
                        "-e", "ssh -o StrictHostKeyChecking=no -p \(config.port)",
                        localPath,
                        "\(config.username)@\(config.host):\(config.remotePath)/"
                    ]
                }
                
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
                process.arguments = ["rsync"] + rsyncArgs
                
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                
                pipe.fileHandleForReading.readabilityHandler = { handle in
                    let data = handle.availableData
                    if let output = String(data: data, encoding: .utf8) {
                        self.parseRsyncOutput(output, totalSize: totalSize)
                    }
                }
                
                try process.run()
                process.waitUntilExit()
                
                if process.terminationStatus != 0 {
                    throw NSError(domain: "SyncError", code: Int(process.terminationStatus), userInfo: [
                        NSLocalizedDescriptionKey: "同步失败"
                    ])
                }
                
                DispatchQueue.main.async {
                    self.progress.message = "同步完成"
                    self.progress.isSyncing = false
                    self.progress.transferredSize = totalSize
                }
                
                completion(.success((backupPath, totalSize, fileCount)))
                
            } catch {
                DispatchQueue.main.async {
                    self.progress.message = "同步失败: \(error.localizedDescription)"
                    self.progress.isSyncing = false
                }
                completion(.failure(error))
            }
        }
    }
    
    private func parseRsyncOutput(_ output: String, totalSize: Int64) {
        let lines = output.components(separatedBy: .newlines)
        
        for line in lines {
            if line.contains("%") {
                let parts = line.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
                if parts.count >= 2, let percentString = parts.first(where: { $0.contains("%") }),
                   let percent = Double(percentString.replacingOccurrences(of: "%", with: "")) {
                    DispatchQueue.main.async {
                        self.progress.fileProgress = percent / 100.0
                        self.progress.transferredSize = Int64(Double(totalSize) * percent / 100.0)
                    }
                }
            }
            
            if line.hasPrefix("./") || (!line.isEmpty && !line.contains("sending") && !line.contains("building") && !line.contains("total") && !line.contains("speedup")) {
                let fileName = line.trimmingCharacters(in: .whitespaces)
                if !fileName.isEmpty {
                    DispatchQueue.main.async {
                        self.progress.currentFile = fileName
                    }
                }
            }
        }
    }
    
    func testConnection(config: ServerConfig, completion: @escaping (Bool, String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let output = try self.executeCommand("ssh", arguments: [
                    "-o", "StrictHostKeyChecking=no",
                    "-o", "ConnectTimeout=5",
                    "-p", "\(config.port)",
                    "\(config.username)@\(config.host)",
                    "echo 'Connection successful'"
                ])
                
                DispatchQueue.main.async {
                    completion(output.contains("Connection successful"), output)
                }
            } catch {
                DispatchQueue.main.async {
                    completion(false, error.localizedDescription)
                }
            }
        }
    }
}
