import Cocoa
import EventKit
import FlutterMacOS
import UserNotifications

class MainFlutterWindow: NSWindow {
  private var eventKitBridge: EventKitBridge?
  private var notificationCategoryBridge: NotificationCategoryBridge?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.title = "Serene Agenda"

    RegisterGeneratedPlugins(registry: flutterViewController)

    let bridge = EventKitBridge()
    bridge.register(with: flutterViewController.engine.binaryMessenger)
    self.eventKitBridge = bridge

    let notifBridge = NotificationCategoryBridge()
    notifBridge.register(with: flutterViewController.engine.binaryMessenger)
    self.notificationCategoryBridge = notifBridge

    super.awakeFromNib()
  }
}

// REQ-0015: macOS EventKit読み取り専用ミラー
/// Embedded EventKit bridge exposing Apple Calendar read-only access over
/// the `dev.windschord.serene_agenda/eventkit` Flutter MethodChannel.
final class EventKitBridge {
  private let store = EKEventStore()
  private let isoFormatter: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f
  }()
  private let fallbackIsoFormatter = ISO8601DateFormatter()

  func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "dev.windschord.serene_agenda/eventkit",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterError(code: "disposed", message: "Bridge disposed", details: nil))
        return
      }
      switch call.method {
      case "authorizationStatus":
        result(self.statusString())
      case "requestAccess":
        self.requestAccess(result: result)
      case "listCalendars":
        result(self.listCalendars())
      case "fetchEvents":
        self.fetchEvents(arguments: call.arguments, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func statusString() -> String {
    let status = EKEventStore.authorizationStatus(for: .event)
    if #available(macOS 14.0, *) {
      switch status {
      case .fullAccess:
        return "fullAccess"
      case .writeOnly:
        return "writeOnly"
      case .denied:
        return "denied"
      case .restricted:
        return "restricted"
      case .notDetermined:
        return "notDetermined"
      @unknown default:
        return "unknown"
      }
    } else {
      switch status {
      case .authorized:
        return "fullAccess"
      case .denied:
        return "denied"
      case .restricted:
        return "restricted"
      case .notDetermined:
        return "notDetermined"
      @unknown default:
        return "unknown"
      }
    }
  }

  private func requestAccess(result: @escaping FlutterResult) {
    if #available(macOS 14.0, *) {
      store.requestFullAccessToEvents { granted, error in
        DispatchQueue.main.async {
          if let error = error {
            result(FlutterError(code: "eventkit_error", message: error.localizedDescription, details: nil))
          } else {
            result(granted)
          }
        }
      }
    } else {
      store.requestAccess(to: .event) { granted, error in
        DispatchQueue.main.async {
          if let error = error {
            result(FlutterError(code: "eventkit_error", message: error.localizedDescription, details: nil))
          } else {
            result(granted)
          }
        }
      }
    }
  }

  private func listCalendars() -> [[String: Any]] {
    let calendars = store.calendars(for: .event)
    return calendars.map { cal in
      var entry: [String: Any] = [
        "externalId": cal.calendarIdentifier,
        "name": cal.title,
      ]
      if let hex = cgColorToHex(cal.cgColor) {
        entry["colorHex"] = hex
      }
      return entry
    }
  }

  private func fetchEvents(arguments: Any?, result: @escaping FlutterResult) {
    guard let args = arguments as? [String: Any],
          let startIso = args["startIso"] as? String,
          let endIso = args["endIso"] as? String,
          let startDate = parseIso(startIso),
          let endDate = parseIso(endIso) else {
      result(FlutterError(code: "invalid_args", message: "startIso and endIso are required", details: nil))
      return
    }

    let requestedIds = Set(args["calendarIds"] as? [String] ?? [])
    let allCalendars = store.calendars(for: .event)
    let calendars = requestedIds.isEmpty
      ? allCalendars
      : allCalendars.filter { requestedIds.contains($0.calendarIdentifier) }

    let predicate = store.predicateForEvents(
      withStart: startDate,
      end: endDate,
      calendars: calendars.isEmpty ? nil : calendars
    )
    let events = store.events(matching: predicate)
    let payload: [[String: Any]] = events.compactMap { ev in
      guard let start = ev.startDate, let end = ev.endDate else {
        return nil
      }
      var item: [String: Any] = [
        "externalId": ev.eventIdentifier ?? UUID().uuidString,
        "calendarName": ev.calendar?.title ?? "",
        "title": ev.title ?? "(無題の予定)",
        "startAt": isoFormatter.string(from: start),
        "endAt": isoFormatter.string(from: end),
        "allDay": ev.isAllDay,
      ]
      if let hex = cgColorToHex(ev.calendar?.cgColor) {
        item["colorHex"] = hex
      }
      if let location = ev.location, !location.isEmpty {
        item["location"] = location
      }
      if let notes = ev.notes, !notes.isEmpty {
        item["notes"] = notes
      }
      return item
    }
    result(payload)
  }

  private func parseIso(_ raw: String) -> Date? {
    return isoFormatter.date(from: raw) ?? fallbackIsoFormatter.date(from: raw)
  }

  private func cgColorToHex(_ color: CGColor?) -> String? {
    guard let color = color,
          let nsColor = NSColor(cgColor: color)?.usingColorSpace(.sRGB) else {
      return nil
    }
    let r = Int((nsColor.redComponent * 255.0).rounded())
    let g = Int((nsColor.greenComponent * 255.0).rounded())
    let b = Int((nsColor.blueComponent * 255.0).rounded())
    return String(format: "#%02X%02X%02X", r, g, b)
  }
}

