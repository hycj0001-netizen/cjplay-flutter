import Flutter
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let folderPicker = CjplayFolderPicker()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // [cjplay fork] iOS 系统文件选择器只提供选文件（file_selector_ios 未实现
    // getDirectoryPath）。「导入文件夹里的源」走这里：原生 UIDocumentPicker
    // 选一个文件夹，整份复制到 App 临时目录后把路径交回 Dart 的 importDirectory。
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "CjplayFolderPicker") else {
      return
    }
    let channel = FlutterMethodChannel(
      name: "cjplay/folder_picker",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] (call: FlutterMethodCall, result: @escaping FlutterResult) in
      guard let self = self else { result(nil); return }
      guard call.method == "pick" else { result(FlutterMethodNotImplemented); return }
      DispatchQueue.main.async {
        guard let presenter = AppDelegate.topViewController() else {
          result(FlutterError(code: "no_view", message: "找不到用于弹出文件夹选择器的界面", details: nil))
          return
        }
        self.folderPicker.present(from: presenter, result: result)
      }
    }
  }

  private static func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let windows = scenes.flatMap { $0.windows }
    var top = windows.first(where: { $0.isKeyWindow })?.rootViewController
      ?? windows.first?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }
}

final class CjplayFolderPicker: NSObject, UIDocumentPickerDelegate {
  private var pending: FlutterResult?

  func present(from presenter: UIViewController, result: @escaping FlutterResult) {
    if pending != nil {
      result(FlutterError(code: "busy", message: "文件夹选择器正在使用中，请先完成或取消上一次选择", details: nil))
      return
    }
    pending = result
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.folder], asCopy: false)
    picker.delegate = self
    picker.allowsMultipleSelection = false
    picker.modalPresentationStyle = .formSheet
    presenter.present(picker, animated: true)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    let callback = pending
    pending = nil
    callback?(nil)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    let callback = pending
    pending = nil
    guard let callback = callback else { return }
    guard let url = urls.first else {
      callback(nil)
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      do {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
          .appendingPathComponent("cjplay-folder-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let name = url.lastPathComponent.isEmpty ? "folder" : url.lastPathComponent
        let dest = root.appendingPathComponent(name, isDirectory: true)
        try fm.copyItem(at: url, to: dest)
        DispatchQueue.main.async { callback(dest.path) }
      } catch {
        DispatchQueue.main.async {
          callback(
            FlutterError(
              code: "copy_failed",
              message: "复制所选文件夹失败：\(error.localizedDescription)",
              details: nil
            )
          )
        }
      }
    }
  }
}
