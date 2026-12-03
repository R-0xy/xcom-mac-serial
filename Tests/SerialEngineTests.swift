import Darwin
import Foundation

func assertEq<T: Equatable>(_ actual: T, _ expected: T, _ label: String) {
    if actual != expected {
        fputs("FAIL [\(label)]: expected \(expected), got \(actual)\n", stderr)
        exit(1)
    }
    print("PASS [\(label)]")
}

func assertTrue(_ cond: Bool, _ label: String) {
    if !cond {
        fputs("FAIL [\(label)]\n", stderr)
        exit(1)
    }
    print("PASS [\(label)]")
}

@main
struct SerialEngineTests {
    static func main() {
        // 1. HEX 解析与格式化测试
        do {
            let d1 = try SerialCodec.parseHex("AA 55, 0x01 0D0A")
            assertEq(d1, Data([0xAA, 0x55, 0x01, 0x0D, 0x0A]), "parseHex mixed")
            assertEq(SerialCodec.formatHex(d1), "AA 55 01 0D 0A ", "formatHex")

            var rejected = false
            do {
                _ = try SerialCodec.parseHex("ZZ 12")
            } catch {
                rejected = true
            }
            assertTrue(rejected, "parseHex rejects invalid input")
        } catch {
            fputs("Unexpected error: \(error)\n", stderr)
            exit(1)
        }

        // 2. UTF-8 & GBK 跨包拆字节流式解码测试
        do {
            let decoder = StreamTextDecoder()
            let utf8Bytes = Array("串口测试OK".utf8)
            let p1 = decoder.decode(Data(utf8Bytes[0..<2]), encoding: .utf8)
            let p2 = decoder.decode(Data(utf8Bytes[2...]), encoding: .utf8)
            assertEq(p1 + p2, "串口测试OK", "StreamTextDecoder UTF-8 split multibyte")

            decoder.reset()
            let gbkData = "串口通信测试GBK".data(using: SerialEncoding.gbk.nsEncoding)!
            let g1 = decoder.decode(gbkData.prefix(1), encoding: .gbk)
            let g2 = decoder.decode(gbkData.dropFirst(1), encoding: .gbk)
            assertEq(g1 + g2, "串口通信测试GBK", "StreamTextDecoder GBK split multibyte")
        }

        // 3. 串口枚举测试
        do {
            let ports = SerialPortDiscovery.listPorts(includeSystemPorts: true)
            assertTrue(!ports.isEmpty, "SerialPortDiscovery found \(ports.count) port(s)")
        }

        // 4. POSIX PTY 多包连续双工收发与断开检测测试
        do {
            var masterFD: Int32 = -1
            var slaveFD: Int32 = -1
            var nameBuf = [CChar](repeating: 0, count: 256)
            guard openpty(&masterFD, &slaveFD, &nameBuf, nil, nil) == 0 else {
                fputs("FAIL: openpty failed\n", stderr)
                exit(1)
            }
            let slavePath = String(cString: nameBuf)

            var mTerm = termios()
            tcgetattr(masterFD, &mTerm)
            cfmakeraw(&mTerm)
            tcsetattr(masterFD, TCSANOW, &mTerm)

            let port = POSIXSerialPort()
            let receivedLock = NSLock()
            var receivedData = Data()
            let firstDone = DispatchSemaphore(value: 0)
            let secondDone = DispatchSemaphore(value: 0)
            var firstSignaled = false
            var secondSignaled = false

            port.onReceive = { chunk in
                receivedLock.lock()
                receivedData.append(chunk)
                let str = String(decoding: receivedData, as: UTF8.self)
                let s1 = !firstSignaled && str.contains("[RX 11] Hello UART!\r\n")
                if s1 { firstSignaled = true }
                let s2 = !secondSignaled && str.contains("[RX 10] 1234567890\r\n")
                if s2 { secondSignaled = true }
                receivedLock.unlock()
                if s1 { firstDone.signal() }
                if s2 { secondDone.signal() }
            }

            try port.open(path: slavePath, config: SerialConfig(baudRate: 115200))
            Darwin.close(slaveFD)
            assertTrue(port.isOpen, "POSIXSerialPort open(\(slavePath))")

            let mcuQueue = DispatchQueue(label: "test.uart.echo")
            let mcuExited = DispatchSemaphore(value: 0)
            mcuQueue.async {
                defer { mcuExited.signal() }
                var line = Data()
                var buf = [UInt8](repeating: 0, count: 256)
                var echoedCount = 0
                while echoedCount < 2 {
                    let n = Darwin.read(masterFD, &buf, buf.count)
                    if n <= 0 { break }
                    for i in 0..<n {
                        let b = buf[i]
                        if b == 0x0A {
                            if line.last == 0x0D { line.removeLast() }
                            let payload = String(decoding: line, as: UTF8.self)
                            let reply = "[RX \(line.count)] \(payload)\r\n"
                            let replyData = Data(reply.utf8)
                            replyData.withUnsafeBytes { raw in
                                _ = Darwin.write(masterFD, raw.baseAddress, replyData.count)
                            }
                            line.removeAll(keepingCapacity: true)
                            echoedCount += 1
                        } else {
                            line.append(b)
                        }
                    }
                }
            }

            let tx1 = try SerialCodec.encodeSendText("Hello UART!", hexMode: false, encoding: .utf8, appendNewline: true, lineEnding: .crlf)
            assertEq(try port.write(tx1), tx1.count, "POSIXSerialPort write packet 1")
            assertTrue(firstDone.wait(timeout: .now() + 2.0) == .success, "POSIXSerialPort receive echo 1")
            assertTrue(port.isOpen, "POSIXSerialPort stays open after packet 1")

            let tx2 = try SerialCodec.encodeSendText("1234567890", hexMode: false, encoding: .utf8, appendNewline: true, lineEnding: .crlf)
            assertEq(try port.write(tx2), tx2.count, "POSIXSerialPort write packet 2")
            assertTrue(secondDone.wait(timeout: .now() + 2.0) == .success, "POSIXSerialPort receive echo 2")
            assertTrue(port.isOpen, "POSIXSerialPort stays open after packet 2")

            _ = mcuExited.wait(timeout: .now() + 2.0)
            let disconnectSem = DispatchSemaphore(value: 0)
            port.onDisconnect = { _ in
                disconnectSem.signal()
            }
            Darwin.close(masterFD)
            assertTrue(disconnectSem.wait(timeout: .now() + 2.0) == .success, "POSIXSerialPort detects peer disconnect")

            port.close()
            assertTrue(!port.isOpen, "POSIXSerialPort clean close")
        } catch {
            fputs("FAIL [PTY test]: \(error)\n", stderr)
            exit(1)
        }

        print("ALL TESTS PASSED!")
    }
}
