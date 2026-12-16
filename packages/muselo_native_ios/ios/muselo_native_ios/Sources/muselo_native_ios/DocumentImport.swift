import Flutter
import Foundation
import UIKit
import UniformTypeIdentifiers

/// 从「文件」App 导入歌曲（documentImport 通道）。
///
/// iOS 应用只能读写自己的沙盒。用户在系统文件选择器里选中的沙盒外文件或文件夹，只在
/// startAccessingSecurityScopedResource() 与 stop… 之间可读，应用重启后就失效。所以这里在授权期间
/// 把歌曲（连同同名 .lrc 歌词）复制进应用的 Documents，歌单里记录的是副本路径，以后照常播放。
/// 选中的本来就在 Documents 里的文件原地使用，不复制。
/// iCloud 里还没下载的文件通过 NSFileCoordinator 读取，系统会先下载。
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

    /// args: [mode("files"|"folder"), 复制目标目录, Documents 目录]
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
        // 默认打开「我的 iPhone › Muselo」，用户放进来的歌曲最容易找到
        picker.directoryURL = URL(fileURLWithPath: documents, isDirectory: true)
        presenter.present(picker, animated: true)
    }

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

    /// 下滑关闭选择器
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
        /// 相对目标目录的路径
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

            // 已经在本应用 Documents 里：原地使用，路径换成 Dart 侧的 Documents 写法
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

    /// 文件夹里的歌曲与歌词（不进隐藏文件夹，最多 8 层）。iCloud 未下载的文件以 .名字.icloud 占位，这里还原成真实文件名。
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

    /// 协调读取后复制：iCloud 文件会先下载到本机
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

    private func sameSize(_ a: URL, _ b: URL) -> Bool {
        let fm = FileManager.default
        guard let sa = (try? fm.attributesOfItem(atPath: a.path))?[.size] as? NSNumber,
              let sb = (try? fm.attributesOfItem(atPath: b.path))?[.size] as? NSNumber else { return false }
        return sa == sb
    }

    /// 同名但内容不同：改名为「名字 (2).扩展名」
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
