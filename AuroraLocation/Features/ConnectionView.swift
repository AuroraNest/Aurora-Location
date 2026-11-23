import SwiftUI
import UIKit

struct ConnectionSheet: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var configuringProxy = false

    private var selectionLock: String? {
        if state.isSimulating { return "先在地图上点「恢复真实定位」, 再切换方式." }
        if state.needsCellularRecovery { return "先在地图上点「恢复蜂窝」, 再切换方式." }
        if state.isOutdoorPrepared { return "先完成或取消蜂窝定位, 再切换方式." }
        if state.isBusy || state.pairing.isBusy { return "当前操作完成后即可切换." }
        return nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("选择定位方式").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.body.weight(.semibold))
                                .frame(width: 44, height: 44)
                                .background(.quaternary, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("关闭定位方式")
                    }

                    Text(selectionLock ?? "选好后回地图, 点「开始模拟定位」.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    VStack(spacing: 8) {
                        modeRow(.local, icon: "location",
                                detail: "只修改定位, 无需小火箭或订阅")
                        modeRow(.existing, icon: "arrow.up.right.circle",
                                detail: "保持小火箭连接, 使用现有的 AuroraLocal 分流")
                        if IntegratedProxy.isAvailable {
                            modeRow(.integratedProxy, icon: "globe",
                                    detail: IntegratedProxy.hasConfiguration
                                    ? "开始定位时一并连接内置代理"
                                    : "先添加订阅, 再用内置代理定位")
                        }
                    }
                    .disabled(selectionLock != nil)

                    NavigationLink {
                        ConnectionDetailsView(state: state)
                    } label: {
                        HStack {
                            Text("连接设置与排查")
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(20)
            }
            .navigationDestination(isPresented: $configuringProxy) {
                ProxySubscriptionView(state: state) { use(.integratedProxy) }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .presentationDragIndicator(.visible)
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.height(440), .large])
        .presentationBackground(Color(uiColor: .systemBackground))
        .alert("连接未完成", isPresented: Binding(
            get: { state.errorMessage != nil },
            set: { if !$0 { state.errorMessage = nil } }
        )) {
            Button("好", role: .cancel) { state.errorMessage = nil }
        } message: {
            Text(state.errorMessage ?? "")
        }
    }

    private func modeRow(_ mode: ConnectionMode, icon: String, detail: String) -> some View {
        let selected = mode == state.connectionMode
        return Button {
            if mode == .integratedProxy && !IntegratedProxy.hasConfiguration {
                configuringProxy = true
            } else {
                use(mode)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.body.weight(.semibold))
                    .frame(width: 25)
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 4) {
                    Text(mode.title).font(.headline).foregroundStyle(.primary)
                    Text(detail).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.tint)
                }
            }
            .padding(12)
            .frame(minHeight: 64)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 13))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func use(_ mode: ConnectionMode) {
        guard selectionLock == nil else { return }
        state.connectionMode = mode
        dismiss()
    }
}

private struct ConnectionDetailsView: View {
    @ObservedObject var state: AppState
    @Environment(\.colorScheme) private var colorScheme

    private var canCheck: Bool {
        !state.isBusy && !state.isSimulating && !state.isOutdoorPrepared &&
        !state.needsCellularRecovery && !state.pairing.isBusy
    }

    var body: some View {
        List {
            Section("连接状态") {
                LabeledContent("定位方式", value: state.connectionMode.title)
                statusRow("开发者服务", icon: "link", status: developerResult, result: state.developerHandshake)
                Button("检测开发者服务", systemImage: "arrow.clockwise") {
                    Task { await state.checkConnection() }
                }
                .disabled(!canCheck || !state.pairing.hasPairing)
                if state.canCancelAuroraVPN {
                    Button("取消连接") { state.cancelAuroraVPNConnection() }
                }
            }
            if IntegratedProxy.isAvailable {
                Section("内置代理") {
                    if state.connectionMode == .integratedProxy || state.integratedProxyConnected {
                        statusRow("代理出口", icon: "globe", status: proxyResult, result: state.proxyInternetReachable)
                    }
                    NavigationLink("管理订阅") { ProxySubscriptionView(state: state) }
                    if state.connectionMode == .integratedProxy {
                        Button(state.integratedProxyConnected ? "检测代理出口" : "单独连接代理",
                               systemImage: "network") {
                            Task { await state.setIntegratedProxyConnected(true) }
                        }
                        .disabled(state.needsCellularRecovery ||
                                  !(canCheck || (state.isSimulating && state.integratedProxyConnected && !state.isBusy)))
                    }
                    if state.integratedProxyConnected {
                        Button("断开内置代理", systemImage: "shield.slash") {
                            Task { await state.setIntegratedProxyConnected(false) }
                        }
                        .disabled(!canCheck)
                    }
                }
            }
            Section {
                NavigationLink("高级与备用") { ConnectionAlternativesView(state: state) }
            }
        }
        .navigationTitle("连接设置与排查")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task {
            if IntegratedProxy.isAvailable { await state.refreshIntegratedProxyStatus() }
        }
    }

