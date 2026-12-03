import AppKit
import SwiftUI

// MARK: - 主窗口视图（经典 XCOM 布局：左收发、右控制、底状态栏）

struct ContentView: View {
    @ObservedObject var vm: SerialViewModel

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                leftWorkspace
                    .frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity)

                rightControlSidebar
                    .frame(minWidth: 248, idealWidth: 262, maxWidth: 290, maxHeight: .infinity)
            }

            Divider()
            statusBar
        }
        .frame(minWidth: 820, minHeight: 560)
    }

    // MARK: - 左侧：接收区 + 发送区

    private var leftWorkspace: some View {
        VSplitView {
            // 上半部分：接收区
            VStack(spacing: 0) {
                receiveToolbar
                Divider()
                SerialLogView(vm: vm)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(minHeight: 310, idealHeight: 390, maxHeight: .infinity)

            // 下半部分：发送区
            VStack(spacing: 0) {
                sendHeaderBar
                Divider()
                if vm.activeSendTab == .single {
                    singleSendPanel
                } else {
                    multiSendPanel
                }
            }
            .frame(minHeight: 165, idealHeight: 190, maxHeight: 320)
        }
    }

    private var receiveToolbar: some View {
        HStack(spacing: 10) {
            Label("数据接收区", systemImage: "text.alignleft")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(.primary)

            Spacer()

            Toggle(isOn: $vm.darkTerminal) {
                Text("深色")
                    .font(.system(size: 11.5))
            }
            .toggleStyle(.checkbox)
            .help("切换浅色 / 深色终端配色")

            Button(action: { vm.saveLogAsText() }) {
                Label("保存文本", systemImage: "square.and.arrow.down")
                    .font(.system(size: 11.5))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button(action: { vm.saveRawBinary() }) {
                Label("保存BIN", systemImage: "doc.zipper")
                    .font(.system(size: 11.5))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("保存原始接收字节流")

            Button(action: { vm.clearReceive() }) {
                Label("清空接收", systemImage: "trash")
                    .font(.system(size: 11.5))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(NSColor.controlBackgroundColor))
    }

    private var sendHeaderBar: some View {
        HStack(spacing: 10) {
            Picker("", selection: $vm.activeSendTab) {
                ForEach(SendTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 170)

            Spacer()

            if vm.activeSendTab == .single && !vm.sendHistory.isEmpty {
                Menu {
                    ForEach(vm.sendHistory, id: \.self) { item in
                        Button(item) {
                            vm.sendText = item
                        }
                    }
                    Divider()
                    Button("清空历史") {
                        vm.sendHistory.removeAll()
                    }
                } label: {
                    Label("发送历史", systemImage: "clock.arrow.circlepath")
                        .font(.system(size: 11.5))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            Toggle("发送新行", isOn: $vm.appendNewline)
                .toggleStyle(.checkbox)
                .font(.system(size: 11.5))
                .help("发送时在末尾自动追加回车换行（\\r\\n / \\n / \\r）")

            Picker("", selection: $vm.lineEnding) {
                ForEach(LineEnding.allCases) { le in
                    Text(le.rawValue).tag(le)
                }
            }
            .labelsHidden()
            .controlSize(.small)
            .frame(width: 66)
            .disabled(!vm.appendNewline)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color(NSColor.controlBackgroundColor))
    }

    private var singleSendPanel: some View {
        VStack(spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                TextEditor(text: $vm.sendText)
                    .font(.system(size: 12.5, design: .monospaced))
                    .padding(4)
                    .background(Color(NSColor.textBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5)
                            .stroke(Color(NSColor.separatorColor), lineWidth: 1)
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                VStack(spacing: 6) {
                    Button(action: { vm.sendCurrentText() }) {
                        VStack(spacing: 2) {
                            Image(systemName: "paperplane.fill")
                                .font(.system(size: 15))
                            Text("发送")
                                .font(.system(size: 13, weight: .semibold))
                            Text("⌘↩")
                                .font(.system(size: 10))
                                .opacity(0.8)
                        }
                        .frame(width: 82, height: 64)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!vm.isConnected)
                    .keyboardShortcut(.return, modifiers: .command)

                    Button("清除发送") {
                        vm.clearSend()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(width: 82)
                }
            }

            HStack(spacing: 12) {
                Toggle("16进制发送", isOn: $vm.hexSend)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
                    .help("按空格或逗号分隔输入十六进制字节，例如：AA 55 01 0D 0A")

                Divider().frame(height: 14)

                Toggle("定时发送", isOn: $vm.timedSendEnabled)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))

                HStack(spacing: 4) {
                    TextField("1000", text: $vm.timedSendIntervalText)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .frame(width: 66)
                        .multilineTextAlignment(.trailing)
                    Text("ms")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }

                Spacer()

                Text(vm.hexSend ? "示例：AA 55 01 0D 0A" : "提示：按 ⌘+Enter 快捷发送")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
        }
        .padding(8)
    }

    private var multiSendPanel: some View {
        VStack(spacing: 6) {
            ScrollView {
                VStack(spacing: 5) {
                    ForEach($vm.multiSendItems) { $item in
                        HStack(spacing: 6) {
                            Toggle("", isOn: $item.enabled)
                                .toggleStyle(.checkbox)
                                .labelsHidden()
                                .help("勾选后参与循环发送")

                            Text("#\(item.id)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.secondary)
                                .frame(width: 22, alignment: .trailing)

                            Toggle("HEX", isOn: $item.isHex)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 11))
                                .frame(width: 48, alignment: .leading)

                            TextField("输入指令内容...", text: $item.text)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                                .controlSize(.small)

                            Button("发送") {
                                vm.sendMultiItem(item)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(!vm.isConnected)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 6)
            }

            Divider()

            HStack(spacing: 10) {
                Toggle("循环发送已勾选项", isOn: $vm.multiLoopEnabled)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))

                Text("间隔")
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)

                TextField("1000", text: $vm.multiLoopIntervalText)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .frame(width: 64)
                    .multilineTextAlignment(.trailing)

                Text("ms")
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)

                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 6)
        }
    }

    // MARK: - 右侧：经典 XCOM 参数与控制栏

    private var rightControlSidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // 串口连接设置
                GroupBox {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            Text("串口选择")
                                .font(.system(size: 12, weight: .medium))
                            Spacer()
                            Toggle("含系统口", isOn: $vm.showSystemPorts)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 11))
                                .help("勾选后显示蓝牙与系统调试口；默认仅显示 USB 串口")
                        }

                        HStack(spacing: 6) {
                            Picker("", selection: $vm.selectedPortPath) {
                                if vm.ports.isEmpty {
                                    Text("未检测到 USB 串口").tag("")
                                } else {
                                    ForEach(vm.ports) { port in
                                        Text(port.displayLabel).tag(port.path)
                                    }
                                }
                            }
                            .labelsHidden()
                            .controlSize(.small)
                            .disabled(vm.isConnected)

                            Button(action: { vm.refreshPorts(autoSelectNewUSB: false) }) {
                                Image(systemName: "arrow.clockwise")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(vm.isConnected)
                            .help("刷新串口列表 (⌘R)")
                        }

                        // 打开 / 关闭串口大按钮（带状态灯）
                        Button(action: { vm.toggleConnection() }) {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(vm.isConnected ? Color.green : Color.red.opacity(0.85))
                                    .frame(width: 9, height: 9)
                                    .shadow(color: vm.isConnected ? .green.opacity(0.6) : .clear, radius: 3)
                                Text(vm.isConnected ? "关闭串口" : "打开串口")
                                    .font(.system(size: 13.5, weight: .semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(vm.isConnected ? .red : .accentColor)

                        Divider()

                        // 波特率（支持手输自定义 + 快捷下拉）
                        settingRow("波特率") {
                            HStack(spacing: 4) {
                                TextField("115200", text: $vm.baudRateText)
                                    .textFieldStyle(.roundedBorder)
                                    .controlSize(.small)
                                    .disabled(vm.isConnected)

                                Menu {
                                    ForEach(SerialViewModel.presetBaudRates, id: \.self) { rate in
                                        Button("\(rate)") {
                                            vm.baudRateText = "\(rate)"
                                        }
                                    }
                                } label: {
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 10, weight: .semibold))
                                }
                                .menuStyle(.borderedButton)
                                .menuIndicator(.hidden)
                                .controlSize(.small)
                                .frame(width: 26)
                                .disabled(vm.isConnected)
                            }
                        }

                        settingRow("停止位") {
                            Picker("", selection: $vm.stopBits) {
                                ForEach(SerialStopBits.allCases) { s in
                                    Text(s.displayName).tag(s)
                                }
                            }
                            .labelsHidden()
                            .controlSize(.small)
                            .disabled(vm.isConnected)
                        }

                        settingRow("数据位") {
                            Picker("", selection: $vm.dataBits) {
                                ForEach(SerialDataBits.allCases) { d in
                                    Text(d.displayName).tag(d)
                                }
                            }
                            .labelsHidden()
                            .controlSize(.small)
                            .disabled(vm.isConnected)
                        }

                        settingRow("校验位") {
                            Picker("", selection: $vm.parity) {
                                ForEach(SerialParity.allCases) { p in
                                    Text(p.rawValue).tag(p)
                                }
                            }
                            .labelsHidden()
                            .controlSize(.small)
                            .disabled(vm.isConnected)
                        }

                        settingRow("文本编码") {
                            Picker("", selection: $vm.encoding) {
                                ForEach(SerialEncoding.allCases) { enc in
                                    Text(enc.rawValue).tag(enc)
                                }
                            }
                            .labelsHidden()
                            .controlSize(.small)
                        }

                        Divider()

                        HStack(spacing: 12) {
                            Toggle("DTR", isOn: $vm.dtrEnabled)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 12))
                                .help("普通通信建议取消勾选，避免带自动下载电路的开发板处于复位状态")
                            Toggle("RTS", isOn: $vm.rtsEnabled)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 12))
                                .help("普通通信建议取消勾选，避免带自动下载电路的开发板进入下载模式")
                            Spacer()
                            Button("复位设备") {
                                vm.pulseResetDevice()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .disabled(!vm.isConnected)
                            .help("向 DTR 发送短暂脉冲复位单片机（适用于 CH340/CP210x 一键下载电路）")
                        }

                        Toggle("RTS/CTS 硬件流控", isOn: $vm.rtsCtsFlowControl)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 11.5))
                            .disabled(vm.isConnected)
                    }
                    .padding(.top, 4)
                } label: {
                    Label("串口参数", systemImage: "cable.connector")
                        .font(.system(size: 12, weight: .semibold))
                }

                // 接收显示设置
                GroupBox {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Toggle("16进制显示", isOn: $vm.hexDisplay)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 12))
                            Spacer()
                            Toggle("时间戳", isOn: $vm.showTimestamp)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 12))
                        }

                        HStack {
                            Toggle("显示发送", isOn: $vm.showSentData)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 12))
                            Spacer()
                            Toggle("自动滚屏", isOn: $vm.autoScroll)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 12))
                        }

                        Toggle("自动换行", isOn: $vm.wordWrap)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 12))
                    }
                    .padding(.top, 4)
                } label: {
                    Label("接收设置", systemImage: "eye")
                        .font(.system(size: 12, weight: .semibold))
                }

                // 串口使用提示
                GroupBox {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("• 支持 CH340 / CP210x / FTDI / CDC")
                        Text("• 常用默认参数：115200 8N1")
                        Text("• 按行回显协议请勾选「发送新行」")
                        Text("• 自动下载电路建议保持 DTR/RTS 关闭")
                    }
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 2)
                } label: {
                    Label("使用提示", systemImage: "cpu")
                        .font(.system(size: 11.5, weight: .semibold))
                }

                Spacer(minLength: 0)
            }
            .padding(10)
        }
        .background(Color(NSColor.windowBackgroundColor))
    }

    private func settingRow<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .frame(width: 52, alignment: .leading)
            content()
                .frame(maxWidth: .infinity)
        }
    }

    // MARK: - 底部状态栏（仿 XCOM 收发字节统计）

    private var statusBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Circle()
                    .fill(vm.isConnected ? Color.green : (vm.isStatusError ? Color.red : Color.gray))
                    .frame(width: 8, height: 8)
                Text(vm.statusMessage)
                    .font(.system(size: 11.5))
                    .foregroundColor(vm.isStatusError ? .red : .secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer()

            HStack(spacing: 10) {
                Text("RX: \(vm.rxBytes) 字节")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundColor(.primary)

                Divider().frame(height: 12)

                Text("TX: \(vm.txBytes) 字节")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundColor(.primary)

                Button("清零") {
                    vm.resetCounters()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(Color(NSColor.controlBackgroundColor))
    }
}

// MARK: - 应用入口与菜单栏

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct XCOMMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var vm = SerialViewModel()

    var body: some Scene {
        WindowGroup("XCOM-Mac · 串口调试助手") {
            ContentView(vm: vm)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    if vm.isConnected {
                        vm.disconnect(userInitiated: true)
                    }
                }
        }
        .defaultSize(width: 980, height: 650)
        .commands {
            CommandMenu("串口") {
                Button(vm.isConnected ? "关闭串口" : "打开串口") {
                    vm.toggleConnection()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Button("刷新串口列表") {
                    vm.refreshPorts(autoSelectNewUSB: false)
                }
                .keyboardShortcut("r", modifiers: .command)

                Divider()

                Button("清空接收区") {
                    vm.clearReceive()
                }
                .keyboardShortcut("k", modifiers: .command)

                Button("收发计数清零") {
                    vm.resetCounters()
                }
                .keyboardShortcut("0", modifiers: [.command, .shift])

                Divider()

                Button("保存接收文本...") {
                    vm.saveLogAsText()
                }
                .keyboardShortcut("s", modifiers: .command)
            }
        }
    }
}
