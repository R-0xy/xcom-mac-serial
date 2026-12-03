import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 日志片段模型

enum LogSegmentKind {
    case rx
    case tx
    case system
    case error
    case timestamp
}

struct LogSegment {
    let text: String
    let kind: LogSegmentKind
}

// MARK: - 发送区选项卡

enum SendTab: String, CaseIterable, Identifiable {
    case single = "单条发送"
    case multi = "多条发送"
    var id: String { rawValue }
}

// MARK: - 多条快捷发送项

struct MultiSendItem: Identifiable, Equatable {
    let id: Int
    var enabled: Bool
    var isHex: Bool
    var text: String
}

// MARK: - 串口助手主视图模型

@MainActor
final class SerialViewModel: ObservableObject {
    // 串口列表与连接状态
    @Published var ports: [SerialPortInfo] = []
    @Published var selectedPortPath: String = ""
    @Published var showSystemPorts: Bool = false {
        didSet { refreshPorts(autoSelectNewUSB: false) }
    }
    @Published var isConnected: Bool = false

    // 串口配置（默认 115200 8N1，DTR/RTS 均关闭，适配常见 STM32/ESP32 开发板）
    @Published var baudRateText: String = "115200"
    @Published var dataBits: SerialDataBits = .eight
    @Published var stopBits: SerialStopBits = .one
    @Published var parity: SerialParity = .none
    @Published var rtsCtsFlowControl: Bool = false
    @Published var dtrEnabled: Bool = false {
        didSet {
            if isConnected {
                serialPort.setModemLines(dtr: dtrEnabled, rts: rtsEnabled)
            }
        }
    }
    @Published var rtsEnabled: Bool = false {
        didSet {
            if isConnected {
                serialPort.setModemLines(dtr: dtrEnabled, rts: rtsEnabled)
            }
        }
    }

    // 接收设置
    @Published var encoding: SerialEncoding = .utf8
    @Published var hexDisplay: Bool = false
    @Published var showTimestamp: Bool = true
    @Published var autoScroll: Bool = true
    @Published var showSentData: Bool = true
    @Published var wordWrap: Bool = true
    @Published var darkTerminal: Bool = false

    // 发送设置
    @Published var activeSendTab: SendTab = .single
    @Published var sendText: String = "Hello UART!"
    @Published var appendNewline: Bool = true
    @Published var lineEnding: LineEnding = .crlf
    @Published var hexSend: Bool = false
    @Published var timedSendEnabled: Bool = false {
        didSet { updateTimedSendTimer() }
    }
    @Published var timedSendIntervalText: String = "1000" {
        didSet {
            if timedSendEnabled {
                updateTimedSendTimer()
            }
        }
    }
    @Published var sendHistory: [String] = []

    // 多条发送
    @Published var multiSendItems: [MultiSendItem] = [
        MultiSendItem(id: 1, enabled: true,  isHex: false, text: "Hello UART!"),
        MultiSendItem(id: 2, enabled: true,  isHex: false, text: "AT"),
        MultiSendItem(id: 3, enabled: false, isHex: false, text: "AT+GMR"),
        MultiSendItem(id: 4, enabled: false, isHex: false, text: "LED_ON"),
        MultiSendItem(id: 5, enabled: false, isHex: false, text: "LED_OFF"),
        MultiSendItem(id: 6, enabled: false, isHex: false, text: "你好，串口通信测试"),
        MultiSendItem(id: 7, enabled: false, isHex: true,  text: "AA 55 01 02 0D 0A"),
        MultiSendItem(id: 8, enabled: false, isHex: false, text: "status")
    ]
    @Published var multiLoopEnabled: Bool = false {
        didSet { updateMultiLoopTimer() }
    }
    @Published var multiLoopIntervalText: String = "1000" {
        didSet {
            if multiLoopEnabled {
                updateMultiLoopTimer()
            }
        }
    }

    // 统计与状态提示
    @Published var rxBytes: UInt64 = 0
    @Published var txBytes: UInt64 = 0
    @Published var statusMessage: String = "未连接 — 请插入 USB 转串口设备并选择端口"
    @Published var isStatusError: Bool = false

    // 日志事件桥接（直接驱动 NSTextView，避免 SwiftUI 文本大流量重绘卡顿）
    var onAppendLog: (([LogSegment]) -> Void)?
    var onClearLog: (() -> Void)?
    var getFullLogText: (() -> String)?

    // 常用波特率
    static let presetBaudRates: [Int] = [
        1200, 2400, 4800, 9600, 19200, 38400, 57600, 115200, 230400, 460800, 921600
    ]

    // 内部状态
    private let serialPort = POSIXSerialPort()
    private let decoder = StreamTextDecoder()
    private let rxLock = NSLock()
    private var pendingRXChunks: [Data] = []
    private var rxFlushScheduled = false
    private var rawReceivedData = Data()
    private let maxRawBytes = 10 * 1024 * 1024

