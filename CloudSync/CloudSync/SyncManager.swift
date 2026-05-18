import Foundation

class SyncManager: ObservableObject {
    static let shared = SyncManager()
    
    @Published var progress = SyncProgress()
    
    private init() {}
    
    private func executeCommandWithPassword(_ command: String, arguments: [String], password: String) throws -> String {
        let process = Process()
        let pipe = Pipe()
        let outPipe = Pipe()
        
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [command] + arguments
        process.standardInput = pipe
        process.standardOutput = outPipe
        process.standardError = outPipe
        
        try process.run()
        
        pipe.fileHandleForWriting.write((password + "\n").data(using: .utf8)!)
        pipe.fileHandleForWriting.closeFile()
        
        process.waitUntilExit()
        
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8) ?? ""
        
        if process.terminationStatus != 0 {
            throw NSError(domain: "SyncError", code: Int(process.terminationStatus), userInfo: [
                NSLocalizedDescriptionKey: output.isEmpty ? "Command failed with exit code \(process.terminationStatus)" : output
            ])
        }
        
        return output
    }
    
    private func executeSSHCommand(config: ServerConfig, command: String) throws -> String {
        let sshpassPath = "/opt/homebrew/bin/sshpass"
        
        if FileManager.default.fileExists(atPath: sshpassPath) {
            let process = Process()
            let pipe = Pipe()
            
            process.executableURL = URL(fileURLWithPath: sshpassPath)
            process.arguments = [
                "-p", config.password,
                "ssh",
                "-o", "StrictHostKeyChecking=no",
                "-o", "UserKnownHostsFile=/dev/null",
                "-p", "\(config.port)",
                "\(config.username)@\(config.host)",
                command
            ]
            process.standardOutput = pipe
            process.standardError = pipe
            
            try process.run()
            process.waitUntilExit()
            
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: data, encoding: .utf8) ?? ""
            
            if process.terminationStatus != 0 {
                throw NSError(domain: "SyncError", code: Int(process.terminationStatus), userInfo: [
                    NSLocalizedDescriptionKey: output.isEmpty ? "SSH command failed" : output
                ])
            }
            
            return output
        } else {
            throw NSError(domain: "SyncError", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "请先安装 sshpass: brew install hudochenkov/sshpass/sshpass"
            ])
        }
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
        
        _ = try executeSSHCommand(config: config, command: sshCommand)
        
        return backupPath
    }
    
    private func removeBackup(config: ServerConfig, backupPath: String) throws {
        let sshCommand = "rm -rf '\(backupPath)'"
        _ = try executeSSHCommand(config: config, command: sshCommand)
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
        _ = try executeSSHCommand(config: config, command: sshCommand)
        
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
                
                let sshpassPath = "/opt/homebrew/bin/sshpass"
                
                guard FileManager.default.fileExists(atPath: sshpassPath) else {
                    throw NSError(domain: "SyncError", code: -1, userInfo: [
                        NSLocalizedDescriptionKey: "请先安装 sshpass: brew install hudochenkov/sshpass/sshpass"
                    ])
                }
                
                let isDirectory = (try? URL(fileURLWithPath: localPath).resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                
                let rsyncArgs: [String]
                if isDirectory {
                    rsyncArgs = [
                        "-p", config.password,
                        "rsync",
                        "-avz",
                        "--progress",
                        "-e", "ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -p \(config.port)",
                        "\(localPath)/",
                        "\(config.username)@\(config.host):\(config.remotePath)/"
                    ]
                } else {
                    rsyncArgs = [
                        "-p", config.password,
                        "rsync",
                        "-avz",
                        "--progress",
                        "-e", "ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -p \(config.port)",
                        localPath,
                        "\(config.username)@\(config.host):\(config.remotePath)/"
                    ]
                }
                
                let process = Process()
                process.executableURL = URL(fileURLWithPath: sshpassPath)
                process.arguments = rsyncArgs
                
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
                    let errorData = pipe.fileHandleForReading.readDataToEndOfFile()
                    let errorOutput = String(data: errorData, encoding: .utf8) ?? "未知错误"
                    throw NSError(domain: "SyncError", code: Int(process.terminationStatus), userInfo: [
                        NSLocalizedDescriptionKey: "同步失败: \(errorOutput)"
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
                let sshpassPath = "/opt/homebrew/bin/sshpass"
                
                guard FileManager.default.fileExists(atPath: sshpassPath) else {
                    DispatchQueue.main.async {
                        completion(false, "请先安装 sshpass: brew install hudochenkov/sshpass/sshpass")
                    }
                    return
                }
                
                let output = try self.executeSSHCommand(config: config, command: "echo 'Connection successful'")
                
                DispatchQueue.main.async {
                    completion(output.contains("Connection successful"), "连接成功！")
                }
            } catch {
                DispatchQueue.main.async {
                    completion(false, error.localizedDescription)
                }
            }
        }
    }
}
