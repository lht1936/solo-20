import SwiftUI

struct ContentView: View {
    @StateObject private var dataManager = DataManager.shared
    @StateObject private var syncManager = SyncManager.shared
    
    @State private var selectedTab = 0
    @State private var host = ""
    @State private var port = "22"
    @State private var username = ""
    @State private var password = ""
    @State private var remotePath = ""
    @State private var localPath = ""
    @State private var isTestingConnection = false
    @State private var connectionMessage = ""
    @State private var showFilePicker = false
    
    var body: some View {
        NavigationSplitView {
            List(selection: $selectedTab) {
                Label("服务器配置", systemImage: "server.rack")
                    .tag(0)
                
                Label("文件同步", systemImage: "arrow.up.doc")
                    .tag(1)
                
                Label("历史记录", systemImage: "clock.arrow.circlepath")
                    .tag(2)
            }
            .listStyle(SidebarListStyle())
            .navigationTitle("CloudSync")
            .frame(minWidth: 200)
        } detail: {
            switch selectedTab {
            case 0:
                ServerConfigView(
                    host: $host,
                    port: $port,
                    username: $username,
                    password: $password,
                    remotePath: $remotePath
                )
            case 1:
                SyncView(
                    localPath: $localPath,
                    showFilePicker: $showFilePicker
                )
            case 2:
                HistoryView()
            default:
                ServerConfigView(
                    host: $host,
                    port: $port,
                    username: $username,
                    password: $password,
                    remotePath: $remotePath
                )
            }
        }
        .onAppear {
            if let config = dataManager.serverConfig {
                host = config.host
                port = String(config.port)
                username = config.username
                password = config.password
                remotePath = config.remotePath
            }
        }
    }
}

struct ServerConfigView: View {
    @Binding var host: String
    @Binding var port: String
    @Binding var username: String
    @Binding var password: String
    @Binding var remotePath: String
    
    @StateObject private var dataManager = DataManager.shared
    @StateObject private var syncManager = SyncManager.shared
    @State private var isTestingConnection = false
    @State private var connectionMessage = ""
    @State private var connectionSuccess = false
    
    var body: some View {
        Form {
            Section(header: Text("服务器连接信息").font(.headline)) {
                HStack {
                    Text("服务器地址:")
                        .frame(width: 100, alignment: .trailing)
                    TextField("例如: 192.168.1.100", text: $host)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                }
                
                HStack {
                    Text("端口:")
                        .frame(width: 100, alignment: .trailing)
                    TextField("22", text: $port)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .frame(width: 100)
                }
                
                HStack {
                    Text("用户名:")
                        .frame(width: 100, alignment: .trailing)
                    TextField("root", text: $username)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                }
                
                HStack {
                    Text("密码:")
                        .frame(width: 100, alignment: .trailing)
                    SecureField("密码", text: $password)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                }
                
                HStack {
                    Text("远程路径:")
                        .frame(width: 100, alignment: .trailing)
                    TextField("/var/www/html", text: $remotePath)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                }
            }
            
            Section {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundColor(.blue)
                    Text("使用密码认证需要先安装 sshpass：")
                    + Text("\nbrew install hudochenkov/sshpass/sshpass")
                        .foregroundColor(.secondary)
                        .font(.system(.callout, design: .monospaced))
                }
                .padding(.vertical, 8)
            }
            
            Section {
                HStack(spacing: 20) {
                    Button(action: testConnection) {
                        HStack {
                            if isTestingConnection {
                                ProgressView()
                                    .scaleEffect(0.8)
                            }
                            Text("测试连接")
                        }
                        .frame(width: 120)
                    }
                    .disabled(isTestingConnection || host.isEmpty || username.isEmpty)
                    
                    Button(action: saveConfig) {
                        Text("保存配置")
                            .frame(width: 120)
                    }
                    .disabled(host.isEmpty || username.isEmpty)
                }
                .padding(.vertical)
                
                if !connectionMessage.isEmpty {
                    Text(connectionMessage)
                        .foregroundColor(connectionSuccess ? .green : .red)
                        .font(.callout)
                }
            }
        }
        .padding(20)
        .navigationTitle("服务器配置")
    }
    
    private func testConnection() {
        guard let portInt = Int(port) else { return }
        
        isTestingConnection = true
        connectionMessage = ""
        
        let config = ServerConfig(
            host: host,
            port: portInt,
            username: username,
            password: password,
            remotePath: remotePath
        )
        
        syncManager.testConnection(config: config) { success, message in
            isTestingConnection = false
            connectionSuccess = success
            connectionMessage = success ? "连接成功！" : "连接失败: \(message)"
        }
    }
    
    private func saveConfig() {
        guard let portInt = Int(port) else { return }
        
        let config = ServerConfig(
            host: host,
            port: portInt,
            username: username,
            password: password,
            remotePath: remotePath
        )
        
        dataManager.saveConfig(config)
        connectionSuccess = true
        connectionMessage = "配置已保存"
    }
}

