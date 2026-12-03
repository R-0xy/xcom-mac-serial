import AppKit
import SwiftUI

/// 高性能串口日志视图：底层基于 AppKit NSTextView，支持高频 115200+ 数据流无卡顿滚动与上色
struct SerialLogView: NSViewRepresentable {
    @ObservedObject var vm: SerialViewModel

    func makeCoordinator() -> Coordinator {
        Coordinator(vm: vm)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = !vm.wordWrap
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.allowsUndo = false
        textView.isRichText = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = !vm.wordWrap
        textView.autoresizingMask = [.width]

        if let container = textView.textContainer {
            container.widthTracksTextView = vm.wordWrap
            container.containerSize = NSSize(
                width: vm.wordWrap ? scrollView.contentSize.width : CGFloat.greatestFiniteMagnitude,
                height: CGFloat.greatestFiniteMagnitude
            )
        }

        applyTheme(to: textView, scrollView: scrollView, dark: vm.darkTerminal)

        scrollView.documentView = textView
        context.coordinator.textView = textView
        context.coordinator.scrollView = scrollView
        context.coordinator.lastDarkMode = vm.darkTerminal
        context.coordinator.lastWordWrap = vm.wordWrap
        context.coordinator.bindCallbacks()

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = context.coordinator.textView else { return }

        if context.coordinator.lastDarkMode != vm.darkTerminal {
            context.coordinator.lastDarkMode = vm.darkTerminal
            applyTheme(to: textView, scrollView: scrollView, dark: vm.darkTerminal)
            context.coordinator.recolorExistingText(dark: vm.darkTerminal)
        }

        if context.coordinator.lastWordWrap != vm.wordWrap {
            context.coordinator.lastWordWrap = vm.wordWrap
            scrollView.hasHorizontalScroller = !vm.wordWrap
            textView.isHorizontallyResizable = !vm.wordWrap
            if let container = textView.textContainer {
                container.widthTracksTextView = vm.wordWrap
                if vm.wordWrap {
                    container.containerSize = NSSize(
                        width: max(200, scrollView.contentSize.width - 16),
                        height: CGFloat.greatestFiniteMagnitude
                    )
                    var frame = textView.frame
                    frame.size.width = scrollView.contentSize.width
                    textView.frame = frame
                } else {
                    container.containerSize = NSSize(
                        width: CGFloat.greatestFiniteMagnitude,
                        height: CGFloat.greatestFiniteMagnitude
                    )
                }
            }
            textView.needsLayout = true
        }
    }

    private func applyTheme(to textView: NSTextView, scrollView: NSScrollView, dark: Bool) {
        let bg: NSColor = dark
            ? NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.13, alpha: 1.0)
            : NSColor.textBackgroundColor
        textView.backgroundColor = bg
        scrollView.backgroundColor = bg
        scrollView.drawsBackground = true
    }

    @MainActor
    final class Coordinator {
        private let vm: SerialViewModel
        weak var textView: NSTextView?
        weak var scrollView: NSScrollView?
        var lastDarkMode: Bool = false
        var lastWordWrap: Bool = true

        private let maxCharCount = 400_000
        private let monoFont: NSFont = {
            if let f = NSFont(name: "Menlo-Regular", size: 12.5) {
                return f
            }
            return NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        }()

        private static let segmentKindKey = NSAttributedString.Key("XCOMSegmentKind")

        init(vm: SerialViewModel) {
            self.vm = vm
        }

        func bindCallbacks() {
            vm.onAppendLog = { [weak self] segments in
                self?.append(segments: segments)
            }
            vm.onClearLog = { [weak self] in
                self?.textView?.textStorage?.setAttributedString(NSAttributedString())
            }
            vm.getFullLogText = { [weak self] in
                self?.textView?.string ?? ""
            }
        }

        private func color(for kind: LogSegmentKind, dark: Bool) -> NSColor {
            switch kind {
            case .rx:
                return dark
                    ? NSColor(calibratedRed: 0.88, green: 0.92, blue: 0.90, alpha: 1.0)
                    : NSColor.labelColor
            case .tx:
                return dark
                    ? NSColor(calibratedRed: 0.42, green: 0.72, blue: 1.00, alpha: 1.0)
                    : NSColor(calibratedRed: 0.04, green: 0.36, blue: 0.78, alpha: 1.0)
            case .system:
                return dark
                    ? NSColor(calibratedRed: 0.45, green: 0.82, blue: 0.56, alpha: 1.0)
                    : NSColor(calibratedRed: 0.10, green: 0.52, blue: 0.25, alpha: 1.0)
            case .error:
                return dark
                    ? NSColor(calibratedRed: 1.00, green: 0.48, blue: 0.45, alpha: 1.0)
                    : NSColor(calibratedRed: 0.78, green: 0.12, blue: 0.12, alpha: 1.0)
            case .timestamp:
                return dark
                    ? NSColor(calibratedWhite: 0.55, alpha: 1.0)
                    : NSColor.secondaryLabelColor
            }
        }

        private func append(segments: [LogSegment]) {
            guard let textView, let storage = textView.textStorage else { return }

            let dark = vm.darkTerminal
            let built = NSMutableAttributedString()
            for seg in segments {
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: monoFont,
                    .foregroundColor: color(for: seg.kind, dark: dark),
                    Self.segmentKindKey: seg.kind
                ]
                built.append(NSAttributedString(string: seg.text, attributes: attrs))
            }

            storage.beginEditing()
            storage.append(built)

            // 限制最大缓存字符数，长时间运行不卡顿
            if storage.length > maxCharCount {
                let trimCount = storage.length - (maxCharCount * 3 / 4)
                storage.deleteCharacters(in: NSRange(location: 0, length: trimCount))
            }
            storage.endEditing()

            if vm.autoScroll {
                textView.scrollToEndOfDocument(nil)
            }
        }

        func recolorExistingText(dark: Bool) {
            guard let storage = textView?.textStorage, storage.length > 0 else { return }
            storage.beginEditing()
            let fullRange = NSRange(location: 0, length: storage.length)
            storage.enumerateAttribute(Self.segmentKindKey, in: fullRange, options: []) { value, range, _ in
                let kind = (value as? LogSegmentKind) ?? .rx
                storage.addAttribute(.foregroundColor, value: color(for: kind, dark: dark), range: range)
            }
            storage.endEditing()
        }
    }
}
