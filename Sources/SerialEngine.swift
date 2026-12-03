import Foundation
import IOKit
import IOKit.serial

// MARK: - 串口参数定义

enum SerialParity: String, CaseIterable, Identifiable {
    case none = "None"
    case odd = "Odd"
    case even = "Even"

    var id: String { rawValue }
    var shortCode: String {
        switch self {
        case .none: return "N"
        case .odd: return "O"
        case .even: return "E"
        }
    }
}

enum SerialStopBits: Int, CaseIterable, Identifiable {
    case one = 1
    case two = 2

    var id: Int { rawValue }
    var displayName: String { "\(rawValue)" }
}

enum SerialDataBits: Int, CaseIterable, Identifiable {
    case eight = 8
    case seven = 7
    case six = 6
    case five = 5

    var id: Int { rawValue }
    var displayName: String { "\(rawValue)" }
}

enum SerialEncoding: String, CaseIterable, Identifiable {
    case utf8 = "UTF-8"
    case gbk = "GBK"
    case ascii = "ASCII"

    var id: String { rawValue }

    var nsEncoding: String.Encoding {
        switch self {
        case .utf8:
            return .utf8
        case .ascii:
            return .ascii
        case .gbk:
            let cfEnc = CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            let nsEnc = CFStringConvertEncodingToNSStringEncoding(cfEnc)
            return String.Encoding(rawValue: nsEnc)
        }
    }
}

enum LineEnding: String, CaseIterable, Identifiable {
    case crlf = "\\r\\n"
    case lf = "\\n"
    case cr = "\\r"

    var id: String { rawValue }

    var bytes: Data {
        switch self {
        case .crlf: return Data([0x0D, 0x0A])
        case .lf: return Data([0x0A])
        case .cr: return Data([0x0D])
        }
    }
}

struct SerialConfig: Equatable {
    var baudRate: Int = 115200
    var dataBits: SerialDataBits = .eight
    var stopBits: SerialStopBits = .one
    var parity: SerialParity = .none
    var rtsCtsFlowControl: Bool = false
    var dtr: Bool = false
    var rts: Bool = false

    var summary: String {
        "\(baudRate) \(dataBits.rawValue)\(parity.shortCode)\(stopBits.rawValue)"
    }
}

// MARK: - 串口设备信息

struct SerialPortInfo: Identifiable, Hashable {
    let path: String
    let name: String
    let descriptionText: String
    let isUSB: Bool

    var id: String { path }

    var displayLabel: String {
        if descriptionText.isEmpty {
            return name
        }
        return "\(name) (\(descriptionText))"
    }
}

