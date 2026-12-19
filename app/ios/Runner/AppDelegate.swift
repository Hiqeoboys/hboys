import AVFoundation
import Contacts
import ContactsUI
import CoreGraphics
import CoreMedia
import CoreVideo
import Flutter
import Photos
import QuartzCore
import UIKit
import UniformTypeIdentifiers
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, CNContactPickerDelegate, UIDocumentPickerDelegate {
  private var pendingContactResult: FlutterResult?
  private var pendingActivityFileResult: FlutterResult?
  private var sosHardwareHandler: SosHardwareHandler?
  private var powerSaveStreamHandler: PowerSaveStreamHandler?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    application.registerForRemoteNotifications()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    UNUserNotificationCenter.current().delegate = self
    DispatchQueue.main.async {
      UIApplication.shared.registerForRemoteNotifications()
    }
    Self.excludeCacheDirectoriesFromBackup()

    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HiqeoContactsChannel") {
      let channel = FlutterMethodChannel(
        name: "id.nama.nama_app/contacts",
        binaryMessenger: registrar.messenger()
      )
      channel.setMethodCallHandler { [weak self] call, result in
        guard call.method == "pickContact" else {
          result(FlutterMethodNotImplemented)
          return
        }
        self?.presentContactPicker(result: result)
      }
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HiqeoSosHardwareChannel") {
      sosHardwareHandler = SosHardwareHandler(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HiqeoMediaChannel") {
      let mediaChannel = FlutterMethodChannel(
        name: "id.nama.nama_app/media",
        binaryMessenger: registrar.messenger()
      )
      mediaChannel.setMethodCallHandler { [weak self] call, result in
        self?.handleMediaCall(call, result: result)
      }
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HiqeoDialerChannel") {
      let dialerChannel = FlutterMethodChannel(
        name: "id.nama.nama_app/dialer",
        binaryMessenger: registrar.messenger()
      )
      dialerChannel.setMethodCallHandler { call, result in
        Self.handleDialerCall(call, result: result)
      }
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HiqeoPowerChannel") {
      let powerChannel = FlutterMethodChannel(
        name: "id.nama.nama_app/power",
        binaryMessenger: registrar.messenger()
      )
      powerChannel.setMethodCallHandler { call, result in
        guard call.method == "isPowerSaveMode" else {
          result(FlutterMethodNotImplemented)
          return
        }
        result(ProcessInfo.processInfo.isLowPowerModeEnabled)
      }
      let handler = PowerSaveStreamHandler()
      powerSaveStreamHandler = handler
      let eventChannel = FlutterEventChannel(
        name: "id.nama.nama_app/power_save_changes",
        binaryMessenger: registrar.messenger()
      )
      eventChannel.setStreamHandler(handler)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HiqeoStorageChannel") {
      let storageChannel = FlutterMethodChannel(
        name: "id.nama.nama_app/storage",
        binaryMessenger: registrar.messenger()
      )
      storageChannel.setMethodCallHandler { call, result in
        guard call.method == "excludeFromBackup" else {
          result(FlutterMethodNotImplemented)
          return
        }
        let path = (call.arguments as? [String: Any])?["path"] as? String ?? ""
        result(Self.excludePathFromBackup(path))
      }
    }
  }

  override func applicationWillTerminate(_ application: UIApplication) {
    sosHardwareHandler?.shutdown()
    powerSaveStreamHandler?.shutdown()
    super.applicationWillTerminate(application)
  }

  private func presentContactPicker(result: @escaping FlutterResult) {
    guard pendingContactResult == nil else {
      result(nil)
      return
    }
    guard let presenter = topViewController() else {
      result(nil)
      return
    }
    pendingContactResult = result
    let picker = CNContactPickerViewController()
    picker.delegate = self
    picker.displayedPropertyKeys = [CNContactPhoneNumbersKey]
    presenter.present(picker, animated: true)
  }

  private func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let root = scenes.first(where: { $0.activationState == .foregroundActive })?.windows
      .first(where: { $0.isKeyWindow })?.rootViewController
    var current = root
    while let presented = current?.presentedViewController {
      current = presented
    }
    return current
  }

  func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
    let callback = pendingContactResult
    pendingContactResult = nil
    let fullName = CNContactFormatter.string(from: contact, style: .fullName) ?? ""
    let phone = contact.phoneNumbers.first?.value.stringValue ?? ""
    callback?(["name": fullName, "phone": phone])
  }

  func contactPickerDidCancel(_ picker: CNContactPickerViewController) {
    let callback = pendingContactResult
    pendingContactResult = nil
    callback?(nil)
  }

  private func presentActivityFilePicker(result: @escaping FlutterResult) {
    guard pendingActivityFileResult == nil, let presenter = topViewController() else {
      result(nil)
      return
    }
    pendingActivityFileResult = result
    let candidateTypes: [UTType?] = [
      UTType(filenameExtension: "gpx"),
      UTType(filenameExtension: "tcx"),
      UTType(filenameExtension: "fit"),
      .xml,
      .data,
      .item,
    ]
    var seen = Set<String>()
    let contentTypes = candidateTypes.compactMap { $0 }.filter { seen.insert($0.identifier).inserted }
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: true)
    picker.delegate = self
    picker.allowsMultipleSelection = false
    presenter.present(picker, animated: true)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    let callback = pendingActivityFileResult
    pendingActivityFileResult = nil
    guard let url = urls.first else {
      callback?(nil)
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      let accessGranted = url.startAccessingSecurityScopedResource()
      defer {
        if accessGranted { url.stopAccessingSecurityScopedResource() }
      }
      let maxBytes = 20 * 1024 * 1024
      let knownSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
      var boundedBytes: Data? = nil
      if knownSize <= maxBytes {
        if let handle = try? FileHandle(forReadingFrom: url) {
          defer { try? handle.close() }
          var buffer = Data()
          while buffer.count <= maxBytes {
            let chunk = handle.readData(ofLength: 65536)
            if chunk.isEmpty { break }
            buffer.append(chunk)
          }
          if !buffer.isEmpty && buffer.count <= maxBytes {
            boundedBytes = buffer
          }
        }
      }
      let name = url.lastPathComponent
      DispatchQueue.main.async {
        guard let bytes = boundedBytes, !bytes.isEmpty else {
          callback?(nil)
          return
        }
        callback?(["name": name, "bytes": FlutterStandardTypedData(bytes: bytes)])
      }
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    let callback = pendingActivityFileResult
    pendingActivityFileResult = nil
    callback?(nil)
  }

  private func handleMediaCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getAppVersion":
      let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
      let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
      result("\(short)+\(build)")

    case "extractVideoThumbnail":
      guard let args = call.arguments as? [String: Any],
            let source = args["source"] as? String,
            !source.isEmpty else {
        result(nil)
        return
      }
      let maxWidth = (args["maxWidth"] as? NSNumber)?.intValue ?? 960
      DispatchQueue.global(qos: .userInitiated).async {
        let data = Self.extractVideoThumbnailData(source: source, maxWidth: maxWidth)
        DispatchQueue.main.async {
          result(data.map { FlutterStandardTypedData(bytes: $0) })
        }
      }

    case "compressVideo":
      guard let args = call.arguments as? [String: Any],
            let sourcePath = args["sourcePath"] as? String,
            !sourcePath.isEmpty else {
        result(nil)
        return
      }
      let maxHeight = (args["maxHeight"] as? NSNumber)?.intValue ?? 720
      let maxBytes = (args["maxBytes"] as? NSNumber)?.intValue ?? (25 * 1024 * 1024)
      let mirrorHorizontal = (args["mirrorHorizontal"] as? NSNumber)?.boolValue ?? false
      Self.compressVideoOnIos(
        sourcePath: sourcePath,
        maxHeight: maxHeight,
        maxBytes: maxBytes,
        mirrorHorizontal: mirrorHorizontal
      ) { outPath in
        DispatchQueue.main.async {
          result(outPath)
        }
      }

    case "encodeVideoFromFrames":
      guard let args = call.arguments as? [String: Any],
            let framePaths = args["framePaths"] as? [String],
            !framePaths.isEmpty,
            let outputPath = args["outputPath"] as? String,
            !outputPath.isEmpty else {
        result(nil)
        return
      }
      let width = (args["width"] as? NSNumber)?.intValue ?? 720
      let height = (args["height"] as? NSNumber)?.intValue ?? 1280
      let fps = (args["fps"] as? NSNumber)?.intValue ?? 24
      let bitrateBps = (args["bitrateBps"] as? NSNumber)?.intValue ?? 4_500_000
      Self.encodeVideoFromFramesOnIos(
        framePaths: framePaths,
        outputPath: outputPath,
        width: width,
        height: height,
        fps: fps,
        bitrateBps: bitrateBps
      ) { outPath in
        DispatchQueue.main.async {
          result(outPath)
        }
      }

    case "compositeVideoWithOverlay":
      guard let args = call.arguments as? [String: Any],
            let sourceVideoPath = args["sourceVideoPath"] as? String,
            !sourceVideoPath.isEmpty,
            let overlayPngPath = args["overlayPngPath"] as? String,
            !overlayPngPath.isEmpty,
            let outputPath = args["outputPath"] as? String,
            !outputPath.isEmpty else {
        result(nil)
        return
      }
      let width = (args["width"] as? NSNumber)?.intValue ?? 1080
      let height = (args["height"] as? NSNumber)?.intValue ?? 1350
      let mediaScale = (args["mediaScale"] as? NSNumber)?.doubleValue ?? 1.0
      let mediaOffsetDx = (args["mediaOffsetDx"] as? NSNumber)?.doubleValue ?? 0.0
      let mediaOffsetDy = (args["mediaOffsetDy"] as? NSNumber)?.doubleValue ?? 0.0
      Self.compositeVideoWithOverlayOnIos(
        sourceVideoPath: sourceVideoPath,
        overlayPngPath: overlayPngPath,
        outputPath: outputPath,
        width: width,
        height: height,
        mediaScale: mediaScale,
        mediaOffsetDx: mediaOffsetDx,
        mediaOffsetDy: mediaOffsetDy
      ) { outPath in
        DispatchQueue.main.async {
          result(outPath)
        }
      }

    case "saveImage":
      guard let args = call.arguments as? [String: Any],
            let fileName = args["name"] as? String,
            !fileName.isEmpty,
            let rawBytes = (args["bytes"] as? FlutterStandardTypedData)?.data,
            !rawBytes.isEmpty else {
        result(nil)
        return
      }
      Self.saveMediaToPhotos(
        name: fileName,
        mimeType: "image/png",
        filePath: nil,
        bytes: rawBytes
      ) { saved in
        DispatchQueue.main.async {
          result(saved)
        }
      }

    case "saveMedia":
      guard let args = call.arguments as? [String: Any],
            let mimeType = args["mimeType"] as? String else {
        result(nil)
        return
      }
      let filePath = args["filePath"] as? String
      let rawBytes = (args["bytes"] as? FlutterStandardTypedData)?.data
      let fileName = (args["name"] as? String) ?? "Hiqeo_media"
      Self.saveMediaToPhotos(
        name: fileName,
        mimeType: mimeType,
        filePath: filePath,
        bytes: rawBytes
      ) { saved in
        DispatchQueue.main.async {
          result(saved)
        }
      }

    case "pickActivityFile":
      presentActivityFilePicker(result: result)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static func extractVideoThumbnailData(source: String, maxWidth: Int) -> Data? {
    let url: URL
    if source.hasPrefix("https://") {
      guard let remoteUrl = URL(string: source) else { return nil }
      url = remoteUrl
    } else if source.hasPrefix("http://") {
      return nil
    } else {
      url = URL(fileURLWithPath: source)
    }

    let asset = AVURLAsset(url: url)
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    if maxWidth > 0 {
      generator.maximumSize = CGSize(width: CGFloat(maxWidth), height: CGFloat(maxWidth))
    }
    guard let cgImage = try? generator.copyCGImage(
      at: CMTime(seconds: 0, preferredTimescale: 600),
      actualTime: nil
    ) else {
      return nil
    }
    return UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.85)
  }

  private static func compressVideoOnIos(
    sourcePath: String,
    maxHeight: Int,
    maxBytes: Int,
    mirrorHorizontal: Bool = false,
    completion: @escaping (String?) -> Void
  ) {
    DispatchQueue.global(qos: .userInitiated).async {
      let srcUrl = URL(fileURLWithPath: sourcePath)
      let asset = AVURLAsset(url: srcUrl)
      let preset = maxHeight >= 1080
        ? AVAssetExportPreset1920x1080
        : AVAssetExportPreset1280x720

      guard let session = AVAssetExportSession(asset: asset, presetName: preset)
          ?? AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1280x720)
          ?? AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetMediumQuality) else {
        completion(nil)
        return
      }

      let outFileName = "hiqeo_vid_\(Int(Date().timeIntervalSince1970 * 1000)).mp4"
      let outUrl = FileManager.default.temporaryDirectory.appendingPathComponent(outFileName)
      try? FileManager.default.createDirectory(
        at: outUrl.deletingLastPathComponent(),
        withIntermediateDirectories: true
      )
      try? FileManager.default.removeItem(at: outUrl)

      if mirrorHorizontal, let videoTrack = asset.tracks(withMediaType: .video).first {
        let naturalSize = videoTrack.naturalSize
        let preferredTransform = videoTrack.preferredTransform
        let transformedRect = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        let displayW = abs(transformedRect.width)
        let displayH = abs(transformedRect.height)
        if displayW > 0 && displayH > 0 {
          let shortSide = min(displayW, displayH)
          let safeMaxHeight = CGFloat(max(360, min(maxHeight, 2160)))
          let scale = min(1.0, safeMaxHeight / shortSide)
          let outW = max(16, (Int((displayW * scale).rounded()) / 2) * 2)
          let outH = max(16, (Int((displayH * scale).rounded()) / 2) * 2)

          let displayTransform = preferredTransform.concatenating(
            CGAffineTransform(translationX: -transformedRect.minX, y: -transformedRect.minY)
          )
          let finalTransform = displayTransform
            .concatenating(
              CGAffineTransform(
                scaleX: -(CGFloat(outW) / displayW),
                y: CGFloat(outH) / displayH
              )
            )
            .concatenating(CGAffineTransform(translationX: CGFloat(outW), y: 0))

          let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: videoTrack)
          layerInstruction.setTransform(finalTransform, at: .zero)

          let instruction = AVMutableVideoCompositionInstruction()
          instruction.timeRange = CMTimeRange(start: .zero, duration: asset.duration)
          instruction.layerInstructions = [layerInstruction]

          let composition = AVMutableVideoComposition()
          let fps = videoTrack.nominalFrameRate > 0 ? Int32(videoTrack.nominalFrameRate.rounded()) : 30
          composition.frameDuration = CMTime(value: 1, timescale: max(24, fps))
          composition.renderSize = CGSize(width: CGFloat(outW), height: CGFloat(outH))
          composition.instructions = [instruction]
          session.videoComposition = composition
        }
      }

      session.outputURL = outUrl
      session.outputFileType = .mp4
      session.shouldOptimizeForNetworkUse = true
      session.fileLengthLimit = Int64(maxBytes)
      session.metadataItemFilter = AVMetadataItemFilter.forSharing()
      session.metadata = []

      session.exportAsynchronously {
        if session.status == .completed,
           let attrs = try? FileManager.default.attributesOfItem(atPath: outUrl.path),
           let size = attrs[.size] as? NSNumber,
           size.int64Value > 0 && size.int64Value <= Int64(maxBytes) {
          completion(outUrl.path)
        } else {
          try? FileManager.default.removeItem(at: outUrl)
          completion(nil)
        }
      }
    }
  }

  private static func encodeVideoFromFramesOnIos(
    framePaths: [String],
    outputPath: String,
    width: Int,
    height: Int,
    fps: Int,
    bitrateBps: Int,
    completion: @escaping (String?) -> Void
  ) {
    DispatchQueue.global(qos: .userInitiated).async {
      let outUrl = URL(fileURLWithPath: outputPath).standardizedFileURL
      let tmpDir = FileManager.default.temporaryDirectory.standardizedFileURL
      let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.standardizedFileURL
      let inAllowedDir = outUrl.path.hasPrefix(tmpDir.path) || (cachesDir != nil && outUrl.path.hasPrefix(cachesDir!.path))
      guard inAllowedDir else {
        completion(nil)
        return
      }

      let outW = max(180, (min(width, 1080) / 2) * 2)
      let outH = max(320, (min(height, 1920) / 2) * 2)
      let safeFps = max(12, min(fps, 60))
      let safeBitrate = max(1_000_000, min(bitrateBps, 10_000_000))

      try? FileManager.default.createDirectory(
        at: outUrl.deletingLastPathComponent(),
        withIntermediateDirectories: true
      )
      try? FileManager.default.removeItem(at: outUrl)

      guard let writer = try? AVAssetWriter(outputURL: outUrl, fileType: .mp4) else {
        completion(nil)
        return
      }
      let videoSettings: [String: Any] = [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: outW,
        AVVideoHeightKey: outH,
        AVVideoCompressionPropertiesKey: [
          AVVideoAverageBitRateKey: safeBitrate,
          AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
        ],
      ]
      let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
      input.expectsMediaDataInRealTime = false

      let pixelBufferAttrs: [String: Any] = [
        kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
        kCVPixelBufferWidthKey as String: outW,
        kCVPixelBufferHeightKey as String: outH,
        kCVPixelBufferCGImageCompatibilityKey as String: true,
        kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
      ]
      let adaptor = AVAssetWriterInputPixelBufferAdaptor(
        assetWriterInput: input,
        sourcePixelBufferAttributes: pixelBufferAttrs
      )

      guard writer.canAdd(input) else {
        completion(nil)
        return
      }
      writer.add(input)
      guard writer.startWriting() else {
        completion(nil)
        return
      }
      writer.startSession(atSourceTime: .zero)

      var frameIndex: Int64 = 0
      let colorSpace = CGColorSpaceCreateDeviceRGB()
      let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

      for path in framePaths {
        autoreleasepool {
          guard let image = UIImage(contentsOfFile: path), let cgImage = image.cgImage else {
            return
          }
          var waitCount = 0
          while !input.isReadyForMoreMediaData && writer.status == .writing && waitCount < 300 {
            Thread.sleep(forTimeInterval: 0.005)
            waitCount += 1
          }
          guard input.isReadyForMoreMediaData,
                writer.status == .writing,
                let pool = adaptor.pixelBufferPool else {
            return
          }
          var pixelBuffer: CVPixelBuffer?
          guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBuffer) == kCVReturnSuccess,
                let pb = pixelBuffer else {
            return
          }
          CVPixelBufferLockBaseAddress(pb, [])
          if let base = CVPixelBufferGetBaseAddress(pb),
             let ctx = CGContext(
               data: base,
               width: outW,
               height: outH,
               bitsPerComponent: 8,
               bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
               space: colorSpace,
               bitmapInfo: bitmapInfo
             ) {
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: outW, height: outH))
          }
          CVPixelBufferUnlockBaseAddress(pb, [])

          let pts = CMTime(value: frameIndex, timescale: Int32(safeFps))
          if adaptor.append(pb, withPresentationTime: pts) {
            frameIndex += 1
          }
        }
      }

      input.markAsFinished()
      writer.finishWriting {
        if writer.status == .completed && frameIndex > 0,
           let attrs = try? FileManager.default.attributesOfItem(atPath: outUrl.path),
           let size = attrs[.size] as? NSNumber,
           size.int64Value > 0 {
          completion(outUrl.path)
        } else {
          try? FileManager.default.removeItem(at: outUrl)
          completion(nil)
        }
      }
    }
  }

  private static func compositeVideoWithOverlayOnIos(
    sourceVideoPath: String,
    overlayPngPath: String,
    outputPath: String,
    width: Int,
    height: Int,
    mediaScale: Double,
    mediaOffsetDx: Double,
    mediaOffsetDy: Double,
    completion: @escaping (String?) -> Void
  ) {
    DispatchQueue.global(qos: .userInitiated).async {
      let outUrl = URL(fileURLWithPath: outputPath).standardizedFileURL
      let tmpDir = FileManager.default.temporaryDirectory.standardizedFileURL
      let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.standardizedFileURL
      let inAllowedDir = outUrl.path.hasPrefix(tmpDir.path) || (cachesDir != nil && outUrl.path.hasPrefix(cachesDir!.path))
      guard inAllowedDir else {
        completion(nil)
        return
      }

      guard let overlayImage = UIImage(contentsOfFile: overlayPngPath),
            let overlayCg = overlayImage.cgImage else {
        completion(nil)
        return
      }

      let srcUrl = URL(fileURLWithPath: sourceVideoPath)
      let asset = AVURLAsset(url: srcUrl)
      guard let srcVideoTrack = asset.tracks(withMediaType: .video).first,
            asset.duration.isValid && CMTimeGetSeconds(asset.duration) > 0 else {
        completion(nil)
        return
      }

      let outW = CGFloat(max(180, (min(width, 1080) / 2) * 2))
      let outH = CGFloat(max(320, (min(height, 1920) / 2) * 2))
      let renderSize = CGSize(width: outW, height: outH)

      let composition = AVMutableComposition()
      let fullRange = CMTimeRange(start: .zero, duration: asset.duration)
      guard let compVideoTrack = composition.addMutableTrack(
        withMediaType: .video,
        preferredTrackID: kCMPersistentTrackID_Invalid
      ) else {
        completion(nil)
        return
      }
      do {
        try compVideoTrack.insertTimeRange(fullRange, of: srcVideoTrack, at: .zero)
      } catch {
        completion(nil)
        return
      }

      if let srcAudioTrack = asset.tracks(withMediaType: .audio).first,
         let compAudioTrack = composition.addMutableTrack(
           withMediaType: .audio,
           preferredTrackID: kCMPersistentTrackID_Invalid
         ) {
        try? compAudioTrack.insertTimeRange(fullRange, of: srcAudioTrack, at: .zero)
      }

      // Hitung transformasi cover-fit + zoom + clamped pan persis seperti ShareCardMediaLayer.
      let naturalSize = srcVideoTrack.naturalSize
      let preferredTransform = srcVideoTrack.preferredTransform
      let transformedRect = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
      let dispW = max(1, abs(transformedRect.width))
      let dispH = max(1, abs(transformedRect.height))

      let clampedScale = CGFloat(max(1.0, min(mediaScale, 4.5)))
      let coverScale = max(outW / dispW, outH / dispH) * clampedScale
      let scaledW = dispW * coverScale
      let scaledH = dispH * coverScale

      let maxDx = max(0, (scaledW - outW) / 2.0)
      let maxDy = max(0, (scaledH - outH) / 2.0)
      let panDx = max(-maxDx, min(CGFloat(mediaOffsetDx) * outW, maxDx))
      let panDy = max(-maxDy, min(CGFloat(mediaOffsetDy) * outH, maxDy))
      let originX = (outW - scaledW) / 2.0 + panDx
      let originY = (outH - scaledH) / 2.0 + panDy

      let normalizeTransform = preferredTransform.concatenating(
        CGAffineTransform(translationX: -transformedRect.minX, y: -transformedRect.minY)
      )
      let finalTransform = normalizeTransform
        .concatenating(CGAffineTransform(scaleX: coverScale, y: coverScale))
        .concatenating(CGAffineTransform(translationX: originX, y: originY))

      let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: compVideoTrack)
      layerInstruction.setTransform(finalTransform, at: .zero)

      let instruction = AVMutableVideoCompositionInstruction()
      instruction.timeRange = fullRange
      instruction.layerInstructions = [layerInstruction]

      let parentLayer = CALayer()
      parentLayer.frame = CGRect(origin: .zero, size: renderSize)
      let videoLayer = CALayer()
      videoLayer.frame = CGRect(origin: .zero, size: renderSize)
      let overlayLayer = CALayer()
      overlayLayer.frame = CGRect(origin: .zero, size: renderSize)
      overlayLayer.contents = overlayCg
      overlayLayer.contentsGravity = .resize
      parentLayer.addSublayer(videoLayer)
      parentLayer.addSublayer(overlayLayer)

      let videoComposition = AVMutableVideoComposition()
      let fps = srcVideoTrack.nominalFrameRate > 0 ? Int32(srcVideoTrack.nominalFrameRate.rounded()) : 30
      videoComposition.frameDuration = CMTime(value: 1, timescale: max(24, min(fps, 60)))
      videoComposition.renderSize = renderSize
      videoComposition.instructions = [instruction]
      videoComposition.animationTool = AVVideoCompositionCoreAnimationTool(
        postProcessingAsVideoLayer: videoLayer,
        in: parentLayer
      )

      try? FileManager.default.createDirectory(
        at: outUrl.deletingLastPathComponent(),
        withIntermediateDirectories: true
      )
      try? FileManager.default.removeItem(at: outUrl)

      guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality)
          ?? AVAssetExportSession(asset: composition, presetName: AVAssetExportPreset1280x720) else {
        completion(nil)
        return
      }
      session.outputURL = outUrl
      session.outputFileType = .mp4
      session.videoComposition = videoComposition
      session.shouldOptimizeForNetworkUse = true
      session.metadataItemFilter = AVMetadataItemFilter.forSharing()
      session.metadata = []

      session.exportAsynchronously {
        if session.status == .completed,
           let attrs = try? FileManager.default.attributesOfItem(atPath: outUrl.path),
           let size = attrs[.size] as? NSNumber,
           size.int64Value > 0 {
          completion(outUrl.path)
        } else {
          try? FileManager.default.removeItem(at: outUrl)
          completion(nil)
        }
      }
    }
  }

  private static func saveMediaToPhotos(
    name: String,
    mimeType: String,
    filePath: String?,
    bytes: Data?,
    completion: @escaping (String?) -> Void
  ) {
    let isVideo = mimeType.hasPrefix("video/")
    var tempUrlToClean: URL?
    let sourceUrl: URL
    if let path = filePath, !path.isEmpty {
      sourceUrl = URL(fileURLWithPath: path)
    } else if let data = bytes, !data.isEmpty {
      let rawBase = (name as NSString).lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
      let safeName = (rawBase.isEmpty || rawBase == "." || rawBase == "..") ? "Hiqeo_media" : rawBase
      let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(safeName)
      do {
        try data.write(to: tmp, options: .atomic)
        tempUrlToClean = tmp
        sourceUrl = tmp
      } catch {
        completion(nil)
        return
      }
    } else {
      completion(nil)
      return
    }

    let performSave = {
      var localId: String?
      PHPhotoLibrary.shared().performChanges({
        let req = isVideo
          ? PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: sourceUrl)
          : PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: sourceUrl)
        localId = req?.placeholderForCreatedAsset?.localIdentifier
      }) { success, _ in
        if let tmp = tempUrlToClean {
          try? FileManager.default.removeItem(at: tmp)
        }
        completion(success ? (localId ?? "saved") : nil)
      }
    }

    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
      if status == .authorized || status == .limited {
        performSave()
      } else {
        if let tmp = tempUrlToClean {
          try? FileManager.default.removeItem(at: tmp)
        }
        completion(nil)
      }
    }
  }

  private static func handleDialerCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "dial" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard let args = call.arguments as? [String: Any],
          let number = args["number"] as? String,
          number.range(of: "^[0-9]{2,4}$", options: .regularExpression) != nil,
          let url = URL(string: "tel://\(number)") else {
      result(false)
      return
    }
    DispatchQueue.main.async {
      UIApplication.shared.open(url, options: [:]) { success in
        result(success)
      }
    }
  }

  private static func excludeCacheDirectoriesFromBackup() {
    let fm = FileManager.default
    if let supportDir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
      for folder in ["gpx_cache", "media_cache", "avatar_cache"] {
        let dir = supportDir.appendingPathComponent(folder, isDirectory: true)
        if fm.fileExists(atPath: dir.path) {
          _ = excludePathFromBackup(dir.path)
        }
      }
    }
    if let docsDir = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
      let packsDir = docsDir.appendingPathComponent("mountain_packs", isDirectory: true)
      if fm.fileExists(atPath: packsDir.path) {
        _ = excludePathFromBackup(packsDir.path)
      }
    }
  }

  @discardableResult
  private static func excludePathFromBackup(_ rawPath: String) -> Bool {
    let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, FileManager.default.fileExists(atPath: trimmed) else {
      return false
    }
    var url = URL(fileURLWithPath: trimmed)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    do {
      try url.setResourceValues(values)
      return true
    } catch {
      return false
    }
  }
}

private final class PowerSaveStreamHandler: NSObject, FlutterStreamHandler {
  private var observer: NSObjectProtocol?

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    shutdown()
    events(ProcessInfo.processInfo.isLowPowerModeEnabled)
    observer = NotificationCenter.default.addObserver(
      forName: Notification.Name.NSProcessInfoPowerStateDidChange,
      object: nil,
      queue: .main
    ) { _ in
      events(ProcessInfo.processInfo.isLowPowerModeEnabled)
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    shutdown()
    return nil
  }

  func shutdown() {
    if let existing = observer {
      NotificationCenter.default.removeObserver(existing)
      observer = nil
    }
  }
}
