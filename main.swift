import AppKit
import Carbon.HIToolbox
import ServiceManagement

@discardableResult
func run(_ path: String, _ args: [String]) -> (ok: Bool, out: String, err: String) {
    let p = Process(), out = Pipe(), err = Pipe()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    p.standardInput = FileHandle.nullDevice
    p.standardOutput = out
    p.standardError = err
    do { try p.run() } catch { return (false, "", error.localizedDescription) }
    let o = out.fileHandleForReading.readDataToEndOfFile()
    let e = err.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus == 0, String(decoding: o, as: UTF8.self), String(decoding: e, as: UTF8.self))
}

/// Runs a shell command as root via the standard macOS password dialog.
func runAsAdmin(_ command: String) -> (ok: Bool, out: String, err: String) {
    let quoted = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    return run("/usr/bin/osascript", ["-e", "do shell script \"\(quoted)\" with administrator privileges"])
}

/// True when sleep is disabled, nil if the state can't be read.
func readSleepDisabled() -> Bool? {
    let r = run("/usr/bin/pmset", ["-g"])
    guard r.ok else { return nil }
    for line in r.out.split(separator: "\n") {
        let f = line.split(whereSeparator: \.isWhitespace)
        if f.count >= 2, f[0] == "SleepDisabled" { return f[1] == "1" }
    }
    return false // pmset omits the line when it was never set
}

func setSleepDisabled(_ on: Bool) -> (ok: Bool, out: String, err: String) {
    let args = ["-a", "disablesleep", on ? "1" : "0"]
    let r = run("/usr/bin/sudo", ["-n", "/usr/bin/pmset"] + args)
    return r.ok ? r : runAsAdmin("/usr/bin/pmset " + args.joined(separator: " "))
}

let sudoersPath = "/etc/sudoers.d/nosleep"

/// Allows this user to run exactly the two pmset commands without a password.
func installSudoRule() -> (ok: Bool, out: String, err: String) {
    let cmd = "/usr/bin/pmset -a disablesleep"
    let rule = "#\(getuid()) ALL=(root) NOPASSWD: \(cmd) 0, \(cmd) 1"
    // The temp file lives in root-only sudoers.d so no user process can swap it after validation.
    // sudo ignores names containing a dot, so it is inert until renamed.
    return runAsAdmin("f=$(/usr/bin/mktemp /etc/sudoers.d/.nosleep.XXXXXX) && echo '\(rule)' > $f && /usr/sbin/visudo -cf $f && "
        + "/usr/sbin/chown root:wheel $f && /bin/chmod 440 $f && /bin/mv -f $f \(sudoersPath); s=$?; /bin/rm -f $f; exit $s")
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let status = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    let toggleItem = NSMenuItem(title: "", action: #selector(toggle), keyEquivalent: "s")
    let ruleItem = NSMenuItem(title: "Stop Asking for Password…", action: #selector(installRule), keyEquivalent: "")
    let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
    var hotKey: EventHotKeyRef?
    var busy = false

    func applicationDidFinishLaunching(_ n: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        toggleItem.keyEquivalentModifierMask = [.command, .shift]
        toggleItem.target = self
        ruleItem.target = self
        loginItem.target = self
        menu.addItem(status)
        menu.addItem(toggleItem)
        menu.addItem(.separator())
        menu.addItem(ruleItem)
        menu.addItem(loginItem)
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        registerHotKey()
        // On by default, but only set once so turning it off sticks.
        if !UserDefaults.standard.bool(forKey: "loginConfigured") { setLogin(true) }
        NSLog("NoSleep: login item status %d (1 = enabled)", SMAppService.mainApp.status.rawValue)
        refresh()
        // Catches changes made outside the app.
        Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func menuWillOpen(_ menu: NSMenu) {
        ruleItem.isHidden = FileManager.default.fileExists(atPath: sudoersPath)
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        refresh()
    }

    func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, ctx in
            Unmanaged<App>.fromOpaque(ctx!).takeUnretainedValue().toggle()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
        let id = EventHotKeyID(signature: 0x4E53_4C50, id: 1) // "NSLP"
        let err = RegisterEventHotKey(UInt32(kVK_ANSI_S), UInt32(cmdKey | shiftKey), id, GetApplicationEventTarget(), 0, &hotKey)
        NSLog("NoSleep: hotkey registration status %d", err)
        if err != noErr { alert("Couldn't register ⌘⇧S", "Error \(err). The menu still works.") }
    }

    func refresh() {
        DispatchQueue.global().async {
            let s = readSleepDisabled()
            DispatchQueue.main.async { self.show(s) }
        }
    }

    func show(_ disabled: Bool?) {
        let (symbol, text): (String, String)
        switch disabled {
        case true?: (symbol, text) = ("cup.and.saucer.fill", "Sleep is disabled")
        case false?: (symbol, text) = ("moon.zzz", "Sleep is allowed")
        case nil: (symbol, text) = ("questionmark.circle", "Sleep state unknown")
        }
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: text)
        item.button?.toolTip = text
        status.title = text
        toggleItem.title = disabled == true ? "Allow Sleep" : "Disable Sleep"
    }

    @objc func toggle() {
        perform {
            guard let now = readSleepDisabled() else { return (false, "", "Couldn't read the current state from pmset.") }
            return setSleepDisabled(!now)
        }
    }

    @objc func toggleLogin() { setLogin(SMAppService.mainApp.status != .enabled) }

    func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            UserDefaults.standard.set(true, forKey: "loginConfigured")
        } catch { alert("Couldn't change Launch at Login", error.localizedDescription) }
        if on, SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    @objc func installRule() { perform(installSudoRule) }

    func perform(_ work: @escaping () -> (ok: Bool, out: String, err: String)) {
        guard !busy else { return }
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let r = work()
            let s = readSleepDisabled()
            DispatchQueue.main.async {
                self.busy = false
                self.show(s)
                if !r.ok, !r.err.contains("-128") { self.alert("NoSleep failed", r.err) } // -128: cancelled
            }
        }
    }

    func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