enum SerialPortDiscovery {
    /// 通过 IOKit 枚举所有串口，并补充 USB 产品名信息，USB 串口排在最前
    static func listPorts(includeSystemPorts: Bool = true) -> [SerialPortInfo] {
        var ioKitDescriptions: [String: String] = [:]
        var ioKitUSBFlags: [String: Bool] = [:]

        if let matching = IOServiceMatching(kIOSerialBSDServiceValue) as NSMutableDictionary? {
            matching[kIOSerialBSDTypeKey] = kIOSerialBSDAllTypes
            var iterator: io_iterator_t = 0
            if IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS {
                defer { IOObjectRelease(iterator) }
                while case let service = IOIteratorNext(iterator), service != 0 {
                    defer { IOObjectRelease(service) }
                    if let calloutRef = IORegistryEntryCreateCFProperty(
                        service,
                        kIOCalloutDeviceKey as CFString,
                        kCFAllocatorDefault,
                        0
                    )?.takeRetainedValue() as? String {
                        let (desc, isUSB) = inspectParentUSBInfo(for: service, calloutPath: calloutRef)
                        ioKitDescriptions[calloutRef] = desc
                        ioKitUSBFlags[calloutRef] = isUSB
                    }
                }
            }
        }

        // 同时扫描 /dev/cu.* 以兼容所有驱动
        let fm = FileManager.default
        let devItems = (try? fm.contentsOfDirectory(atPath: "/dev")) ?? []
        var allPaths = Set<String>(ioKitDescriptions.keys)
        for item in devItems where item.hasPrefix("cu.") {
            allPaths.insert("/dev/\(item)")
        }

        var ports: [SerialPortInfo] = []
        for path in allPaths {
            let shortName = (path as NSString).lastPathComponent
            let lower = shortName.lowercased()
            let guessedUSB =
                lower.contains("usbserial") ||
                lower.contains("wchusbserial") ||
                lower.contains("usbmodem") ||
                lower.contains("slab_usbtouart") ||
                lower.contains("ch34") ||
                lower.contains("ftdi") ||
                lower.contains("pl2303")
            let isUSB = ioKitUSBFlags[path] ?? guessedUSB
            let desc = ioKitDescriptions[path] ?? (isUSB ? "USB 串口" : classifySystemPort(shortName))

            if !includeSystemPorts && !isUSB {
                continue
            }

            ports.append(SerialPortInfo(
                path: path,
                name: shortName,
                descriptionText: desc,
                isUSB: isUSB
            ))
        }

        ports.sort { a, b in
            if a.isUSB != b.isUSB {
                return a.isUSB && !b.isUSB
            }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        return ports
    }

    private static func classifySystemPort(_ name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("bluetooth") { return "蓝牙" }
        if lower.contains("debug-console") { return "系统调试" }
        return ""
    }

    private static func inspectParentUSBInfo(for service: io_object_t, calloutPath: String) -> (String, Bool) {
        var current = service
        IOObjectRetain(current)
        var productName = ""
        var vendorName = ""
        var foundUSB = false

        for _ in 0..<12 {
            if productName.isEmpty,
               let prop = IORegistryEntryCreateCFProperty(current, "USB Product Name" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String {
                productName = prop.trimmingCharacters(in: .whitespacesAndNewlines)
                foundUSB = true
            }
            if productName.isEmpty,
               let prop = IORegistryEntryCreateCFProperty(current, "Product Name" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String {
                productName = prop.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if vendorName.isEmpty,
               let prop = IORegistryEntryCreateCFProperty(current, "USB Vendor Name" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String {
                vendorName = prop.trimmingCharacters(in: .whitespacesAndNewlines)
                foundUSB = true
            }
            if let vid = IORegistryEntryCreateCFProperty(current, "idVendor" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int {
                foundUSB = true
                if productName.isEmpty {
                    switch vid {
                    case 0x1A86: productName = "CH340/WCH"
                    case 0x10C4: productName = "CP210x"
                    case 0x0403: productName = "FTDI"
                    case 0x067B: productName = "PL2303"
                    case 0x0483: productName = "STMicroelectronics"
                    default: break
                    }
                }
            }
            var parent: io_object_t = 0
            let kr = IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent)
            IOObjectRelease(current)
            if kr != KERN_SUCCESS || parent == 0 {
                break
            }
            current = parent
        }

        if foundUSB {
            if !productName.isEmpty {
                return (productName, true)
            }
            if !vendorName.isEmpty {
                return (vendorName, true)
            }
            return ("USB 串口", true)
        }
        return (classifySystemPort((calloutPath as NSString).lastPathComponent), false)
    }
}

// MARK: - 十六进制与文本编解码工具

enum SerialCodecError: LocalizedError {
    case invalidHexString(String)
    case emptyHexString
    case encodeFailed(SerialEncoding)

    var errorDescription: String? {
        switch self {
        case .invalidHexString(let token):
            return "无效的 16 进制内容：\"\(token)\"（请输入 0-9 / A-F，如 AA 55 0D 0A）"
        case .emptyHexString:
            return "发送区为空或不包含有效的 16 进制字节"
        case .encodeFailed(let enc):
            return "无法按 \(enc.rawValue) 编码当前发送内容"
        }
    }
}

enum SerialCodec {
    /// 解析 16 进制字符串（支持空格/逗号/换行分隔、0x 前缀、连续偶数位如 AA55）
    static func parseHex(_ input: String) throws -> Data {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw SerialCodecError.emptyHexString
        }

        let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;"))
        let rawTokens = trimmed.components(separatedBy: separators).filter { !$0.isEmpty }
        var bytes: [UInt8] = []

        for raw in rawTokens {
            var token = raw
            if token.hasPrefix("0x") || token.hasPrefix("0X") {
                token = String(token.dropFirst(2))
            }
            guard !token.isEmpty else {
                throw SerialCodecError.invalidHexString(raw)
            }
            if token.count <= 2 {
                guard let val = UInt8(token, radix: 16) else {
                    throw SerialCodecError.invalidHexString(raw)
                }
                bytes.append(val)
            } else {
                // 连续十六进制字符串，如 AA550D0A
                guard token.count % 2 == 0 else {
                    throw SerialCodecError.invalidHexString(raw)
                }
                var idx = token.startIndex
                while idx < token.endIndex {
                    let next = token.index(idx, offsetBy: 2)
                    let pair = String(token[idx..<next])
                    guard let val = UInt8(pair, radix: 16) else {
                        throw SerialCodecError.invalidHexString(raw)
                    }
                    bytes.append(val)
                    idx = next
                }
            }
        }

        guard !bytes.isEmpty else {
            throw SerialCodecError.emptyHexString
        }
        return Data(bytes)
    }

    /// 格式化字节流为大写十六进制，如 "48 65 6C 6C 6F "
    static func formatHex(_ data: Data) -> String {
        guard !data.isEmpty else { return "" }
        let hexChars: [UInt8] = Array("0123456789ABCDEF".utf8)
        var out: [UInt8] = []
        out.reserveCapacity(data.count * 3)
        for byte in data {
            out.append(hexChars[Int(byte >> 4)])
            out.append(hexChars[Int(byte & 0x0F)])
            out.append(0x20) // ' '
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// 将发送区文本转换为待发送字节
    static func encodeSendText(
        _ text: String,
        hexMode: Bool,
        encoding: SerialEncoding,
        appendNewline: Bool,
        lineEnding: LineEnding
    ) throws -> Data {
        if hexMode {
            var data = try parseHex(text)
            if appendNewline {
                data.append(lineEnding.bytes)
            }
            return data
        } else {
            // 将 UI 文本中的 \n 规范化（如果不追加新行，原样发送用户输入的文本）
            guard var data = text.data(using: encoding.nsEncoding) else {
                throw SerialCodecError.encodeFailed(encoding)
            }
            if appendNewline {
                data.append(lineEnding.bytes)
            }
            return data
        }
    }
}

/// 面向串口流式接收的增量文本解码器，防止多字节 UTF-8 / GBK 中文跨包被拆成乱码
final class StreamTextDecoder {
    private var pending = Data()

    func reset() {
        pending.removeAll(keepingCapacity: true)
    }

    func decode(_ chunk: Data, encoding: SerialEncoding) -> String {
        guard !chunk.isEmpty else { return "" }
        switch encoding {
        case .ascii:
            pending.removeAll(keepingCapacity: true)
            return chunk.map { byte -> String in
                if byte == 0x09 || byte == 0x0A || byte == 0x0D || (byte >= 0x20 && byte <= 0x7E) {
                    return String(UnicodeScalar(byte))
                }
                return "."
            }.joined()

        case .utf8:
            var buf = pending
            buf.append(chunk)
            pending.removeAll(keepingCapacity: true)

            let trailing = incompleteUTF8TrailingCount(buf)
            if trailing > 0 && trailing <= buf.count {
                pending = buf.suffix(trailing)
                buf.removeLast(trailing)
            }
            guard !buf.isEmpty else { return "" }
            return String(decoding: buf, as: UTF8.self)

        case .gbk:
            var buf = pending
            buf.append(chunk)
            pending.removeAll(keepingCapacity: true)

            // 简单处理末尾孤立的 GBK 双字节首字节（0x81..0xFE）
            let trailing = incompleteGBKTrailingCount(buf)
            if trailing > 0 && trailing <= buf.count {
                pending = buf.suffix(trailing)
                buf.removeLast(trailing)
            }
            guard !buf.isEmpty else { return "" }
            if let str = String(data: buf, encoding: encoding.nsEncoding) {
                return str
            }
            // 若混合了非法字节，逐段容错解码
            return fallbackDecodeGBK(buf, nsEncoding: encoding.nsEncoding)
        }
    }

    private func incompleteUTF8TrailingCount(_ data: Data) -> Int {
        let count = data.count
        guard count > 0 else { return 0 }
        let bytes = [UInt8](data)
        // 检查末尾最多 3 个字节是否属于未结束的多字节序列
        let checkLimit = min(3, count)
        for back in 1...checkLimit {
            let idx = count - back
            let b = bytes[idx]
            if b < 0x80 {
                return 0 // ASCII 完整
            }
            if (b & 0xC0) != 0x80 {
                // 找到多字节起始字节
                let expectedLen: Int
                if (b & 0xE0) == 0xC0 { expectedLen = 2 }
                else if (b & 0xF0) == 0xE0 { expectedLen = 3 }
                else if (b & 0xF8) == 0xF0 { expectedLen = 4 }
                else { return 0 }
                return back < expectedLen ? back : 0
            }
        }
        return 0
    }

    private func incompleteGBKTrailingCount(_ data: Data) -> Int {
        let bytes = [UInt8](data)
        var i = 0
        while i < bytes.count {
            let b = bytes[i]
            if b < 0x80 {
                i += 1
            } else if b >= 0x81 && b <= 0xFE {
                if i + 1 < bytes.count {
                    i += 2
                } else {
                    return 1 // 末尾半个汉字
                }
            } else {
                i += 1
            }
        }
        return 0
    }

    private func fallbackDecodeGBK(_ data: Data, nsEncoding: String.Encoding) -> String {
        let bytes = [UInt8](data)
        var result = ""
        var i = 0
        while i < bytes.count {
            let b = bytes[i]
            if b < 0x80 {
                result.append(Character(UnicodeScalar(b)))
                i += 1
            } else if i + 1 < bytes.count,
                      let ch = String(data: Data([b, bytes[i + 1]]), encoding: nsEncoding) {
                result.append(ch)
                i += 2
            } else {
                result.append("\u{FFFD}")
                i += 1
            }
        }
        return result
    }
}

// MARK: - POSIX 串口通信引擎

enum SerialPortError: LocalizedError {
    case openFailed(path: String, code: Int32)
    case configFailed(step: String, code: Int32)
    case notOpen
    case writeFailed(code: Int32)

    var errorDescription: String? {
        switch self {
        case .openFailed(let path, let code):
            let msg = String(cString: strerror(code))
            if code == EBUSY {
                return "串口 \(path) 正被其他程序占用（请先关闭占用它的终端或串口工具）"
            }
            if code == ENOENT {
                return "找不到串口 \(path)（请检查 USB_UART 是否已插好）"
            }
            return "打开串口失败（\(msg)）"
        case .configFailed(let step, let code):
            return "配置串口参数失败 [\(step)]：\(String(cString: strerror(code)))"
        case .notOpen:
            return "串口尚未打开"
        case .writeFailed(let code):
            return "发送失败：\(String(cString: strerror(code)))"
        }
    }
}

final class POSIXSerialPort {
    private let lock = NSLock()
    private var fd: Int32 = -1
    private var wakeReadFD: Int32 = -1
    private var wakeWriteFD: Int32 = -1
    private var readThread: Thread?
    private var stopRequested = false

    var onReceive: ((Data) -> Void)?
    var onDisconnect: ((String) -> Void)?

    var isOpen: Bool {
        lock.lock()
        defer { lock.unlock() }
        return fd >= 0
    }

    deinit {
        close()
    }

    func open(path: String, config: SerialConfig) throws {
        close()

        let openedFD = xcom_open_serial(path)
        guard openedFD >= 0 else {
            throw SerialPortError.openFailed(path: path, code: errno)
        }

        // 独占打开（忽略虚拟终端 PTY 不支持 TIOCEXCL 的情况）
        _ = xcom_ioctl_set_exclusive(openedFD)

        var options = termios()
        if tcgetattr(openedFD, &options) != 0 {
            let err = errno
            Darwin.close(openedFD)
            throw SerialPortError.configFailed(step: "tcgetattr", code: err)
        }

        cfmakeraw(&options)
        options.c_cflag |= tcflag_t(CLOCAL | CREAD)

        // 数据位
        options.c_cflag &= ~tcflag_t(CSIZE)
        switch config.dataBits {
        case .five: options.c_cflag |= tcflag_t(CS5)
        case .six: options.c_cflag |= tcflag_t(CS6)
        case .seven: options.c_cflag |= tcflag_t(CS7)
        case .eight: options.c_cflag |= tcflag_t(CS8)
        }

        // 停止位
        switch config.stopBits {
        case .one:
            options.c_cflag &= ~tcflag_t(CSTOPB)
        case .two:
            options.c_cflag |= tcflag_t(CSTOPB)
        }

        // 校验位
        switch config.parity {
        case .none:
            options.c_cflag &= ~tcflag_t(PARENB | PARODD)
        case .even:
            options.c_cflag |= tcflag_t(PARENB)
            options.c_cflag &= ~tcflag_t(PARODD)
        case .odd:
            options.c_cflag |= tcflag_t(PARENB | PARODD)
        }

        // 硬件流控
        if config.rtsCtsFlowControl {
            options.c_cflag |= tcflag_t(CRTSCTS)
        } else {
            options.c_cflag &= ~tcflag_t(CRTSCTS)
        }

        // 禁用软件流控；配合 O_NONBLOCK 与 poll()，设 VMIN=1 确保空缓冲返回 EAGAIN 而非 0
        options.c_iflag &= ~tcflag_t(IXON | IXOFF | IXANY)
        xcom_termios_set_vmin_vtime(&options, 1, 0)

        // 先尝试标准波特率，随后再通过 IOSSIOSPEED 设置任意精确波特率
        if let stdSpeed = standardSpeed(config.baudRate) {
            cfsetspeed(&options, stdSpeed)
        }

        if tcsetattr(openedFD, TCSANOW, &options) != 0 {
            let err = errno
            Darwin.close(openedFD)
            throw SerialPortError.configFailed(step: "tcsetattr", code: err)
        }

        // macOS IOSSIOSPEED 支持 115200 / 460800 / 921600 及任意自定义波特率
        // （虚拟 PTY 设备可能返回 ENOTTY，若已设置标准波特率则允许跳过）
        if xcom_ioctl_set_baud(openedFD, UInt(config.baudRate)) != 0 {
            let err = errno
            if err != ENOTTY && err != EINVAL && err != ENOTSUP {
                Darwin.close(openedFD)
                throw SerialPortError.configFailed(step: "IOSSIOSPEED", code: err)
            }
        }

        // 立即同步 DTR / RTS 状态（默认取消断言，避免带 CH340 一键下载电路的开发板停留在复位态）
        _ = xcom_ioctl_set_modem_lines(openedFD, config.dtr ? 1 : 0, config.rts ? 1 : 0)

        tcflush(openedFD, TCIOFLUSH)

        // 创建唤醒管道，确保 close() 可以零延迟退出读线程
        var pipes: [Int32] = [-1, -1]
        if pipe(&pipes) == 0 {
            _ = fcntl(pipes[0], F_SETFL, O_NONBLOCK)
            _ = fcntl(pipes[1], F_SETFL, O_NONBLOCK)
        }

        lock.lock()
        self.fd = openedFD
        self.wakeReadFD = pipes[0]
        self.wakeWriteFD = pipes[1]
        self.stopRequested = false
        lock.unlock()

        let thread = Thread { [weak self] in
            self?.readLoop(serialFD: openedFD, wakeFD: pipes[0])
        }
        thread.name = "XCOM.SerialReadThread"
        thread.qualityOfService = .userInteractive
        lock.lock()
        self.readThread = thread
        lock.unlock()
        thread.start()
    }

    func setModemLines(dtr: Bool, rts: Bool) {
        lock.lock()
        let currentFD = fd
        lock.unlock()
        guard currentFD >= 0 else { return }
        _ = xcom_ioctl_set_modem_lines(currentFD, dtr ? 1 : 0, rts ? 1 : 0)
    }

    @discardableResult
    func write(_ data: Data) throws -> Int {
        lock.lock()
        let currentFD = fd
        lock.unlock()
        guard currentFD >= 0 else {
            throw SerialPortError.notOpen
        }
        guard !data.isEmpty else { return 0 }

        var totalWritten = 0
        try data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            while totalWritten < data.count {
                let ptr = base.advanced(by: totalWritten)
                let remaining = data.count - totalWritten
                let n = Darwin.write(currentFD, ptr, remaining)
                if n > 0 {
                    totalWritten += n
                } else if n < 0 {
                    let err = errno
                    if err == EINTR {
                        continue
                    } else if err == EAGAIN || err == EWOULDBLOCK {
                        var pfd = pollfd(fd: currentFD, events: Int16(POLLOUT), revents: 0)
                        let pr = poll(&pfd, 1, 1000)
                        if pr <= 0 {
                            throw SerialPortError.writeFailed(code: ETIMEDOUT)
                        }
                    } else {
                        throw SerialPortError.writeFailed(code: err)
                    }
                } else {
                    break
                }
            }
        }
        return totalWritten
    }

    func close() {
        lock.lock()
        let currentFD = fd
        let wRead = wakeReadFD
        let wWrite = wakeWriteFD
        let thread = readThread
        stopRequested = true
        fd = -1
        wakeReadFD = -1
        wakeWriteFD = -1
        readThread = nil
        lock.unlock()

        if wWrite >= 0 {
            var byte: UInt8 = 1
            _ = Darwin.write(wWrite, &byte, 1)
            Darwin.close(wWrite)
        }
        // 先等读线程从 poll() 退出，再关闭串口 fd，避免 macOS 并发 close/poll 竞态
        if let t = thread, t != Thread.current {
            var waited = 0
            while !t.isFinished && waited < 100 {
                usleep(2000)
                waited += 1
            }
        }
        if currentFD >= 0 {
            Darwin.close(currentFD)
        }
        if wRead >= 0 {
            Darwin.close(wRead)
        }
    }

    private func readLoop(serialFD: Int32, wakeFD: Int32) {
        var buffer = [UInt8](repeating: 0, count: 4096)

        while true {
            lock.lock()
            let stopped = stopRequested || (fd != serialFD)
            lock.unlock()
            if stopped { break }

            var pfds = [
                pollfd(fd: serialFD, events: Int16(POLLIN), revents: 0),
                pollfd(fd: wakeFD, events: Int16(POLLIN), revents: 0)
            ]
            let nfds: nfds_t = wakeFD >= 0 ? 2 : 1
            let ret = poll(&pfds, nfds, 100)

            if ret < 0 {
                if errno == EINTR { continue }
                notifyUnexpectedDisconnect("串口读取出错：\(String(cString: strerror(errno)))")
                break
            }
            if ret == 0 {
                continue
            }
            if nfds == 2 && (pfds[1].revents & Int16(POLLIN)) != 0 {
                break
            }

            let revents = pfds[0].revents
            if (revents & Int16(POLLIN)) != 0 {
                var didReadAny = false
                while true {
                    let n = Darwin.read(serialFD, &buffer, buffer.count)
                    if n > 0 {
                        didReadAny = true
                        let chunk = Data(bytes: buffer, count: n)
                        onReceive?(chunk)
                    } else if n == 0 {
                        if didReadAny {
                            break
                        }
                        notifyUnexpectedDisconnect("串口连接已断开（设备已拔出）")
                        return
                    } else {
                        let err = errno
                        if err == EAGAIN || err == EWOULDBLOCK {
                            break
                        } else if err == EINTR {
                            continue
                        } else {
                            lock.lock()
                            let wasStopped = stopRequested
                            lock.unlock()
                            if !wasStopped {
                                notifyUnexpectedDisconnect("串口已断开：\(String(cString: strerror(err)))")
                            }
                            return
                        }
                    }
                }
            }

            if (revents & Int16(POLLHUP | POLLERR | POLLNVAL)) != 0 {
                lock.lock()
                let wasStopped = stopRequested
                lock.unlock()
                if !wasStopped {
                    notifyUnexpectedDisconnect("串口设备已断开连接")
                }
                break
            }
        }
    }

    private func notifyUnexpectedDisconnect(_ reason: String) {
        lock.lock()
        let wasStopped = stopRequested
        stopRequested = true
        if fd >= 0 {
            Darwin.close(fd)
            fd = -1
        }
        lock.unlock()
        if !wasStopped {
            onDisconnect?(reason)
        }
    }

    private func standardSpeed(_ baud: Int) -> speed_t? {
        switch baud {
        case 300: return speed_t(B300)
        case 600: return speed_t(B600)
        case 1200: return speed_t(B1200)
        case 2400: return speed_t(B2400)
        case 4800: return speed_t(B4800)
        case 9600: return speed_t(B9600)
        case 19200: return speed_t(B19200)
        case 38400: return speed_t(B38400)
        case 57600: return speed_t(B57600)
        case 115200: return speed_t(B115200)
        case 230400: return speed_t(B230400)
        default: return nil
        }
    }
}
