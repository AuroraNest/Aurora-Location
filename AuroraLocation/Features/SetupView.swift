import SwiftUI
import UIKit

struct SetupView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var state: AppState
    @ObservedObject private var pairing: PairingService
    @ObservedObject private var monitor: LocationMonitor
    @State private var copied = false
    @State private var showingConnection = false
    @AppStorage(DiagnosticLog.enabledKey) private var detailedDiagnostics = DiagnosticLog.defaultEnabled

    init(state: AppState) {
        _state = ObservedObject(wrappedValue: state)
        _pairing = ObservedObject(wrappedValue: state.pairing)
        _monitor = ObservedObject(wrappedValue: state.locationMonitor)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button("连接与代理", systemImage: "network") { showingConnection = true }
                    NavigationLink("设置蜂窝助手") { CellularShortcutSetupView(state: state) }
                    Button("恢复真实定位", systemImage: "location.slash") {
                        Task { await state.execute(.clear) }
                    }
                    .disabled(state.isBusy || state.needsCellularRecovery || pairing.isBusy)
                }
                Section("连接状态") {
                    LabeledContent("最近操作", value: state.lastOperation)
                    LabeledContent("配对", value: pairing.status)
                    LabeledContent("Wi-Fi", value: state.wifiAvailable ? "接口有地址" : "未检测到地址")
                    LabeledContent("开发者隧道", value: state.tunnelStatus)
                    LabeledContent("开发者服务", value: state.developerStatus)
                    LabeledContent("本机中继", value: state.relayStatus)
                    Button("重新检测", systemImage: "arrow.clockwise") {
                        pairing.refresh()
                        Task { await state.checkConnection() }
                    }
                    .disabled(pairing.isBusy || state.isBusy)
                    if state.canCancelAuroraVPN {
                        Button("取消 Aurora VPN 连接", role: .cancel) { state.cancelAuroraVPNConnection() }
                    }
                }

                Section("后台位置监测") {
                    Text(monitor.status)
                    Button("启用监测 / 申请始终定位", systemImage: "location") { monitor.enable() }
                    Button("打开系统权限设置", systemImage: "gear") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    if monitor.isEnabled {
                        Button("关闭监测", role: .destructive) { monitor.disable() }
                    }
                    Text("接收系统位置更新并显示目标偏差, 不保存或上传观测位置. 模拟定位结束后停止, 会增加耗电并显示定位指示. 强制退出或系统终止后不能继续保持.")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                Section {
                    if pairing.hasPairing {
                        Label("已保存本机配对凭据", systemImage: "checkmark.shield")
                        Text("配对凭据只保存在本机. PIN 不会写入日志.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("需要完成一次设备配对, 才能建立开发者连接.")
                    }

                    if let pin = pairing.pin {
                        LabeledContent("6 位 PIN", value: pin)
                            .font(.title3.monospacedDigit())
                            .accessibilityLabel("配对 PIN 为 \(pin)")
                    }

                    if pairing.isBusy {
                        Button("取消配对", systemImage: "xmark.circle", role: .cancel) {
                            pairing.cancel()
                        }
                    } else {
                        Button(pairing.hasPairing ? "重新配对" : "开始配对", systemImage: "link") {
                            pairing.start()
                        }
                        .disabled(state.isBusy || state.isSimulating)
                    }
                } header: {
                    Text("设备配对")
                } footer: {
                    Text("配对最多等待 3 分钟. App 进入后台后可用时间有限, 请保持 Aurora Location 打开.")
                }

                Section("配对步骤") {
                    step(1, "点 '开始配对', 保持 Aurora Location 打开.")
                    step(2, "打开系统 设置 > 隐私与安全 > 开发者模式, 在「其他设备」中查找 Aurora Location.")
                    step(3, "选择 Aurora Location, 输入设备锁屏密码.")
                    step(4, "在系统提示中输入这里显示的 6 位 PIN, 然后返回 App.")
                    Text("请连接 Wi-Fi 并允许本地网络和通知权限. 配对完成后返回 App, 点「重新检测」验证开发者连接.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("诊断") {
                    Toggle("记录详细诊断", isOn: $detailedDiagnostics)
                    ShareLink("导出诊断报告", item: state.diagnostics)
                    Text("默认关闭. 排障时手动开启, 结束后关闭以停止记录. 已有记录会保留, 可导出或清空. 诊断内容不包含 PIN 或配对凭据.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button(copied ? "已复制" : "复制脱敏诊断", systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = state.diagnostics
                        copied = true
                    }
                    Button("清空诊断记录", role: .destructive) {
                        DiagnosticLog.clear()
                        copied = false
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("设置")
            .sheet(isPresented: $showingConnection) { ConnectionSheet(state: state) }
            .alert("发生错误", isPresented: Binding(
                get: { !showingConnection && state.errorMessage != nil },
                set: { if !$0 { state.errorMessage = nil } }
            )) {
                Button("好", role: .cancel) { state.errorMessage = nil }
            } message: {
                Text(state.errorMessage ?? "")
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.caption.weight(.semibold))
                .frame(width: 22, height: 22)
                .background(.tint, in: Circle())
                .foregroundStyle(.white)
            Text(text)
        }
        .accessibilityElement(children: .combine)
    }
}
