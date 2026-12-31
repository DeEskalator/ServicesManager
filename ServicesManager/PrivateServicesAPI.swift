//
//  PrivateServicesAPI.swift
//  ServicesManager
//
//  Wraps AppKit's private services API.
//
//  AppKit exports two C functions:
//
//      NSArray<_NSServiceEntry *> *_NSCopyServiceActions(void);
//      void _NSSaveServiceActions(NSArray<_NSServiceEntry *> *entries);
//
//  Saving merges the given entries into `NSServicesStatus` in the `pbs` domain and posts
//  `NSServicesChangedNotification`. Entries that aren't passed in are left untouched.
//

import AppKit

/// The parts of AppKit's `_NSServiceEntry` that the app uses.
@objc protocol ServiceEntry: NSObjectProtocol {
    var serviceIdentifier: String? { get }
    var menuItemTitle: String? { get }
    var localizedCategoryTitle: String? { get }
    var bundlePath: String? { get }
    var isWorkflow: Bool { get }
    var isShortcut: Bool { get }
    var isAvailableInServicesMenu: Bool { get @objc(setIsAvailableInServicesMenu:) set }
    var isAvailableInContextMenu: Bool { get @objc(setIsAvailableInContextMenu:) set }
    var keyboardShortcut: AnyObject? { get set }
    func resetToDefaultAvailability()
    func resetToDefaultKeyboardShortcut()
}

/// The parts of AppKit's `NSKeyboardShortcut` that the app uses.
@objc private protocol KeyboardShortcutObject: NSObjectProtocol {
    var keyEquivalent: String? { get }
    var modifierMask: UInt { get }
    var isEmpty: Bool { get }
    var localizedDisplayName: String? { get }
}

/// `NSKeyboardShortcut`'s class methods, called on the class object itself.
@objc private protocol KeyboardShortcutClass {
    @objc(shortcutWithKeyEquivalent:modifierMask:)
    func shortcut(keyEquivalent: String, modifierMask: UInt) -> AnyObject
    func emptyShortcut() -> AnyObject
}

/// AppKit's shortcut recorder, a class method on `NSMenu`.
@objc private protocol KeyEquivalentCapturing {
    @objc(_captureKeyEquivalentsWithOptions:inMode:finalEvent:status:additionalEventProcessing:)
    func captureKeyEquivalents(
        options: UInt,
        mode: NSString,
        finalEvent: AutoreleasingUnsafeMutablePointer<NSEvent?>?,
        status: UnsafeMutablePointer<Int>?,
        additionalEventProcessing: AnyObject?
    ) -> NSArray?
}

enum ShortcutCaptureResult {
    case recorded(ServiceShortcut)
    case cleared
    case cancelled
}

/// A value-type copy of an `NSKeyboardShortcut`.
struct ServiceShortcut: Hashable {
    var keyEquivalent: String
    var modifiers: UInt
    var displayName: String
}

enum PrivateServicesAPI {
    private typealias CopyActions = @convention(c) () -> Unmanaged<CFArray>?
    private typealias SaveActions = @convention(c) (CFArray) -> Void

    private static let copyActions: CopyActions? = symbol("_NSCopyServiceActions")
    private static let saveActions: SaveActions? = symbol("_NSSaveServiceActions")
    private static let shortcutClass: AnyClass? = NSClassFromString("NSKeyboardShortcut")

    /// Every selector we call. Checked up front so an OS update that removes one
    /// shows an error instead of crashing.
    private static let entrySelectors = [
        "serviceIdentifier", "menuItemTitle", "localizedCategoryTitle", "bundlePath",
        "isWorkflow", "isShortcut",
        "isAvailableInServicesMenu", "setIsAvailableInServicesMenu:",
        "isAvailableInContextMenu", "setIsAvailableInContextMenu:",
        "keyboardShortcut", "setKeyboardShortcut:",
        "resetToDefaultAvailability", "resetToDefaultKeyboardShortcut",
    ]

    /// Loads all services, or returns nil if this version of macOS lacks the private API.
    static func loadEntries() -> [any ServiceEntry]? {
        guard let copyActions, saveActions != nil else {
            log("_NSCopyServiceActions / _NSSaveServiceActions not found")
            return nil
        }
        guard let shortcutClass,
              class_getClassMethod(shortcutClass, NSSelectorFromString("shortcutWithKeyEquivalent:modifierMask:")) != nil,
              class_getClassMethod(shortcutClass, NSSelectorFromString("emptyShortcut")) != nil
        else {
            log("NSKeyboardShortcut is missing or has changed")
            return nil
        }
        let objects = (copyActions()?.takeRetainedValue() as? [NSObject]) ?? []
        if let first = objects.first {
            let missing = entrySelectors.filter { !first.responds(to: NSSelectorFromString($0)) }
            guard missing.isEmpty else {
                log("\(type(of: first)) no longer responds to: \(missing.joined(separator: ", "))")
                return nil
            }
        }
        log("loaded \(objects.count) entries")
        return objects.map { unsafeBitCast($0, to: (any ServiceEntry).self) }
    }

