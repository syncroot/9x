// SPDX-License-Identifier: Apache-2.0

import AppKit
import CoreGraphics
import Foundation
import OSLog

private let nineXVersion = "0.1.0"
private let logger = Logger(subsystem: "app.9x.helper", category: "runtime")
private let standardCloseButtonOffset = CGPoint(x: 14, y: 14)
private let insetCloseButtonOffset = CGPoint(x: 26, y: 25)
private let closeButtonHitRadius: CGFloat = 13

private let permanentlyBlockedBundleIDs: Set<String> = [
  "com.apple.controlcenter",
  "com.apple.dock",
  "com.apple.finder",
  "com.apple.loginwindow",
  "com.apple.systempreferences",
  "com.apple.systemuiserver",
  "com.apple.windowmanager",
]

private enum ConfigurationError: Error, CustomStringConvertible {
  case invalidBundleID(String)
  case blockedBundleID(String)

  var description: String {
    switch self {
    case .invalidBundleID(let bundleID):
      return "invalid bundle ID: \(bundleID)"
    case .blockedBundleID(let bundleID):
      return "protected macOS component: \(bundleID)"
    }
  }
}

private func isASCIIAlphanumeric(_ scalar: Unicode.Scalar) -> Bool {
  switch scalar.value {
  case 48...57, 65...90, 97...122:
    return true
  default:
    return false
  }
}

private func isValidBundleID(_ bundleID: String) -> Bool {
  guard
    bundleID.count >= 3,
    bundleID.count <= 255,
    bundleID.contains("."),
    !bundleID.contains(".."),
    let firstScalar = bundleID.unicodeScalars.first,
    let lastScalar = bundleID.unicodeScalars.last,
    isASCIIAlphanumeric(firstScalar),
    isASCIIAlphanumeric(lastScalar)
  else {
    return false
  }

  return bundleID.unicodeScalars.allSatisfy {
    isASCIIAlphanumeric($0) || $0 == "." || $0 == "-"
  }
}

private func loadBundleIDs(from path: String) throws -> Set<String> {
  let contents = try String(contentsOfFile: path, encoding: .utf8)
  var bundleIDs: Set<String> = []

  for rawLine in contents.split(
    omittingEmptySubsequences: false,
    whereSeparator: \.isNewline
  ) {
    let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !line.isEmpty, !line.hasPrefix("#") else {
      continue
    }
    guard isValidBundleID(line) else {
      throw ConfigurationError.invalidBundleID(line)
    }
    guard !permanentlyBlockedBundleIDs.contains(line.lowercased()) else {
      throw ConfigurationError.blockedBundleID(line)
    }
    bundleIDs.insert(line.lowercased())
  }

  return bundleIDs
}

private struct PendingCloseClick {
  let app: NSRunningApplication
  let windowID: CGWindowID
  let windowBounds: CGRect
  let mouseDownTime: TimeInterval
}

@MainActor
private final class NineXController: NSObject {
  private let allowedBundleIDs: Set<String>
  private var pendingCloseClick: PendingCloseClick?
  private var confirmedCloseClick: PendingCloseClick?
  private var closeVerificationAttempt = 0
  private var closeVerificationToken: UInt = 0
  private var eventMonitor: Any?

  init(configPath: String) throws {
    allowedBundleIDs = try loadBundleIDs(from: configPath)
    super.init()
  }

  func start() -> Never {
    let helperApplication = NSApplication.shared
    helperApplication.setActivationPolicy(.accessory)

    logger.notice(
      "9x helper started with \(self.allowedBundleIDs.count, privacy: .public) allowlisted apps"
    )

    eventMonitor = NSEvent.addGlobalMonitorForEvents(
      matching: [.leftMouseDown, .leftMouseUp]
    ) { @MainActor [weak self] event in
      self?.handleMouseEvent(event)
    }

    guard eventMonitor != nil else {
      logger.error("Could not install the global mouse monitor")
      exit(1)
    }

    helperApplication.run()
    fatalError("NSApplication.run returned unexpectedly")
  }

  private func handleMouseEvent(_ event: NSEvent) {
    guard let location = event.cgEvent?.location else {
      pendingCloseClick = nil
      return
    }

    switch event.type {
    case .leftMouseDown:
      pendingCloseClick = closeClickTarget(at: location)

    case .leftMouseUp:
      guard let pending = pendingCloseClick else {
        return
      }
      pendingCloseClick = nil

      let elapsed =
        ProcessInfo.processInfo.systemUptime - pending.mouseDownTime
      guard
        elapsed < 3,
        isCloseButtonLocation(location, in: pending.windowBounds),
        !pending.app.isTerminated
      else {
        return
      }

      confirmedCloseClick = pending
      closeVerificationAttempt = 0
      closeVerificationToken &+= 1
      perform(
        #selector(completeConfirmedClose(_:)),
        with: NSNumber(value: closeVerificationToken),
        afterDelay: 0.25
      )

    default:
      break
    }
  }