    private var atLineStart: Bool = true
    private var knownUSBPortPaths = Set<String>()
    private var portWatchTimer: Timer?
    private var timedSendTimer: Timer?
    private var multiLoopTimer: Timer?
    private var multiLoopCursor: Int = 0

    private lazy var timestampFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss.SSS"
        return df
    }()

    init() {
        setupSerialCallbacks()
        refreshPorts(autoSelectNewUSB: true)
        startPortWatcher()
    }

    deinit {
        portWatchTimer?.invalidate()
        timedSendTimer?.invalidate()
        multiLoopTimer?.invalidate()
        serialPort.close()
    }

    // MARK: - 串口枚举与热插拔监控

    private func startPortWatcher() {
        portWatchTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshPorts(autoSelectNewUSB: true)
            }
        }
    }

    func refreshPorts(autoSelectNewUSB: Bool = false) {
        let includeSys = showSystemPorts
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let allDiscovered = SerialPortDiscovery.listPorts(includeSystemPorts: true)
            let filtered = includeSys ? allDiscovered : allDiscovered.filter { $0.isUSB }
            let currentUSBPaths = Set(allDiscovered.filter { $0.isUSB }.map { $0.path })

            DispatchQueue.main.async {
                guard let self else { return }
                let newlyPluggedUSB = currentUSBPaths.subtracting(self.knownUSBPortPaths)
                self.knownUSBPortPaths = currentUSBPaths
                self.ports = filtered

                if autoSelectNewUSB, !self.isConnected, let firstNew = newlyPluggedUSB.sorted().first {
                    self.selectedPortPath = firstNew
                    let shortName = (firstNew as NSString).lastPathComponent
                    self.setStatus("检测到新 USB 串口：\(shortName)，可直接点击“打开串口”", isError: false)
                    return
                }

                // 如果当前未选中或原选中端口已消失，自动选第一个可用端口
                if self.selectedPortPath.isEmpty || !filtered.contains(where: { $0.path == self.selectedPortPath }) {
                    if !self.isConnected {
                        self.selectedPortPath = filtered.first?.path ?? ""
                    }
                }
            }
        }
    }

    // MARK: - 打开 / 关闭串口

    func toggleConnection() {
        if isConnected {
            disconnect(userInitiated: true)
        } else {
            connect()
        }
    }

    func connect() {
        guard !selectedPortPath.isEmpty else {
            setStatus("未找到可用串口：请先插入 USB 转串口设备并点击刷新", isError: true)
            return
        }

        let trimmedBaud = baudRateText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let baud = Int(trimmedBaud), baud >= 300, baud <= 4_000_000 else {
            setStatus("波特率无效：请输入 300 ~ 4000000 之间的整数（常用 115200）", isError: true)
            return
        }

        let config = SerialConfig(
            baudRate: baud,
            dataBits: dataBits,
            stopBits: stopBits,
            parity: parity,
            rtsCtsFlowControl: rtsCtsFlowControl,
            dtr: dtrEnabled,
            rts: rtsEnabled
        )

        do {
            decoder.reset()
            try serialPort.open(path: selectedPortPath, config: config)
            isConnected = true
            let shortName = (selectedPortPath as NSString).lastPathComponent
            setStatus("已连接 \(shortName) · \(config.summary) · \(encoding.rawValue)", isError: false)
            appendSystemLine("已打开串口 \(selectedPortPath)（\(config.summary)）")
            if timedSendEnabled {
                updateTimedSendTimer()
            }
            if multiLoopEnabled {
                updateMultiLoopTimer()
            }
        } catch {
            isConnected = false
            setStatus(error.localizedDescription, isError: true)
            appendSystemLine("打开串口失败：\(error.localizedDescription)", isError: true)
        }
    }

    func disconnect(userInitiated: Bool, reason: String? = nil) {
        timedSendTimer?.invalidate()
        timedSendTimer = nil
        multiLoopTimer?.invalidate()
        multiLoopTimer = nil

        if !userInitiated {
            timedSendEnabled = false
            multiLoopEnabled = false
        }

        serialPort.close()
        isConnected = false
        decoder.reset()

        if let reason {
            setStatus(reason, isError: true)
            appendSystemLine(reason, isError: true)
        } else {
            setStatus("串口已关闭", isError: false)
            appendSystemLine("串口已关闭")
        }
    }

    /// 发送短暂 DTR 复位脉冲（适用于带自动下载/复位电路的 STM32/ESP32 开发板）
    func pulseResetDevice() {
        guard isConnected else {
            setStatus("请先打开串口再执行复位", isError: true)
            return
        }
        serialPort.setModemLines(dtr: true, rts: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self, self.isConnected else { return }
            self.serialPort.setModemLines(dtr: self.dtrEnabled, rts: self.rtsEnabled)
            self.appendSystemLine("已发送 DTR 复位脉冲")
        }
    }

    // MARK: - 发送数据

    func sendCurrentText() {
        sendPayload(text: sendText, isHex: hexSend, recordHistory: true)
    }

    func sendMultiItem(_ item: MultiSendItem) {
        sendPayload(text: item.text, isHex: item.isHex, recordHistory: false)
    }

    func sendPayload(text: String, isHex: Bool, recordHistory: Bool) {
        guard isConnected else {
            setStatus("发送失败：请先打开串口", isError: true)
            return
        }

        do {
            let data = try SerialCodec.encodeSendText(
                text,
                hexMode: isHex,
                encoding: encoding,
                appendNewline: appendNewline,
                lineEnding: lineEnding
            )
            guard !data.isEmpty else {
                setStatus("发送内容为空", isError: true)
                return
            }

            let written = try serialPort.write(data)
            txBytes += UInt64(written)
            isStatusError = false

            if recordHistory {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    sendHistory.removeAll { $0 == trimmed }
                    sendHistory.insert(trimmed, at: 0)
                    if sendHistory.count > 20 {
                        sendHistory.removeLast(sendHistory.count - 20)
                    }
                }
            }

            if showSentData {
                appendTXLog(data: data, originalText: text, isHex: isHex)
            }
        } catch {
            setStatus(error.localizedDescription, isError: true)
            if timedSendEnabled {
                timedSendEnabled = false
            }
        }
    }

    // MARK: - 定时发送与多条循环发送

    private func updateTimedSendTimer() {
        timedSendTimer?.invalidate()
        timedSendTimer = nil
        guard timedSendEnabled else { return }

        guard isConnected else {
            setStatus("请先打开串口再启用定时发送", isError: true)
            timedSendEnabled = false
            return
        }

        let ms = max(20, Int(timedSendIntervalText.trimmingCharacters(in: .whitespaces)) ?? 1000)
        timedSendTimer = Timer.scheduledTimer(withTimeInterval: Double(ms) / 1000.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.sendCurrentText()
            }
        }
    }

    private func updateMultiLoopTimer() {
        multiLoopTimer?.invalidate()
        multiLoopTimer = nil
        guard multiLoopEnabled else { return }

        guard isConnected else {
            setStatus("请先打开串口再启用循环发送", isError: true)
            multiLoopEnabled = false
            return
        }

        let enabledItems = multiSendItems.filter { $0.enabled && !$0.text.isEmpty }
        guard !enabledItems.isEmpty else {
            setStatus("请先勾选至少一条非空的预设指令", isError: true)
            multiLoopEnabled = false
            return
        }

        let ms = max(50, Int(multiLoopIntervalText.trimmingCharacters(in: .whitespaces)) ?? 1000)
        multiLoopCursor = 0
        multiLoopTimer = Timer.scheduledTimer(withTimeInterval: Double(ms) / 1000.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let items = self.multiSendItems.filter { $0.enabled && !$0.text.isEmpty }
                guard !items.isEmpty else {
                    self.multiLoopEnabled = false
                    return
                }
                let item = items[self.multiLoopCursor % items.count]
                self.multiLoopCursor += 1
                self.sendMultiItem(item)
            }
        }
    }

    // MARK: - 接收回调与批量渲染

    private func setupSerialCallbacks() {
        serialPort.onReceive = { [weak self] chunk in
            guard let self else { return }
            self.rxLock.lock()
            self.pendingRXChunks.append(chunk)
            let shouldSchedule = !self.rxFlushScheduled
            self.rxFlushScheduled = true
            self.rxLock.unlock()

            if shouldSchedule {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
                    self?.flushPendingRX()
                }
            }
        }

        serialPort.onDisconnect = { [weak self] reason in
            DispatchQueue.main.async {
                self?.disconnect(userInitiated: false, reason: reason)
                self?.refreshPorts(autoSelectNewUSB: false)
            }
        }
    }

    private func flushPendingRX() {
        rxLock.lock()
        let chunks = pendingRXChunks
        pendingRXChunks.removeAll(keepingCapacity: true)
        rxFlushScheduled = false
        rxLock.unlock()

        guard !chunks.isEmpty else { return }

        var merged = Data()
        let total = chunks.reduce(0) { $0 + $1.count }
        merged.reserveCapacity(total)
        for c in chunks {
            merged.append(c)
        }

        rxBytes += UInt64(merged.count)
        appendRawRXData(merged)

        let segments = formatRXSegments(merged)
        if !segments.isEmpty {
            onAppendLog?(segments)
        }
    }

    private func appendRawRXData(_ data: Data) {
        rawReceivedData.append(data)
        if rawReceivedData.count > maxRawBytes {
            rawReceivedData.removeFirst(rawReceivedData.count - maxRawBytes)
        }
    }

    private func formatRXSegments(_ data: Data) -> [LogSegment] {
        var segments: [LogSegment] = []
        let ts = nowTimestamp()

        if hexDisplay {
            let hexStr = SerialCodec.formatHex(data)
            if showTimestamp {
                if !atLineStart {
                    segments.append(LogSegment(text: "\n", kind: .rx))
                }
                segments.append(LogSegment(text: "[\(ts)] ", kind: .timestamp))
                segments.append(LogSegment(text: hexStr + "\n", kind: .rx))
                atLineStart = true
            } else {
                segments.append(LogSegment(text: hexStr, kind: .rx))
                atLineStart = false
            }
            return segments
        }

        // 文本显示模式：统一去掉 \r，保留 \n，防止 NSTextView 出现异常空行
        let decoded = decoder.decode(data, encoding: encoding)
        guard !decoded.isEmpty else { return [] }
        let normalized = decoded.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        if !showTimestamp {
            segments.append(LogSegment(text: normalized, kind: .rx))
            atLineStart = normalized.hasSuffix("\n")
            return segments
        }

        var currentLine = ""
        for ch in normalized {
            if atLineStart {
                if !currentLine.isEmpty {
                    segments.append(LogSegment(text: currentLine, kind: .rx))
                    currentLine = ""
                }
                segments.append(LogSegment(text: "[\(ts)] ", kind: .timestamp))
                atLineStart = false
            }
            currentLine.append(ch)
            if ch == "\n" {
                segments.append(LogSegment(text: currentLine, kind: .rx))
                currentLine = ""
                atLineStart = true
            }
        }
        if !currentLine.isEmpty {
            segments.append(LogSegment(text: currentLine, kind: .rx))
        }
        return segments
    }

    private func appendTXLog(data: Data, originalText: String, isHex: Bool) {
        var segments: [LogSegment] = []
        if !atLineStart {
            segments.append(LogSegment(text: "\n", kind: .rx))
        }
        if showTimestamp {
            segments.append(LogSegment(text: "[\(nowTimestamp())] ", kind: .timestamp))
        }
        let body: String
        if hexDisplay || isHex {
            body = SerialCodec.formatHex(data).trimmingCharacters(in: .whitespaces)
        } else {
            body = originalText
        }
        segments.append(LogSegment(text: "TX → \(body)\n", kind: .tx))
        atLineStart = true
        onAppendLog?(segments)
    }

    private func appendSystemLine(_ text: String, isError: Bool = false) {
        var segments: [LogSegment] = []
        if !atLineStart {
            segments.append(LogSegment(text: "\n", kind: .rx))
        }
        segments.append(LogSegment(text: "[\(nowTimestamp())] ", kind: .timestamp))
        segments.append(LogSegment(text: "● \(text)\n", kind: isError ? .error : .system))
        atLineStart = true
        onAppendLog?(segments)
    }

    // MARK: - 清理与导出

    func clearReceive() {
        rawReceivedData.removeAll(keepingCapacity: true)
        decoder.reset()
        atLineStart = true
        onClearLog?()
    }

    func clearSend() {
        sendText = ""
    }

    func resetCounters() {
        rxBytes = 0
        txBytes = 0
    }

    func saveLogAsText() {
        let content = getFullLogText?() ?? ""
        let panel = NSSavePanel()
        panel.title = "保存串口接收文本"
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "XCOM_\(fileDateStamp()).txt"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try content.write(to: url, atomically: true, encoding: .utf8)
                setStatus("已保存文本日志到 \(url.lastPathComponent)", isError: false)
            } catch {
                setStatus("保存失败：\(error.localizedDescription)", isError: true)
            }
        }
    }

    func saveRawBinary() {
        let panel = NSSavePanel()
        panel.title = "保存原始接收字节"
        panel.allowedContentTypes = [.data]
        panel.nameFieldStringValue = "XCOM_raw_\(fileDateStamp()).bin"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try rawReceivedData.write(to: url, options: .atomic)
                setStatus("已保存 \(rawReceivedData.count) 字节原始数据到 \(url.lastPathComponent)", isError: false)
            } catch {
                setStatus("保存失败：\(error.localizedDescription)", isError: true)
            }
        }
    }

    private func nowTimestamp() -> String {
        timestampFormatter.string(from: Date())
    }

    private func fileDateStamp() -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd_HHmmss"
        return df.string(from: Date())
    }

    private func setStatus(_ msg: String, isError: Bool) {
        statusMessage = msg
        isStatusError = isError
    }
}
