import SwiftUI

/// 设置页：资料卡占位 + 私密说明 + 容器探针（保留）。
struct SettingsView: View {
    @State private var faceIDResult = "尚未测试。点下面按钮，应弹出系统面容验证。"
    @State private var fileResult = "尚未测试。点下面按钮，往 Documents 写一个测试文件。"
    @State private var faceIDRunning = false

    private var versionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "橘记 \(version)（\(build)）· M2 私密"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    profileCard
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
            .background(Color(.systemGroupedBackground))
            .navigationTitle("设置")
            .tabTitleDisplayMode()
        }
    }

    /// 私密说明：加密存储与丢失风险如实告知，备份 M3 到来。
    private var privateInfoCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("私密笔记", systemImage: "lock.fill")
                .font(.headline)
            Text("私密笔记加密存储在本机，面容解锁才能查看，切后台自动锁定。删除 App 或容器数据会一并丢失私密笔记，备份功能会在 M3 到来，在此之前重要账号请另有备份。复制的内容会留在剪贴板，用完请留意。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    /// 资料卡占位（照橘家形态，M3 接真实数据与可编辑）。
    private var profileCard: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color.orange.opacity(0.16))
                Image(systemName: "person.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(.orange)
            }
            .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text("小橘")
                    .font(.headline)
                Text("随手记点什么")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(16)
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
}