    private func statusRow(_ title: String, icon: String, status: String, result: Bool?) -> some View {
        let success = colorScheme == .dark ? Color(uiColor: .systemGreen) : Color(red: 0.06, green: 0.42, blue: 0.24)
        let warning = colorScheme == .dark ? Color(uiColor: .systemOrange) : Color(red: 0.64, green: 0.31, blue: 0.03)
        return LabeledContent {
            Text(status)
                .foregroundStyle(result == true ? success : (result == false ? warning : .secondary))
        } label: {
            Label(title, systemImage: icon)
        }
        .font(.subheadline)
        .frame(minHeight: 46)
        .accessibilityElement(children: .combine)
    }

    private var developerResult: String {
        if !state.pairing.hasPairing { return "待配对" }
        return state.developerHandshake.map { $0 ? "握手通过" : "连接未完成" } ?? "尚未检测"
    }

    private var proxyResult: String {
        if !state.integratedProxyConnected { return "未连接 VPN" }
        return state.proxyInternetReachable.map { $0 ? "检测可达" : "检测失败" } ?? "尚未检测"
    }

}

private struct ProxySubscriptionView: View {
    @ObservedObject var state: AppState
    @State private var input = ""
    @State private var synchronized = false
    var onSynchronized: (() -> Void)? = nil

    var body: some View {
        Form {
            Section {
                SecureField("HTTPS 订阅链接", text: $input)
                    .textContentType(.URL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if let host = IntegratedProxy.subscriptionDisplay {
                    LabeledContent("订阅主机", value: host)
                }
                Button(onSynchronized == nil ? "同步订阅" : "同步并使用", systemImage: "arrow.clockwise") {
                    Task {
                        synchronized = await state.refreshIntegratedSubscription(input)
                        if synchronized {
                            input = ""
                            onSynchronized?()
                        }
                    }
                }
                .disabled(state.isBusy || state.isSimulating || state.isOutdoorPrepared || state.pairing.isBusy ||
                          (input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                           IntegratedProxy.subscriptionDisplay == nil))
            } footer: {
                if synchronized { Text("已同步. 下次连接时应用新配置.") }
                else { Text("订阅使用 HTTPS Clash YAML. 已保存订阅时, 留空可再次同步.") }
            }
        }
        .navigationTitle("管理订阅")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}

private struct ConnectionAlternativesView: View {
    @ObservedObject var state: AppState
    @State private var feedback: String?

    var body: some View {
        List {
            Section("小火箭共存") {
                Text("导入本机 WireGuard 节点, 备注设为 AuroraLocal, 启用分流模块后重连小火箭.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("复制小火箭连接配置", systemImage: "doc.on.doc") {
                    do {
                        copy(try TunnelKeys.loadOrCreate().wireGuardConfiguration)
                    } catch {
                        feedback = "配置生成失败. 请解锁设备后重试."
                    }
                }
                Button("复制本机分流模块", systemImage: "doc.on.doc") {
                    copy("#!name=Aurora Local\n#!desc=Local developer connection only\n[Rule]\nIP-CIDR,10.7.0.1/32,AuroraLocal,no-resolve\n")
                }
                if let feedback { Text(feedback).font(.footnote).foregroundStyle(.secondary) }
            }
            Section("其他连接") {
                Button {
                    state.connectionMode = .auroraVPN
                } label: {
                    Label(ConnectionMode.auroraVPN.title,
                          systemImage: state.connectionMode == .auroraVPN ? "checkmark.circle.fill" : "circle")
                }
                .disabled(state.isBusy || state.isSimulating || state.isOutdoorPrepared || state.pairing.isBusy)
                NavigationLink("设置蜂窝助手") { CellularShortcutSetupView(state: state) }
                NavigationLink("IKEv2 连接实验") { PersonalVPNView(state: state) }
            }
        }
        .navigationTitle("高级与备用")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private func copy(_ value: String) {
        UIPasteboard.general.setItems([["public.utf8-plain-text": value]],
                                      options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
        feedback = "已复制到本机剪贴板, 2 分钟内有效."
    }
}
