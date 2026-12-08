// SPDX-License-Identifier: GPL-3.0-only
// Behavioral adaptation: iDuanJu 8c7bea88f4dc6c8352c81f448fd6e86efa079bd5,
// STV/Views/SourcesView.swift, video enable/disable management only.
// Explicit bounded permission preview/import is original Readcc code. See ui-report/PROVENANCE.json.
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct SDSourceManagerView: View {
    @ObservedObject var store: SDStore
    @Environment(\.dismiss) private var dismiss
    @State private var removing: SDSource?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { SDImportView(store: store) } label: {
                        Label("导入片源", systemImage: "square.and.arrow.down").frame(minHeight: 44)
                    }.accessibilityIdentifier("shortDrama.import")
                } footer: {
                    Text("只接收视频片源。导入前会展示请求域名与媒体域名；新增片源导入后仍需手动启用。")
                }
                if store.sources.isEmpty {
                    SDStatusView(title: "暂无片源", message: "可从文件、文本或核心支持的订阅链接导入。", symbol: "server.rack")
                }
                ForEach(store.sources) { source in
                    Section {
                        Toggle(isOn: Binding(get: {
                            store.sources.first(where: { $0.id == source.id })?.enabled ?? false
                        }, set: { store.setEnabled(source.id, enabled: $0) })) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(source.name).font(.headline)
                                Text("\(source.kind.rawValue) · \(source.enabled ? "已启用" : "已停用")")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }.frame(minHeight: 44)
                        .accessibilityLabel("启用片源：\(source.name)")
                        DisclosureGroup("已批准的域名") {
                            SDDomainList(title: "请求域名", domains: source.httpDomains)
                            SDDomainList(title: "媒体域名", domains: source.mediaDomains)
                        }.frame(minHeight: 44)
                        Button(role: .destructive) { removing = source } label: {
                            Label("移除片源", systemImage: "trash").frame(minHeight: 44)
                        }.accessibilityLabel("移除片源：\(source.name)")
                    }
                }
            }
            .navigationTitle("片源管理")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.frame(minWidth: 44, minHeight: 44)
                }
            }
            .alert("移除片源？", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
                Button("取消", role: .cancel) { removing = nil }
                Button("移除", role: .destructive) {
                    if let removing { store.remove(removing.id) }
                    removing = nil
                }
            } message: {
                Text("将移除“\(removing?.name ?? "")”并撤销其权限，正在进行的解析与播放也会停止。")
            }
        }
    }
}

@MainActor
private struct SDDomainList: View {
    let title: String
    let domains: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            if domains.isEmpty { Text("无").foregroundStyle(.secondary) }
            ForEach(Array(domains.enumerated()), id: \.offset) { entry in
                Text(entry.element).font(.body.monospaced())
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(.vertical, 6)
    }
}

@MainActor
private struct SDImportView: View {
    @ObservedObject var store: SDStore
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var isURL = false
    @State private var picking = false
    @State private var preview: SDImportPreview?
    @State private var permissionApproved = false
    @State private var busy = false
    @State private var message: String?
    @State private var imported = false
    @State private var importWarning: String?
    @State private var task: Task<Void, Never>?
    @State private var generation = UUID()
    @State private var previewRevision: Int?
    private static let maxBytes = 1_048_576

