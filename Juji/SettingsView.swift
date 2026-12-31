import SwiftUI
import PhotosUI

/// 设置页（M3）：资料卡（可编辑）+ 四项数据卡 + 统计入口 + 外观 +
/// 导出 Markdown + 数据备份/恢复 + 私密说明 + 容器探针（保留）。
struct SettingsView: View {
    @EnvironmentObject private var store: NoteStore

    @AppStorage("profile.name") private var profileName = "小橘"
    @AppStorage("profile.signature") private var profileSignature = "随手记点什么"
    @AppStorage("app.appearance") private var appearance = "system"

    @State private var faceIDResult = "尚未测试。点下面按钮，应弹出系统面容验证。"
    @State private var fileResult = "尚未测试。点下面按钮，往 Documents 写一个测试文件。"
    @State private var faceIDRunning = false

    @State private var avatarImage: UIImage?
    @State private var avatarPickerItem: PhotosPickerItem?
    @State private var showProfileEdit = false
    @State private var draftName = ""
    @State private var draftSignature = ""

    @State private var totalWordText = "计算中"
    @State private var shareFile: ShareFileItem?
    @State private var showBackupOptions = false
    @State private var showRestoreOptions = false
    @State private var showScanList = false
    @State private var scanCandidates: [BackupCandidate] = []
    @State private var pendingRestoreURL: URL?
    /// 扫描列表 sheet 关闭后再转成 pendingRestoreURL 弹确认，
    /// 避免 sheet 关闭动画中 alert 被吞（选中无反应假象）。
    @State private var stagedRestoreURL: URL?
    @State private var resultMessage: String?