// REQ-0028: タスクごとのカスタムスヌーズ候補とOSネイティブ通知アクション
/// Registers dynamic macOS `UNNotificationCategory` definitions over
/// `dev.windschord.serene_agenda/notifications` so each task can expose
/// custom snooze options directly in OS notification banners.
final class NotificationCategoryBridge {
  private static let defaultCategoryId = "serene_agenda_reminder"
  private static let maxCategories = 64

  private struct CategoryRequest {
    let categoryId: String
    let actions: [UNNotificationAction]
    let result: FlutterResult
  }

  private var pendingRequests: [CategoryRequest] = []
  private var isProcessing = false

  func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "dev.windschord.serene_agenda/notifications",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterError(code: "disposed", message: "Bridge disposed", details: nil))
        return
      }
      switch call.method {
      case "registerCategory":
        self.registerCategory(arguments: call.arguments, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func registerCategory(arguments: Any?, result: @escaping FlutterResult) {
    guard #available(macOS 10.14, *) else {
      result(false)
      return
    }
    guard let args = arguments as? [String: Any],
          let categoryId = args["categoryId"] as? String,
          !categoryId.isEmpty,
          let rawActions = args["actions"] as? [[String: Any]] else {
      result(FlutterError(code: "invalid_args", message: "categoryId and actions are required", details: nil))
      return
    }

    let unActions: [UNNotificationAction] = rawActions.compactMap { entry in
      guard let id = entry["id"] as? String, !id.isEmpty,
            let title = entry["title"] as? String, !title.isEmpty else {
        return nil
      }
      return UNNotificationAction(identifier: id, title: title, options: [])
    }

    DispatchQueue.main.async { [weak self] in
      guard let self = self else {
        result(FlutterError(code: "disposed", message: "Bridge disposed", details: nil))
        return
      }
      self.pendingRequests.append(
        CategoryRequest(categoryId: categoryId, actions: unActions, result: result)
      )
      self.processNext()
    }
  }

  private func processNext() {
    guard #available(macOS 10.14, *), !isProcessing, !pendingRequests.isEmpty else {
      return
    }
    isProcessing = true
    let req = pendingRequests.removeFirst()

    let newCategory = UNNotificationCategory(
      identifier: req.categoryId,
      actions: req.actions,
      intentIdentifiers: [],
      options: []
    )

    let center = UNUserNotificationCenter.current()
    center.getNotificationCategories { [weak self] existing in
      var kept: [UNNotificationCategory] = []
      if let defaultCat = existing.first(where: { $0.identifier == Self.defaultCategoryId }),
         req.categoryId != Self.defaultCategoryId {
        kept.append(defaultCat)
      }
      kept.append(newCategory)
      let remainingCapacity = max(0, Self.maxCategories - kept.count)
      let others = existing.filter {
        $0.identifier != req.categoryId && $0.identifier != Self.defaultCategoryId
      }
      kept.append(contentsOf: others.prefix(remainingCapacity))
      center.setNotificationCategories(Set(kept))
      DispatchQueue.main.async {
        req.result(true)
        guard let self = self else { return }
        self.isProcessing = false
        self.processNext()
      }
    }
  }
}