  @objc
  private func completeConfirmedClose(_ tokenNumber: NSNumber) {
    let token = tokenNumber.uintValue
    guard
      token == closeVerificationToken,
      let pending = confirmedCloseClick
    else {
      return
    }

    guard !pending.app.isTerminated else {
      confirmedCloseClick = nil
      return
    }

    guard let isOnScreen = windowIsOnScreen(pending.windowID) else {
      confirmedCloseClick = nil
      logger.error("Could not verify the closed window")
      return
    }

    if isOnScreen {
      if closeVerificationAttempt < 5 {
        closeVerificationAttempt += 1
        perform(
          #selector(completeConfirmedClose(_:)),
          with: tokenNumber,
          afterDelay: 0.2
        )
        return
      }
      confirmedCloseClick = nil
      logger.notice("Close press did not remove its window")
      return
    }

    confirmedCloseClick = nil
    if pending.app.terminate() {
      logger.notice("Sent a normal Quit request")
    } else {
      logger.debug("The application was no longer running")
    }
  }

  private func closeClickTarget(at location: CGPoint) -> PendingCloseClick? {
    guard
      !allowedBundleIDs.isEmpty,
      let frontmostPID = NSWorkspace.shared.frontmostApplication?
        .processIdentifier
    else {
      return nil
    }

    guard
      let windows = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements],
        kCGNullWindowID
      ) as? [[String: Any]]
    else {
      return nil
    }

    for window in windows {
      guard
        (window[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
        let processIdentifier = (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
        processIdentifier == frontmostPID,
        let windowID = (window[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
        let bounds = window[kCGWindowBounds as String] as? [String: Any],
        let width = (bounds["Width"] as? NSNumber)?.doubleValue,
        let height = (bounds["Height"] as? NSNumber)?.doubleValue,
        width >= 96,
        height >= 96,
        ((window[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1) > 0
      else {
        continue
      }

      let windowBounds = CGRect(
        x: (bounds["X"] as? NSNumber)?.doubleValue ?? 0,
        y: (bounds["Y"] as? NSNumber)?.doubleValue ?? 0,
        width: width,
        height: height
      )
      guard windowBounds.contains(location) else {
        continue
      }

      guard isCloseButtonLocation(location, in: windowBounds) else {
        return nil
      }

      guard
        let app = NSRunningApplication(
          processIdentifier: processIdentifier
        ),
        app.activationPolicy == .regular,
        let bundleID = app.bundleIdentifier,
        allowedBundleIDs.contains(bundleID.lowercased()),
        !permanentlyBlockedBundleIDs.contains(bundleID.lowercased())
      else {
        return nil
      }

      logger.notice("Matched an allowlisted close-button press")
      return PendingCloseClick(
        app: app,
        windowID: windowID,
        windowBounds: windowBounds,
        mouseDownTime: ProcessInfo.processInfo.systemUptime
      )
    }

    return nil
  }
}

private func distance(from first: CGPoint, to second: CGPoint) -> CGFloat {
  hypot(first.x - second.x, first.y - second.y)
}

private func isCloseButtonLocation(
  _ location: CGPoint,
  in windowBounds: CGRect
) -> Bool {
  let standardCenter = CGPoint(
    x: windowBounds.minX + standardCloseButtonOffset.x,
    y: windowBounds.minY + standardCloseButtonOffset.y
  )
  let insetCenter = CGPoint(
    x: windowBounds.minX + insetCloseButtonOffset.x,
    y: windowBounds.minY + insetCloseButtonOffset.y
  )

  return
    distance(from: location, to: standardCenter) <= closeButtonHitRadius
    || distance(from: location, to: insetCenter) <= closeButtonHitRadius
}

private func windowIsOnScreen(_ windowID: CGWindowID) -> Bool? {
  guard
    let windows = CGWindowListCopyWindowInfo(
      [.optionOnScreenOnly, .excludeDesktopElements],
      kCGNullWindowID
    ) as? [[String: Any]]
  else {
    return nil
  }

  return windows.contains {
    ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == windowID
  }
}

private struct InstalledApplication {
  let name: String
  let filename: String
  let bundleIdentifier: String
}

private func application(
  _ application: InstalledApplication,
  matches target: String
) -> Bool {
  let normalizedTarget = target.lowercased()
  return application.name.lowercased() == normalizedTarget
    || application.filename.lowercased() == normalizedTarget
    || application.bundleIdentifier.lowercased() == normalizedTarget
}

private func installedApplications() -> [InstalledApplication] {
  let fileManager = FileManager.default
  let searchRoots = [
    fileManager.homeDirectoryForCurrentUser
      .appendingPathComponent("Applications"),
    URL(fileURLWithPath: "/Applications"),
    URL(fileURLWithPath: "/System/Applications"),
    URL(fileURLWithPath: "/System/Library/CoreServices"),
    URL(
      fileURLWithPath:
        "/System/Volumes/Preboot/Cryptexes/App/System/Applications"
    ),
  ]
  var applicationsByBundleID: [String: InstalledApplication] = [:]

  for root in searchRoots {
    guard
      let enumerator = fileManager.enumerator(
        at: root,
        includingPropertiesForKeys: nil,
        options: [.skipsHiddenFiles, .skipsPackageDescendants]
      )
    else {
      continue
    }

    for case let candidate as URL in enumerator
    where candidate.pathExtension.lowercased() == "app" {
      guard
        let bundle = Bundle(url: candidate),
        let bundleID = bundle.bundleIdentifier,
        isValidBundleID(bundleID)
      else {
        continue
      }

      let filename =
        candidate
        .deletingPathExtension()
        .lastPathComponent
      let displayName =
        (bundle.object(
          forInfoDictionaryKey: "CFBundleDisplayName"
        ) as? String)
        ?? (bundle.object(
          forInfoDictionaryKey: "CFBundleName"
        ) as? String)
        ?? filename

      if applicationsByBundleID[bundleID] == nil {
        applicationsByBundleID[bundleID] = InstalledApplication(
          name: displayName,
          filename: filename,
          bundleIdentifier: bundleID
        )
      }
    }
  }

  return applicationsByBundleID.values.sorted {
    $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
  }
}

private func bundleIdentifier(atApplicationPath path: String) -> String? {
  let applicationURL = URL(fileURLWithPath: path)
  guard applicationURL.pathExtension.lowercased() == "app" else {
    return nil
  }

  let informationURL =
    applicationURL
    .appendingPathComponent("Contents")
    .appendingPathComponent("Info.plist")
  guard
    let informationData = try? Data(contentsOf: informationURL),
    let propertyList = try? PropertyListSerialization.propertyList(
      from: informationData,
      options: [],
      format: nil
    ),
    let information = propertyList as? [String: Any],
    let bundleID = information["CFBundleIdentifier"] as? String,
    isValidBundleID(bundleID)
  else {
    return nil
  }

  return bundleID
}

private func resolveBundleIdentifier(_ target: String) -> String? {
  var expandedTarget = NSString(string: target).expandingTildeInPath
  while expandedTarget.count > 1, expandedTarget.hasSuffix("/") {
    expandedTarget.removeLast()
  }

  if let bundleID = bundleIdentifier(atApplicationPath: expandedTarget) {
    return bundleID
  }

  return installedApplications().first {
    application($0, matches: target)
  }?.bundleIdentifier
}

private func printUsage() {
  FileHandle.standardError.write(
    Data(
      """
      usage: 9x-helper run <allowlist-path>
             9x-helper resolve-app <app-name-or-path>
             9x-helper validate-config <allowlist-path>
             9x-helper version

      """.utf8
    )
  )
}

private func runSelfTest() -> Bool {
  let testWindow = CGRect(x: 100, y: 200, width: 800, height: 600)
  let testApplication = InstalledApplication(
    name: "Microsoft PowerPoint",
    filename: "Microsoft PowerPoint",
    bundleIdentifier: "com.microsoft.Powerpoint"
  )
  return
    isCloseButtonLocation(CGPoint(x: 114, y: 214), in: testWindow)
    && isCloseButtonLocation(CGPoint(x: 126, y: 225), in: testWindow)
    && !isCloseButtonLocation(CGPoint(x: 150, y: 250), in: testWindow)
    && isValidBundleID("com.example.Valid-App")
    && !isValidBundleID("com.example.invalid value")
    && !isValidBundleID("com.example.invalid\nvalue")
    && application(testApplication, matches: "mIcRoSoFt PoWeRpOiNt")
    && application(testApplication, matches: "COM.MICROSOFT.POWERPOINT")
    && !application(testApplication, matches: "Microsoft Word")
}

@main
@MainActor
private struct NineXMain {
  static func main() {
    let arguments = CommandLine.arguments
    guard arguments.count >= 2 else {
      printUsage()
      exit(64)
    }

    switch arguments[1] {
    case "run":
      guard arguments.count == 3 else {
        printUsage()
        exit(64)
      }
      do {
        let controller = try NineXController(configPath: arguments[2])
        controller.start()
      } catch {
        logger.error("Could not load the allowlist")
        exit(78)
      }

    case "resolve-app":
      guard
        arguments.count == 3,
        let bundleID = resolveBundleIdentifier(arguments[2])
      else {
        FileHandle.standardError.write(
          Data("9x: application not found\n".utf8)
        )
        exit(66)
      }
      print(bundleID)

    case "validate-config":
      guard arguments.count == 3 else {
        printUsage()
        exit(64)
      }
      do {
        _ = try loadBundleIDs(from: arguments[2])
      } catch {
        FileHandle.standardError.write(
          Data("9x: \(error)\n".utf8)
        )
        exit(78)
      }

    case "version":
      guard arguments.count == 2 else {
        printUsage()
        exit(64)
      }
      print(nineXVersion)

    case "self-test":
      guard arguments.count == 2 else {
        printUsage()
        exit(64)
      }
      guard runSelfTest() else {
        FileHandle.standardError.write(
          Data("9x-helper: self-test failed\n".utf8)
        )
        exit(70)
      }

    default:
      printUsage()
      exit(64)
    }
  }
}