struct SyncView: View {
    @Binding var localPath: String
    @Binding var showFilePicker: Bool
    
    @StateObject private var dataManager = DataManager.shared
    @StateObject private var syncManager = SyncManager.shared
    @State private var isSyncing = false
    @State private var syncMessage = ""
    @State private var syncSuccess = false
    @State private var currentRecordId: UUID?
    
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("文件同步")
                .font(.title)
                .fontWeight(.bold)
            
            Form {
                Section(header: Text("选择本地文件或文件夹")) {
                    HStack {
                        TextField("选择文件或文件夹", text: $localPath)
                            .textFieldStyle(RoundedBorderTextFieldStyle())
                            .disabled(true)
                        
                        Button("选择...") {
                            showFilePicker = true
                        }
                    }
                    
                    if !localPath.isEmpty {
                        let sizeInfo = syncManager.calculateTotalSize(localPath: localPath)
                        HStack {
                            Text("文件数量: \(sizeInfo.fileCount)")
                            Spacer()
                            Text("总大小: \(formatFileSize(sizeInfo.size))")
                        }
                        .font(.callout)
                        .foregroundColor(.secondary)
                    }
                }
                
                if dataManager.serverConfig != nil {
                    Section {
                        Button(action: startSync) {
                            HStack {
                                if isSyncing || syncManager.progress.isSyncing {
                                    ProgressView()
                                        .scaleEffect(0.8)
                                }
                                Text("开始同步")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .disabled(isSyncing || localPath.isEmpty || syncManager.progress.isSyncing)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    }
                } else {
                    Text("请先在服务器配置中配置连接信息")
                        .foregroundColor(.orange)
                }
            }
            
            if syncManager.progress.isSyncing || isSyncing {
                VStack(alignment: .leading, spacing: 15) {
                    ProgressView(value: syncManager.progress.percentage) {
                        HStack {
                            Text(syncManager.progress.message)
                            Spacer()
                            Text("\(Int(syncManager.progress.percentage * 100))%")
                        }
                    }
                    .progressViewStyle(LinearProgressViewStyle())
                    
                    HStack {
                        Text("已传输: \(formatFileSize(syncManager.progress.transferredSize))")
                        Text("/")
                        Text("总计: \(formatFileSize(syncManager.progress.totalSize))")
                    }
                    .font(.callout)
                    .foregroundColor(.secondary)
                    
                    if !syncManager.progress.currentFile.isEmpty {
                        Text("当前文件: \(syncManager.progress.currentFile)")
                            .font(.callout)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .padding()
                .background(Color.gray.opacity(0.1))
                .cornerRadius(8)
            }
            
            if !syncMessage.isEmpty {
                Text(syncMessage)
                    .foregroundColor(syncSuccess ? .green : .red)
                    .padding()
                    .background(syncSuccess ? Color.green.opacity(0.1) : Color.red.opacity(0.1))
                    .cornerRadius(8)
            }
            
            Spacer()
        }
        .padding(20)
        .navigationTitle("文件同步")
        .fileImporter(
            isPresented: $showFilePicker,
            allowedContentTypes: [.item],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let files):
                if let file = files.first {
                    localPath = file.path
                }
            case .failure(let error):
                syncMessage = "选择文件失败: \(error.localizedDescription)"
                syncSuccess = false
            }
        }
    }
    