    static func save(_ entries: [any ServiceEntry]) {
        guard let saveActions, !entries.isEmpty else { return }
        for entry in entries.prefix(10) {
            log("save \(entry.serviceIdentifier ?? "?") menu=\(entry.isAvailableInServicesMenu) "
                + "context=\(entry.isAvailableInContextMenu) key=\(shortcut(of: entry)?.displayName ?? "none")")
        }
        if entries.count > 10 { log("… and \(entries.count - 10) more") }
        saveActions(entries as NSArray)
    }

    static func shortcut(of entry: any ServiceEntry) -> ServiceShortcut? {
        guard let object = entry.keyboardShortcut else { return nil }
        return shortcut(from: object)
    }

    private static func shortcut(from object: AnyObject) -> ServiceShortcut? {
        let shortcut = unsafeBitCast(object, to: (any KeyboardShortcutObject).self)
        guard !shortcut.isEmpty, let key = shortcut.keyEquivalent, !key.isEmpty else { return nil }
        return ServiceShortcut(
            keyEquivalent: key,
            modifiers: shortcut.modifierMask,
            displayName: shortcut.localizedDisplayName ?? key
        )
    }

    /// Passing nil removes the shortcut.
    static func setShortcut(keyEquivalent: String?, modifiers: UInt, on entry: any ServiceEntry) {
        guard let shortcutClass else { return }
        let factory = unsafeBitCast(shortcutClass as AnyObject, to: (any KeyboardShortcutClass).self)
        entry.keyboardShortcut = if let keyEquivalent {
            factory.shortcut(keyEquivalent: keyEquivalent, modifierMask: modifiers)
        } else {
            factory.emptyShortcut()
        }
    }

    /// Waits for the next key press the way System Settings does, with system hotkeys turned off.
    ///
    /// Runs a nested event loop until a shortcut is typed, Esc is pressed, the mouse is
    /// clicked or the app is deactivated.
    static func captureShortcut() -> ShortcutCaptureResult {
        let selector = "_captureKeyEquivalentsWithOptions:inMode:finalEvent:status:additionalEventProcessing:"
        guard class_getClassMethod(NSMenu.self, NSSelectorFromString(selector)) != nil else {
            log("+[NSMenu \(selector)] not found")
            NSSound.beep()
            return .cancelled
        }
        let menu = unsafeBitCast(NSMenu.self as AnyObject, to: (any KeyEquivalentCapturing).self)
        var event: NSEvent?
        var status = 0
        let captured = menu.captureKeyEquivalents(
            options: 1 | 2 | 4, // require a modifier, except for function keys; Esc cancels
            mode: RunLoop.Mode.modalPanel.rawValue as NSString,
            finalEvent: &event,
            status: &status,
            additionalEventProcessing: nil
        )
        log("capture status=\(status) event=\(event.map { String($0.type.rawValue) } ?? "none") result=\(captured ?? [])")

        // 0 = captured, 1 = cancelled, 2 = not usable as a shortcut
        if status == 0, let first = captured?.firstObject, let shortcut = shortcut(from: first as AnyObject) {
            return .recorded(shortcut)
        }
        guard let event else { return .cancelled }
        if status == 2, event.type == .keyDown {
            let deleteKeys = [NSDeleteCharacter, NSDeleteFunctionKey, NSClearDisplayFunctionKey]
            if let key = event.characters?.utf16.first, deleteKeys.contains(Int(key)) { return .cleared }
            NSSound.beep()
        } else if event.type == .leftMouseDown || event.type == .rightMouseDown {
            // The loop swallows the click that ended it, so send it on to whatever was clicked.
            NSApp.postEvent(event, atStart: true)
        }
        return .cancelled
    }

    private static func symbol<Function>(_ name: String) -> Function? {
        let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        return dlsym(defaultHandle, name).map { unsafeBitCast($0, to: Function.self) }
    }

    static func log(_ message: String) {
        #if DEBUG
        print("[ServicesAPI] \(message)")
        #endif
    }
}

/// The preference that decides when services in a context menu collapse into a submenu.
///
/// AppKit collapses them once there are *at least* the stored number, so "allow 4" is stored as 5.
/// It reads the value once per process, which is why running apps need a restart.
enum ContextMenuLimit {
    static let unlimited = 100_000
    private static let key = "NSServicesMinimumItemCountForContextSubmenu" as CFString
    private static let systemDefault = 4

    static func load() -> Int {
        let value = CFPreferencesCopyValue(key, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard let stored = value as? Int else { return systemDefault }
        return stored > unlimited ? unlimited : max(0, stored - 1)
    }

    static func save(_ limit: Int) {
        let value = limit == systemDefault ? nil : (limit + 1) as CFNumber
        CFPreferencesSetValue(key, value, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        PrivateServicesAPI.log("context menu limit = \(limit)")
    }
}