    private var versionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "橘记 \(version)（\(build)）· M4 打磨"
    }

    private var wordFingerprint: String {
        let latest = store.notes.map { $0.updatedAt.timeIntervalSince1970 }.max() ?? 0
        return "\(store.visibleNoteCount)-\(latest)"
    }

    private var lastBackupText: String {
        let t = UserDefaults.standard.double(forKey: "backup.lastAt")
        guard t > 0 else { return "还没有备份过，建议现在备一份" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 HH:mm"
        return "上次备份 \(f.string(from: Date(timeIntervalSince1970: t)))"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // 顶部对齐笔记页胶囊行高度：外层 padding 16 + 本占位 22
                    // + VStack 间距 16 = 54，与胶囊行等高，切 tab 不上下窜
                    Color.clear.frame(height: 22).accessibilityHidden(true)
                    profileCard
                    dataCards
                    statsEntry
                    appearanceCard
                    exportCard
                    backupCard
                    storageCard
                    privateInfoCard
                    probeCard(
                        title: "面容探针",
                        subtitle: "测 LiveContainer 容器内 Face ID 能不能正常弹出",
                        buttonTitle: faceIDRunning ? "验证中…" : "测试面容解锁",
                        result: faceIDResult
                    ) {
                        guard !faceIDRunning else { return }
                        faceIDRunning = true
                        faceIDResult = "等待系统验证…"
                        Probes.runFaceIDProbe { result in
                            faceIDResult = result
                            faceIDRunning = false
                        }
                    }
                    probeCard(
                        title: "文件探针",
                        subtitle: "测文件 App 里能不能看到橘记的 Documents",
                        buttonTitle: "写入测试文件",
                        result: fileResult
                    ) {
                        fileResult = Probes.runFileProbe()
                    }
                    Text(versionText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                }
                .padding(16)
            }
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("设置")
            .tabTitleDisplayMode()
            .onAppear { loadAvatar() }
            .task(id: wordFingerprint) {
                let bodies = store.notes.filter { !$0.isEmptyContent }.map { $0.body }
                let total = await Task.detached(priority: .userInitiated) {
                    bodies.reduce(0) { $0 + $1.filter { !$0.isWhitespace }.count }
                }.value
                totalWordText = "\(total)"
            }
            .onChange(of: avatarPickerItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data),
                       let jpeg = image.jpegData(compressionQuality: 0.85) {
                        let url = store.documentsURL.appendingPathComponent("avatar.jpg")
                        try? jpeg.write(to: url, options: [.atomic])
                        avatarImage = UIImage(data: jpeg)
                    }
                }
            }
            .sheet(item: $shareFile) { item in
                ShareSheet(items: [item.url])
            }
            .alert("编辑资料", isPresented: $showProfileEdit) {
                TextField("昵称", text: $draftName)
                TextField("签名", text: $draftSignature)
                Button("取消", role: .cancel) {}
                Button("保存") {
                    let name = draftName.trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty { profileName = name }
                    profileSignature = draftSignature.trimmingCharacters(in: .whitespaces)
                }
            }
            .confirmationDialog("数据备份", isPresented: $showBackupOptions,
                                titleVisibility: .visible) {
                Button("备份（含私密密文）") { makeBackup(includesPrivate: true) }
                Button("备份（不含私密）") { makeBackup(includesPrivate: false) }
                Button("取消", role: .cancel) {}
            } message: {
                Text("含私密的备份只打包加密文件，密钥不进备份：备份丢了也打不开私密，但换机后私密可能解不开。")
            }
            .confirmationDialog("从备份恢复", isPresented: $showRestoreOptions,
                                titleVisibility: .visible) {
                // 扫描路绕开系统选择器、容器内最稳，排第一并标推荐
                Button("扫描已放入的备份（推荐）") {
                    scanCandidates = store.scanBackupZips()
                    showScanList = true
                }
                Button("选择备份文件") {
                    // 原生模态呈现 picker（不再塞 SwiftUI sheet）；
                    // 回调已等 picker 关闭后才触发，确认/错误弹窗必达
                    BackupPickerPresenter.present(
                        onPick: { url in pendingRestoreURL = url },
                        onFail: { message in resultMessage = message })
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("推荐先用扫描：把备份 zip 通过文件 App 复制到 LiveContainer 的橘记 Documents 文件夹，再扫描点选恢复。容器内用系统选择器选文件可能点「打开」无反应。")
            }
            .sheet(isPresented: $showScanList, onDismiss: {
                if let staged = stagedRestoreURL {
                    stagedRestoreURL = nil
                    pendingRestoreURL = staged
                }
            }) {
                scanListSheet
            }
            .alert("从备份恢复？", isPresented: Binding(
                get: { pendingRestoreURL != nil },
                set: { if !$0 { pendingRestoreURL = nil } })) {
                Button("取消", role: .cancel) { pendingRestoreURL = nil }
                Button("覆盖恢复", role: .destructive) {
                    if let url = pendingRestoreURL { performRestore(url) }
                    pendingRestoreURL = nil
                }
            } message: {
                Text("恢复会用备份覆盖现在的普通笔记、图片和统计。校验不过不会动现有数据；备份不含私密时，现有私密会保留。")
            }
            .alert("提示", isPresented: Binding(
                get: { resultMessage != nil },
                set: { if !$0 { resultMessage = nil } })) {
                Button("知道了", role: .cancel) { resultMessage = nil }
            } message: {
                Text(resultMessage ?? "")
            }
        }
    }

    // MARK: - 资料卡 / 数据卡

    private var profileCard: some View {
        HStack(spacing: 14) {
            PhotosPicker(selection: $avatarPickerItem, matching: .images) {
                Group {
                    if let avatarImage {
                        Image(uiImage: avatarImage).resizable().scaledToFill()
                    } else {
                        ZStack {
                            Circle().fill(Color.orange.opacity(0.16))
                            Image(systemName: "person.fill")
                                .font(.system(size: 26))
                                .foregroundStyle(.orange)
                        }
                    }
                }
                .frame(width: 56, height: 56)
                .clipShape(Circle())
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(profileName).font(.headline)
                Text(profileSignature.isEmpty ? "随手记点什么" : profileSignature)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                draftName = profileName
                draftSignature = profileSignature
                showProfileEdit = true
            } label: {
                Image(systemName: "pencil")
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel("编辑资料")
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var dataCards: some View {
        NavigationLink {
            StatsView()
        } label: {
            HStack(spacing: 12) {
                dataCard(title: "笔记数", value: "\(store.visibleNoteCount)")
                dataCard(title: "总字数", value: totalWordText)
                dataCard(title: "记录天数", value: "\(store.recordDayCount)")
                dataCard(title: "待办完成", value: "\(store.doneTodoTotal)")
            }
        }
        .buttonStyle(.plain)
    }

    private func dataCard(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.headline)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var statsEntry: some View {
        NavigationLink {
            StatsView()
        } label: {
            rowLabel(icon: "chart.bar.fill", title: "记录统计",
                     subtitle: "日/周/月/年/全部 · 分享图")
        }
        .buttonStyle(.plain)
    }

    // MARK: - 外观 / 导出 / 备份

    private var appearanceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("外观", systemImage: "circle.lefthalf.filled").font(.headline)
            Picker("外观", selection: $appearance) {
                Text("浅灰").tag("light")
                Text("深色").tag("dark")
                Text("跟随系统").tag("system")
            }
            .pickerStyle(.segmented)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var exportCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("导出", systemImage: "square.and.arrow.up").font(.headline)
            Text("全部普通笔记导出为 zip（每篇一个 Markdown + 图片文件夹），默认不含私密。单篇导出在笔记长按菜单里。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button {
                if let url = store.exportAllMarkdownZip(scope: .normal) {
                    shareFile = ShareFileItem(url: url)
                } else {
                    resultMessage = "导出失败，请重试。"
                }
            } label: {
                Text("导出全部笔记（Markdown）")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.blue)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
            }
            .glassCapsule(interactive: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var backupCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("数据备份", systemImage: "externaldrive.fill").font(.headline)
            Text("\(lastBackupText)。删除 App 或容器数据会丢全部笔记，备份文件请存到文件 App 或发给自己保管。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button {
                    showBackupOptions = true
                } label: {
                    Text("备份数据")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.blue)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                }
                .glassCapsule(interactive: true)
                Button {
                    showRestoreOptions = true
                } label: {
                    Text("从备份恢复")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                }
                .glassCapsule(interactive: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func rowLabel(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(.blue)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(.primary)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: - 存储占用 / 清理（M4）

    @State private var storageText = "计算中"
    private var storageCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("存储", systemImage: "internaldrive.fill").font(.headline)
            Text("橘记数据占用 \(storageText)（含图片与私密密文）。清理只删不属于任何笔记的孤儿图片；私密未解锁时不清理，避免误删私密图片。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button {
                resultMessage = store.cleanupOrphanImages()
                refreshStorage()
            } label: {
                Text("清理孤儿图片")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.blue)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
            }
            .glassCapsule(interactive: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .onAppear { refreshStorage() }
    }

    private func refreshStorage() {
        let url = store.documentsURL
        Task.detached(priority: .utility) {
            let bytes = NoteStore.directorySize(url)
            let text = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            await MainActor.run { storageText = text }
        }
    }

    // MARK: - 私密说明 / 探针

    private var privateInfoCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("私密笔记", systemImage: "lock.fill")
                .font(.headline)
            Text("私密笔记加密存储在本机，面容解锁才能查看，切后台自动锁定。备份可选含私密密文（密钥不进备份，换机可能打不开）；导出 Markdown 默认不含私密。复制的内容会留在剪贴板，用完请留意。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func probeCard(
        title: String,
        subtitle: String,
        buttonTitle: String,
        result: String,
        action: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Button(action: action) {
                Text(buttonTitle)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.blue)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
            }
            .glassCapsule(interactive: true)
            Text(result)
                .font(.footnote.monospaced())
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: - 扫描已放入的备份（b 路）

    private var scanListSheet: some View {
        NavigationStack {
            Group {
                if scanCandidates.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "tray")
                            .font(.system(size: 36, weight: .light))
                            .foregroundStyle(.secondary)
                        Text("还没找到备份文件")
                            .font(.headline)
                        Text("把备份 zip 通过文件 App 复制到 LiveContainer 的橘记 Documents 文件夹，或用分享菜单发给橘记，然后回到这里重新扫描。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(scanCandidates) { candidate in
                        Button {
                            // 先关 sheet，onDismiss 里再弹覆盖确认
                            stagedRestoreURL = candidate.url
                            showScanList = false
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(candidate.name)
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                Text(candidateDetail(candidate))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("已放入的备份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showScanList = false }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("重新扫描") { scanCandidates = store.scanBackupZips() }
                }
            }
        }
    }

    private func candidateDetail(_ candidate: BackupCandidate) -> String {
        let size = ByteCountFormatter.string(fromByteCount: candidate.size, countStyle: .file)
        guard let modified = candidate.modified else { return size }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return "\(size) · \(f.string(from: modified))"
    }

    // MARK: - 动作

    private func loadAvatar() {
        let url = store.documentsURL.appendingPathComponent("avatar.jpg")
        avatarImage = UIImage(contentsOfFile: url.path)
    }

    private func makeBackup(includesPrivate: Bool) {
        // 从 confirmationDialog 里触发：等弹窗关闭后再弹分享/提示，
        // 避免呈现时序冲突被吞（点了没反应假象）
        let url = store.makeBackup(includesPrivate: includesPrivate)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            if let url {
                shareFile = ShareFileItem(url: url)
            } else {
                resultMessage = "备份失败，请重试。"
            }
        }
    }

    private func performRestore(_ url: URL) {
        // 从覆盖确认 alert 里触发：结果提示延迟到 alert 关闭后，
        // 保证恢复成功/失败必有可见反馈
        let message: String
        do {
            message = try store.restoreBackup(from: url)
            loadAvatar()
        } catch {
            message = "恢复失败：\(error.localizedDescription)"
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            resultMessage = message
        }
    }
}