    private func startSync() {
        guard let config = dataManager.serverConfig else { return }
        
        isSyncing = true
        syncMessage = ""
        
        let recordId = UUID()
        currentRecordId = recordId
        
        syncManager.syncFile(config: config, localPath: localPath) { result in
            DispatchQueue.main.async {
                isSyncing = false
                
                switch result {
                case .success(let data):
                    let record = SyncRecord(
                        id: recordId,
                        date: Date(),
                        localPath: localPath,
                        remotePath: config.remotePath,
                        totalSize: data.totalSize,
                        fileCount: data.fileCount,
                        status: .success,
                        backupPath: data.backupPath
                    )
                    dataManager.addSyncRecord(record)
                    
                    syncSuccess = true
                    syncMessage = "同步成功！共 \(data.fileCount) 个文件，大小 \(formatFileSize(data.totalSize))"
                    
                case .failure(let error):
                    let sizeInfo = syncManager.calculateTotalSize(localPath: localPath)
                    let record = SyncRecord(
                        id: recordId,
                        date: Date(),
                        localPath: localPath,
                        remotePath: config.remotePath,
                        totalSize: sizeInfo.size,
                        fileCount: sizeInfo.fileCount,
                        status: .failed,
                        backupPath: nil
                    )
                    dataManager.addSyncRecord(record)
                    
                    syncSuccess = false
                    syncMessage = "同步失败: \(error.localizedDescription)"
                }
            }
        }
    }
    
    private func formatFileSize(_ size: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: size)
    }
}

struct HistoryView: View {
    @StateObject private var dataManager = DataManager.shared
    @StateObject private var syncManager = SyncManager.shared
    @State private var isRollingBack = false
    @State private var rollbackMessage = ""
    
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("同步历史记录")
                .font(.title)
                .fontWeight(.bold)
            
            if !rollbackMessage.isEmpty {
                Text(rollbackMessage)
                    .foregroundColor(.blue)
                    .padding()
                    .background(Color.blue.opacity(0.1))
                    .cornerRadius(8)
            }
            
            if dataManager.syncHistory.isEmpty {
                VStack(spacing: 20) {
                    Image(systemName: "clock")
                        .font(.system(size: 60))
                        .foregroundColor(.gray)
                    Text("暂无同步历史记录")
                        .font(.title2)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(dataManager.syncHistory) { record in
                    HistoryItemView(
                        record: record,
                        isRollingBack: $isRollingBack,
                        rollbackMessage: $rollbackMessage
                    )
                }
                .listStyle(PlainListStyle())
            }
        }
        .padding(20)
        .navigationTitle("历史记录")
    }
}

struct HistoryItemView: View {
    let record: SyncRecord
    @Binding var isRollingBack: Bool
    @Binding var rollbackMessage: String
    
    @StateObject private var dataManager = DataManager.shared
    @StateObject private var syncManager = SyncManager.shared
    @State private var isProcessing = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: statusIcon)
                    .foregroundColor(statusColor)
                
                Text(formatDate(record.date))
                    .font(.headline)
                
                Spacer()
                
                Text(record.status.rawValue)
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(statusColor.opacity(0.2))
                    .cornerRadius(4)
            }
            
            VStack(alignment: .leading, spacing: 4) {
                Text("本地: \(record.localPath)")
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                
                Text("远程: \(record.remotePath)")
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                
                HStack {
                    Text("\(record.fileCount) 个文件")
                    Text("•")
                    Text(formatFileSize(record.totalSize))
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }
            
            if record.status == .success, let backupPath = record.backupPath, let config = dataManager.serverConfig {
                HStack {
                    Spacer()
                    Button(action: { rollback(config: config, backupPath: backupPath, record: record) }) {
                        HStack {
                            if isProcessing {
                                ProgressView()
                                    .scaleEffect(0.7)
                            }
                            Text("回滚")
                        }
                    }
                    .disabled(isProcessing || isRollingBack)
                }
            }
        }
        .padding(.vertical, 8)
    }
    
    private var statusIcon: String {
        switch record.status {
        case .success: return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        case .rolledBack: return "arrow.uturn.backward.circle.fill"
        }
    }
    
    private var statusColor: Color {
        switch record.status {
        case .success: return .green
        case .failed: return .red
        case .rolledBack: return .orange
        }
    }
    
    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }
    
    private func formatFileSize(_ size: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: size)
    }
    
    private func rollback(config: ServerConfig, backupPath: String, record: SyncRecord) {
        isProcessing = true
        isRollingBack = true
        rollbackMessage = "正在回滚..."
        
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try syncManager.rollback(config: config, backupPath: backupPath, originalPath: record.remotePath)
                
                DispatchQueue.main.async {
                    var updatedRecord = record
                    updatedRecord.status = .rolledBack
                    dataManager.updateSyncRecord(updatedRecord)
                    
                    isProcessing = false
                    isRollingBack = false
                    rollbackMessage = "回滚成功！"
                    
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                        rollbackMessage = ""
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    isProcessing = false
                    isRollingBack = false
                    rollbackMessage = "回滚失败: \(error.localizedDescription)"
                }
            }
        }
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
    }
}
