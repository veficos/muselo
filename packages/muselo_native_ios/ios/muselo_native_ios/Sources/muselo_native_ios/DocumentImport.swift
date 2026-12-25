import Flutter
import Foundation
import UIKit
import UniformTypeIdentifiers

/// 从「文件」App 导入歌曲，服务于 documentImport 通道。
///
/// iOS 应用只能长期访问自己的沙盒：选择器给出的沙盒外文件或文件夹只在 startAccessingSecurityScopedResource()
/// 与 stopAccessingSecurityScopedResource() 之间可读，应用重启后授权失效。因此在授权期间把歌曲连同 .lrc 歌词
/// 复制进应用的 Documents，歌单记录副本路径，之后可照常播放。
/// - 本来就在 Documents 里的选择直接原地使用，不复制；
/// - iCloud 上尚未下载的文件经 NSFileCoordinator 读取，系统会先完成下载；
/// - 复制在后台串行队列执行，进度通过 importProgress([done, total]) 回调到 Dart。
final class DocumentImport: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
    static let audioExts: Set<String> = [
        "mp3", "flac", "m4a", "aac", "wav", "ogg", "oga", "opus", "ape", "wma", "aif", "aiff", "aifc",
        "caf", "alac", "mp4", "m4b", "wv", "tta", "dsf", "dff", "mka", "webm", "amr", "3gp",
    ]
    private static let maxDepth = 8

    private let channel: FlutterMethodChannel
    private let queue = DispatchQueue(label: "muselo.documentImport")
    private var pending: FlutterResult?
    private var folderMode = false
    private var destination = ""
    private var documents = ""
    private let lock = NSLock()
    private var cancelFlag = false
    private var cancelled: Bool {
        get { lock.lock(); defer { lock.unlock() }; return cancelFlag }
        set { lock.lock(); cancelFlag = newValue; lock.unlock() }
    }

    init(channel: FlutterMethodChannel) {
        self.channel = channel
        super.init()
    }

    /// 弹出系统文件选择器。args 为 [模式 "files" 或 "folder", 复制目标目录, Documents 目录]。
    ///
    /// 同一时间只允许一个导入，否则返回 busy 错误。用户取消时 result 为 nil；
    /// 完成时返回 files / copied / existing / failed / cancelled / folderName 汇总。
    func pick(_ args: [Any], presenter: UIViewController?, result: @escaping FlutterResult) {
        guard pending == nil else {
            result(FlutterError(code: "busy", message: "Another import is running", details: nil))
            return
        }
        guard let presenter = presenter else {
            result(FlutterError(code: "no_window", message: "No window to present the picker", details: nil))
            return
        }
        folderMode = (args.first as? String) == "folder"
        destination = args.count > 1 ? args[1] as? String ?? "" : ""
        documents = args.count > 2 ? args[2] as? String ?? "" : ""
        cancelled = false
        pending = result

        let picker: UIDocumentPickerViewController
        if #available(iOS 14.0, *) {
            picker = UIDocumentPickerViewController(forOpeningContentTypes: folderMode ? [.folder] : [.audio], asCopy: false)
        } else {
            picker = UIDocumentPickerViewController(documentTypes: [folderMode ? "public.folder" : "public.audio"], in: .open)
        }
        picker.allowsMultipleSelection = !folderMode
        picker.delegate = self
        picker.presentationController?.delegate = self
        // 默认定位到「我的 iPhone › Muselo」（即本应用 Documents），用户自己放进来的歌曲最容易找到。
        picker.directoryURL = URL(fileURLWithPath: documents, isDirectory: true)
        presenter.present(picker, animated: true)
    }

    /// 请求中止正在进行的复制；已复制的文件保留，汇总里 cancelled 为 true。
    func cancel() {
        cancelled = true
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let result = pending else { return }
        let folder = folderMode, dest = destination, docs = documents
        queue.async {
            let summary = self.importURLs(urls, folder: folder, destination: dest, documents: docs)
            DispatchQueue.main.async {
                self.pending = nil
                result(summary)
            }
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        finishCancelled()
    }

    /// 用户下滑关掉选择器时不会走 documentPickerWasCancelled，需要在这里同样按取消处理。
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        finishCancelled()
    }

    private func finishCancelled() {
        guard let result = pending else { return }
        pending = nil
        result(nil)
    }

    // MARK: - Import

    private struct Item {
        let source: URL
        /// 相对于复制目标目录的路径。
        let relPath: String
        let isAudio: Bool
    }

    private func standardPath(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }

    private func importURLs(_ urls: [URL], folder: Bool, destination: String, documents: String) -> [String: Any] {
        let fm = FileManager.default
        let docsReal = standardPath(documents)
        var files: [String] = []
        var copied = 0, existing = 0, failed = 0
        var folderName: String?

        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if folder { folderName = url.lastPathComponent }

            // 已在本应用 Documents 内的选择原地使用。比较用的是解析过符号链接的真实路径，
            // 返回给 Dart 时要换回 Dart 传入的 Documents 前缀，否则路径写法对不上。
            let real = standardPath(url.path)
            if real == docsReal || real.hasPrefix(docsReal + "/") {
                let local = documents + String(real.dropFirst(docsReal.count))
                if folder {
                    files += collect(URL(fileURLWithPath: local, isDirectory: true)).filter { $0.isAudio }.map { $0.source.path }
                } else if Self.isAudio(url.lastPathComponent) {
                    files.append(local)
                }
                continue
            }

            var items: [Item] = []
            var coordinationError: NSError?
            NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { readURL in
                if folder {
                    items = collect(readURL).map { Item(source: $0.source, relPath: "\(url.lastPathComponent)/\($0.relPath)", isAudio: $0.isAudio) }
                } else {
                    items = [Item(source: url, relPath: url.lastPathComponent, isAudio: Self.isAudio(url.lastPathComponent))]
                }
            }
            if coordinationError != nil, items.isEmpty {
                failed += 1
                continue
            }
            let total = items.filter { $0.isAudio }.count
            var done = 0
            report(0, total)
            for item in items {
                if cancelled { break }
                var target = URL(fileURLWithPath: destination, isDirectory: true).appendingPathComponent(item.relPath)
                do {
                    try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                    if fm.fileExists(atPath: target.path) {
                        if sameSize(item.source, target) {
                            if item.isAudio {
                                existing += 1
                                files.append(target.path)
                                done += 1
                                report(done, total)
                            }
                            continue
                        }
                        target = uniqueURL(target)
                    }
                    try copyCoordinated(item.source, to: target)
                    if item.isAudio { copied += 1; files.append(target.path) }
                } catch {
                    if item.isAudio { failed += 1 }
                }
                if item.isAudio { done += 1; report(done, total) }
            }
        }
        return [
            "files": files,
            "copied": copied,
            "existing": existing,
            "failed": failed,
            "cancelled": cancelled,
            "folderName": folderName ?? NSNull(),
        ]
    }

    /// 递归收集文件夹里的歌曲与 .lrc 歌词，跳过隐藏项，最多深入 [maxDepth] 层，同层按 Finder 顺序排序。
    /// iCloud 未下载的文件以「.名字.icloud」占位，这里还原成真实文件名，复制时再经协调读取触发下载。
    private func collect(_ root: URL) -> [Item] {
        var items: [Item] = []
        let fm = FileManager.default
        func walk(_ dir: URL, _ rel: String, _ depth: Int) {
            guard depth <= Self.maxDepth,
                  let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return }
            for raw in names.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
                var name = raw
                if raw.hasPrefix("."), raw.hasSuffix(".icloud") {
                    name = String(raw.dropFirst().dropLast(".icloud".count))
                }
                if name.hasPrefix(".") { continue }
                let url = dir.appendingPathComponent(raw)
                let relPath = rel.isEmpty ? name : "\(rel)/\(name)"
                var isDir: ObjCBool = false
                if raw == name, fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                    walk(url, relPath, depth + 1)
                    continue
                }
                let ext = (name as NSString).pathExtension.lowercased()
                if Self.audioExts.contains(ext) || ext == "lrc" {
                    items.append(Item(source: dir.appendingPathComponent(name), relPath: relPath, isAudio: ext != "lrc"))
                }
            }
        }
        walk(root, "", 0)
        return items
    }

    /// 经 NSFileCoordinator 读取后复制（iCloud 文件会先下载到本机）。先写 .part 再改名，
    /// 中途失败不会留下看似完整的目标文件。
    private func copyCoordinated(_ source: URL, to target: URL) throws {
        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { readURL in
            do {
                let part = target.appendingPathExtension("part")
                try? FileManager.default.removeItem(at: part)
                try FileManager.default.copyItem(at: readURL, to: part)
                try FileManager.default.moveItem(at: part, to: target)
            } catch {
                copyError = error
            }
        }
        if let error = coordinationError ?? copyError { throw error }
    }

    // 目标已存在且大小相同时视为同一首歌，不重复复制。
    private func sameSize(_ a: URL, _ b: URL) -> Bool {
        let fm = FileManager.default
        guard let sa = (try? fm.attributesOfItem(atPath: a.path))?[.size] as? NSNumber,
              let sb = (try? fm.attributesOfItem(atPath: b.path))?[.size] as? NSNumber else { return false }
        return sa == sb
    }

    /// 同名但内容不同时，生成第一个不冲突的「名字 (n).扩展名」，n 从 2 开始。
    private func uniqueURL(_ url: URL) -> URL {
        let dir = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let base = url.deletingPathExtension().lastPathComponent
        var n = 2
        while true {
            let name = ext.isEmpty ? "\(base) (\(n))" : "\(base) (\(n)).\(ext)"
            let candidate = dir.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            n += 1
        }
    }

    private func report(_ done: Int, _ total: Int) {
        DispatchQueue.main.async { self.channel.invokeMethod("importProgress", arguments: [done, total]) }
    }

    static func isAudio(_ name: String) -> Bool {
        audioExts.contains((name as NSString).pathExtension.lowercased())
    }
}