    var body: some View {
        Form {
            if imported {
                Section {
                    Label("导入完成", systemImage: "checkmark.circle")
                    Text("新增片源保持停用；已有片源更新保留原开关。请返回片源管理核对后手动启用。")
                    if let importWarning { Text(importWarning).foregroundStyle(.secondary) }
                    Button("返回片源管理") { dismiss() }.frame(minHeight: 44)
                }
            } else {
                Section("输入片源") {
                    Toggle("输入订阅链接", isOn: $isURL).frame(minHeight: 44)
                    if isURL {
                        TextField("HTTPS 订阅地址", text: $input)
                            .keyboardType(.URL).textInputAutocapitalization(.never)
                            .autocorrectionDisabled().frame(minHeight: 44)
                            .accessibilityLabel("片源订阅链接")
                    } else {
                        TextEditor(text: $input).frame(minHeight: 160)
                            .font(.body.monospaced()).textInputAutocapitalization(.never)
                            .autocorrectionDisabled().accessibilityLabel("片源清单文本，最多一兆字节")
                    }
                    Button { picking = true } label: {
                        Label("选择片源文件", systemImage: "doc").frame(minHeight: 44)
                    }
                    Text("最多 1 MiB UTF-8 输入。点按验证可能下载链接或清单中明确指定的订阅与脚本；预览不执行插件、不批准片源运行权限，也不启用片源。")
                        .font(.footnote).foregroundStyle(.secondary)
                    if isURL, let host = URLComponents(string: input.trimmingCharacters(in: .whitespacesAndNewlines))?.host {
                        Text("将向以下订阅主机请求预览：\(host)").font(.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button(action: prepare) {
                        Label(isURL ? "下载订阅并预览权限" : "验证并预览权限", systemImage: "checkmark.shield").frame(minHeight: 44)
                    }.disabled(busy || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("shortDrama.import.preview")
                }.disabled(busy)
                if busy {
                    Section {
                        ProgressView("正在验证…")
                        Button("取消验证") { invalidate() }.frame(minHeight: 44)
                    }
                }
                if let message { Section { Text(message).foregroundStyle(.secondary) } }
                if let preview {
                    permissionSection(preview)
                }
            }
        }
        .navigationTitle("导入视频片源")
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json, .plainText, .data], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls): if let url = urls.first { readFile(url) }
            case .failure: message = "未读取文件。请重新选择可访问的 UTF-8 文本文件。"
            }
        }
        .onChange(of: input) { _, _ in invalidate() }
        .onChange(of: isURL) { _, _ in invalidate() }
        .onChange(of: store.authorizationRevision) { _, _ in
            if !imported { invalidate(); message = "片源权限已变化，请重新预览后确认。" }
        }
        .onDisappear { invalidate() }
        .accessibilityIdentifier("shortDrama.import.form")
    }

    private func permissionSection(_ candidate: SDImportPreview) -> some View {
        Section("权限预览：\(candidate.name)") {
            Text(candidate.summary).fixedSize(horizontal: false, vertical: true)
            SDDomainList(title: "允许请求的域名", domains: candidate.httpDomains)
            SDDomainList(title: "允许播放的媒体域名", domains: candidate.mediaDomains)
            Text("确认将保存上述片源及权限；新增片源不会自动启用，现有片源更新保留原开关。插件可能执行第三方代码，请只导入你信任且有权使用的内容。")
                .font(.footnote).foregroundStyle(.secondary)
            Toggle("我已核对并同意以上权限", isOn: $permissionApproved).frame(minHeight: 44)
                .accessibilityIdentifier("shortDrama.import.consent")
            Button("确认导入（新增源停用）", action: commit)
                .frame(minHeight: 44).disabled(!permissionApproved || busy)
                .accessibilityIdentifier("shortDrama.import.commit")
            Button("放弃此预览", role: .cancel) { invalidate() }.frame(minHeight: 44)
        }
    }

    private func invalidate() {
        generation = UUID(); task?.cancel(); task = nil
        preview = nil; previewRevision = nil; permissionApproved = false; busy = false; message = nil
    }

    private func prepare() {
        invalidate()
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf8.count <= Self.maxBytes else {
            message = "内容为空或超过 1 MiB，请缩小文件后重试。"; return
        }
        if isURL {
            guard let parts = URLComponents(string: text), parts.scheme?.lowercased() == "https",
                  parts.host?.isEmpty == false, parts.user == nil, parts.password == nil else {
                message = "请提供不含账号密码的 HTTPS 链接。"; return
            }
        }
        let token = generation, revision = store.authorizationRevision
        busy = true
        task = Task { @MainActor in
            do {
                let candidate = try await store.previewImport(text)
                try Task.checkCancellation()
                guard generation == token, store.authorizationRevision == revision else { return }
                preview = candidate; previewRevision = revision; busy = false; task = nil
            } catch {
                guard !Task.isCancelled, generation == token else { return }
                busy = false; task = nil
                message = "验证未通过。核心可能不支持此链接或格式；请改用有效的视频清单文本，或检查清单内容。"
            }
        }
    }

    private func commit() {
        guard permissionApproved, let preview, previewRevision == store.authorizationRevision, !busy else {
            invalidate(); message = "预览已失效，请重新验证。"; return
        }
        do {
            // Sole approved commit path. Never enable a source here. Defensive shutdown
            // protects the UI turn if a core implementation violates disabled-on-import;
            // the core must still make this atomic on disk (see ui-report/UI_HANDOFF.md).
            let enabledBefore = Set(store.sources.filter(\.enabled).map(\.id))
            try store.commitImport(preview)
            let unexpected = store.sources.filter { $0.enabled && !enabledBefore.contains($0.id) }
            for source in unexpected { store.setEnabled(source.id, enabled: false) }
            imported = true; self.preview = nil; permissionApproved = false
            if !unexpected.isEmpty {
                importWarning = "核心曾自动开启片源，界面已立即停用。此构建仍需修复核心的原子导入；请在重新打开应用后核对开关。"
            }
        } catch {
            invalidate(); message = "导入未完成或预览已失效，请重新验证后确认。"
        }
    }

    private func readFile(_ url: URL) {
        invalidate(); busy = true
        let token = generation, limit = Self.maxBytes
        task = Task { @MainActor in
            do {
                let worker = Task.detached(priority: .userInitiated) { try Self.readBoundedFile(url, limit: limit) }
                let text = try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
                try Task.checkCancellation()
                guard generation == token else { return }
                busy = false; task = nil; isURL = false; input = text
                // File selection never previews, commits or enables automatically.
            } catch {
                guard !Task.isCancelled, generation == token else { return }
                busy = false; task = nil; message = "文件无法读取、非 UTF-8 或超过 1 MiB。"
            }
        }
    }

    nonisolated private static func readBoundedFile(_ url: URL, limit: Int) throws -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, (values.fileSize ?? 0) <= limit else { throw CocoaError(.fileReadTooLarge) }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        while data.count <= limit {
            try Task.checkCancellation()
            guard let chunk = try handle.read(upToCount: min(65_536, limit + 1 - data.count)), !chunk.isEmpty else { break }
            data.append(chunk)
        }
        guard data.count <= limit, let text = String(data: data, encoding: .utf8), !text.isEmpty else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        return text
    }
}
