import AppKit
import ApplicationServices
import Carbon.HIToolbox
import ServiceManagement

// 滚轮语音 · 本地中键映射。没有录音、网络、剪贴板或全局键盘监听。
let weTypeID = "com.tencent.inputmethod.wetype"
let bareModifiers: CGEventFlags = [.maskShift,.maskControl,.maskAlternate,.maskCommand,.maskSecondaryFn]
let kinds: [CGEventType] = [.otherMouseDown,.otherMouseUp,.otherMouseDragged]
let mouseMask = kinds.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }

enum Decision { case pass, consume, shortcut }
struct Wheel {
    var origin: CGPoint?
    var moved = false
    mutating func handle(_ kind: CGEventType, _ button: Int64, _ flags: CGEventFlags,
                         _ point: CGPoint, allowed: Bool) -> Decision {
        guard button == 2 else { return .pass }
        let plain = flags.intersection(bareModifiers).isEmpty
        if kind == .otherMouseDown {
            origin = allowed && plain ? point : nil
            moved = false
            return origin == nil ? .pass : .consume
        }
        guard let start = origin, kind == .otherMouseUp || kind == .otherMouseDragged else { return .pass }
        if hypot(point.x - start.x, point.y - start.y) > 15 { moved = true }
        if kind == .otherMouseDragged { return .consume }
        origin = nil
        return allowed && plain && !moved ? .shortcut : .consume
    }
}

// 用与物理按键一致的顺序产生一次 Fn + 空格，不改变微信输入法设置。
func shortcutEvents(_ flags: CGEventFlags) -> [CGEvent] {
    guard let source = CGEventSource(stateID: .hidSystemState) else { return [] }
    source.localEventsSuppressionInterval = 0
    let base = flags.intersection(.maskAlphaShift)
    let fn = CGKeyCode(kVK_Function), space = CGKeyCode(kVK_Space)
    var events = [CGEvent]()
    for (key, down) in [(fn,true),(space,true),(space,false),(fn,false)] {
        guard let event = CGEvent(keyboardEventSource:source, virtualKey:key, keyDown:down) else {return []}
        if key == fn { event.type = .flagsChanged }
        event.flags = (key == fn && !down) ? base : base.union(.maskSecondaryFn)
        events.append(event)
    }
    return events
}

let sender = DispatchQueue(label:"local.wheelvoice.shortcut",qos:.userInteractive)
func trigger(_ flags: CGEventFlags) {
    sender.async {
        guard CGEventSource.flagsState(.hidSystemState).intersection(bareModifiers).isEmpty,
              !IsSecureEventInputEnabled() else { return }
        let events = shortcutEvents(flags)
        for (i,event) in events.enumerated() {
            if i > 0 { usleep(i == 2 ? 25000 : 18000) }
            event.post(tap:.cghidEventTap)
        }
    }
}

func dryRun() {
    var wheel = Wheel()
    func push(_ kind:CGEventType, _ n:Int64 = 2, _ mods:CGEventFlags = [],
              _ x:CGFloat = 0, _ enabled:Bool = true) -> Decision {
        wheel.handle(kind,n,mods,CGPoint(x:x,y:0),allowed:enabled)
    }
    for n:Int64 in [0,1,3,4] {
        precondition(push(.otherMouseDown,n) == .pass)
        precondition(push(.otherMouseUp,n) == .pass)
    }
    for f:CGEventFlags in [.maskShift,.maskCommand,.maskAlternate,.maskControl,.maskSecondaryFn] {
        precondition(push(.otherMouseDown,2,f) == .pass)
        precondition(push(.otherMouseUp) == .pass)
    }
    for k:CGEventType in [.scrollWheel,.leftMouseDown,.rightMouseDown,.keyDown,.flagsChanged] {
        precondition(mouseMask & (1 << k.rawValue) == 0)
        precondition(push(k) == .pass)
    }
    precondition(push(.otherMouseDown,2,[],0,false) == .pass)
    precondition(push(.otherMouseUp) == .pass)
    precondition(push(.otherMouseDown) == .consume)
    precondition(push(.otherMouseDragged,2,[],40) == .consume)
    precondition(push(.otherMouseUp) == .consume)
    for _ in 0..<2 {
        precondition(push(.otherMouseDown) == .consume)
        precondition(push(.otherMouseUp,2,[],3) == .shortcut)
        precondition(push(.otherMouseUp) == .pass)
    }
    for f:CGEventFlags in [[],.maskAlphaShift] {
        let events = shortcutEvents(f)
        precondition(events.map{$0.getIntegerValueField(.keyboardEventKeycode)} == [63,49,49,63])
        precondition(events.map{$0.type} == [.flagsChanged,.keyDown,.keyUp,.flagsChanged])
        precondition(events.map{$0.flags.contains(.maskSecondaryFn)} == [true,true,true,false])
        precondition(events.last?.flags == f)
    }
    print("PASS: middle press/release, bounce, modifiers, pass-through, drag cancellation, inactive state, Fn+Space (63/49/49/63), Caps Lock. No events posted.")
}

func eventCallback(_ proxy:CGEventTapProxy, _ kind:CGEventType, _ event:CGEvent,
                   _ ref:UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    let original = Unmanaged.passUnretained(event)
    guard let ref else { return original }
    let owner = Unmanaged<WheelVoice>.fromOpaque(ref).takeUnretainedValue()
    if kind == .tapDisabledByTimeout || kind == .tapDisabledByUserInput {
        owner.wheel = Wheel()
        if let tap = owner.tap, !owner.paused && kind == .tapDisabledByTimeout {
            CGEvent.tapEnable(tap:tap,enable:true)
        }
        return original
    }
    let number = event.getIntegerValueField(.mouseEventButtonNumber)
    guard number == 2 else { return original }
    let allowed = !owner.paused && owner.hasWeType && !IsSecureEventInputEnabled()
    switch owner.wheel.handle(kind,number,event.flags,event.location,allowed:allowed) {
    case .pass: return original
    case .consume: return nil
    case .shortcut:
        trigger(event.flags)
        return nil
    }
}

final class WheelVoice: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    var wheel = Wheel()
    var tap: CFMachPort?
    var tapSource: CFRunLoopSource?
    var paused = false
    var hasWeType = false
    var timer:Timer?
    var status:NSStatusItem!
    let menu = NSMenu()
    let pauseItem = NSMenuItem(title:"暂停中键映射",action:#selector(toggle),keyEquivalent:"")
    let loginItem = NSMenuItem(title:"登录时启动",action:#selector(toggleLogin),keyEquivalent:"")
    let header = NSTextField(labelWithString:"")
    let note = NSTextField(wrappingLabelWithString:"")
    let state = NSTextField(labelWithString:"")
    let test = NSTextField()
    let action = NSButton()
    let reveal = NSButton()
    let quit = NSButton()
    var window:NSWindow!
    var lastState = ""
    var requested = false
    var ready:Bool { tap != nil && !paused && hasWeType }

    func applicationDidFinishLaunching(_ notification:Notification) {
        status = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        status.menu = menu
        menu.delegate = self
        menu.addItem(withTitle:"打开滚轮语音…",action:#selector(show),keyEquivalent:"").target = self
        menu.addItem(pauseItem)
        menu.addItem(loginItem)
        menu.addItem(.separator())
        menu.addItem(withTitle:"查看源代码", action:#selector(sourceCode),keyEquivalent:"").target = self
        menu.addItem(withTitle:"退出滚轮语音",action:#selector(terminate),keyEquivalent:"q").target = self
        pauseItem.target = self
        loginItem.target = self
        createWindow()
        refresh()
        if !ready || !UserDefaults.standard.bool(forKey:"onboarded") { show() }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,NSWorkspace.didWakeNotification] {
            center.addObserver(self,selector:#selector(refresh),name:name,object:nil)
        }
        schedule()
    }
    func applicationWillTerminate(_ notification:Notification) { detach() }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        show()
        return true
    }
    func menuWillOpen(_ menu:NSMenu) {
        refresh()
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        pauseItem.isEnabled = paused || tap != nil
        pauseItem.title = paused ? "恢复中键映射" : "暂停中键映射"
    }
    func attach() {
        guard tap == nil, !paused, hasWeType else { return }
        guard let port = CGEvent.tapCreate(tap:.cgSessionEventTap,place:.headInsertEventTap,
                options:.defaultTap,eventsOfInterest:mouseMask,callback:eventCallback,
                userInfo:Unmanaged.passUnretained(self).toOpaque()) else { return }
        guard let src = CFMachPortCreateRunLoopSource(nil,port,0) else { CFMachPortInvalidate(port);return }
        tap = port
        tapSource = src
        CFRunLoopAddSource(CFRunLoopGetMain(),src,.commonModes)
        CGEvent.tapEnable(tap:port,enable:true)
    }
    func detach() {
        if let port = tap { CGEvent.tapEnable(tap:port,enable:false); CFMachPortInvalidate(port) }
        if let src = tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(),src,.commonModes) }
        tap = nil
        tapSource = nil
        wheel = Wheel()
    }
    func schedule() {
        timer?.invalidate()
        let delay:TimeInterval = ready || paused || !window.isVisible ? 12 : 1.5
        timer = Timer.scheduledTimer(withTimeInterval:delay,repeats:false) { [weak self] _ in
            self?.refresh()
            self?.schedule()
        }
        timer?.tolerance = delay * 0.2
    }
    @objc func refresh() {
        hasWeType = NSRunningApplication.runningApplications(withBundleIdentifier:weTypeID).contains{!$0.isTerminated}
        let access = CGPreflightPostEventAccess()
        if !access || !hasWeType || paused { if tap != nil { detach() } }
        else {
            if let port = tap, !CFMachPortIsValid(port) || !CGEvent.tapIsEnabled(tap:port) { detach() }
            attach()
        }
        let mode = paused ? "paused" : (!hasWeType ? "ime" : (!access ? "permission" : (ready ? "ready" : "retry")))
        guard lastState != mode else {return}
        lastState = mode
        let symbol = ready ? "mic.fill" : (paused ? "pause.circle" : "mic.badge.plus")
        status.button?.image = NSImage(systemSymbolName:symbol,accessibilityDescription:"滚轮语音") ?? NSImage(systemSymbolName:"mic",accessibilityDescription:"滚轮语音")
        status.button?.image?.isTemplate = true
        test.isHidden = !ready
        reveal.isHidden = mode != "permission" && mode != "retry"
        state.textColor = ready ? .systemGreen : .secondaryLabelColor
        header.stringValue = "微信输入法语音快捷键"
        action.title = "打开系统设置…"
        switch mode {
        case "ready":
            state.stringValue = "已就绪   ·   单按中键  →  fn + 空格"
            note.stringValue = "点进下方输入框，按一下滚轮开始说话，再按一下结束。\n微信输入法中请启用 fn + 空格和「快捷键全局生效」。\n上下滚动不变。按住 Option 再点滚轮可保留中键原功能。"
            action.title = "收起到菜单栏"
            if window.isKeyWindow { window.makeFirstResponder(test) }
            if window.isVisible { UserDefaults.standard.set(true,forKey:"onboarded") }
        case "paused":
            state.stringValue = "已暂停"
            note.stringValue = "已恢复鼠标中键原来的功能。你可以随时从菜单栏重新启用。"
            action.title = "恢复中键映射"
        case "ime":
            state.stringValue = "等待微信输入法"
            note.stringValue = "请先安装并切换到 Mac 版微信输入法，单独安装微信聊天应用无法使用此功能。\n\n打开微信输入法设置，前往「语音输入」，将「启动语音输入」设为 fn + 空格，并打开「快捷键全局生效」。"
            action.title = "重新检查"
        case "retry":
            state.stringValue = "尚未接入鼠标中键"
            note.stringValue = "macOS 尚未允许拦截中键。如果刚刚授权，请退出并重新打开滚轮语音。"
        default:
            state.stringValue = "等待系统授权   ·   中键仍保持原功能"
            let whereTo = ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion:27,minorVersion:3,patchVersion:0)) ? "系统与 App 保护覆盖" : "辅助功能"
            note.stringValue = "在「隐私与安全」的「\(whereTo)」中点「+」添加「滚轮语音」。已授权仍未生效时，请退出并重新打开。\n\n全局改键的系统控制权限范围较广，请确认信任后再授权。本工具只将中键转换为 fn + 空格，不录音、不联网。语音由微信输入法处理。"
        }
        status.button?.toolTip = "滚轮语音  ·  " + state.stringValue
    }
    @objc func show() {
        refresh()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        if ready {
            window.makeFirstResponder(test)
            UserDefaults.standard.set(true,forKey:"onboarded")
        }
        schedule()
    }
    @objc func proceed() {
        refresh()
        if ready {window.close();return}
        if paused {toggle();return}
        if lastState == "ime" { return }
        if !requested {
            requested = true
            if !CGPreflightPostEventAccess() { _ = CGRequestPostEventAccess() }
        }
        if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        schedule()
    }
    @objc func locate() { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
    @objc func sourceCode() {
        if let url = Bundle.main.url(forResource:"Source",withExtension:"txt") { NSWorkspace.shared.open(url) }
    }
    @objc func terminate(){ NSApp.terminate(nil) }
    @objc func toggle() { paused.toggle(); refresh(); schedule() }
    @objc func toggleLogin() {
        let app = SMAppService.mainApp
        do {
            if app.status == .enabled { try app.unregister() }
            else if app.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            else { try app.register() }
        } catch { NSAlert(error:error).runModal() }
    }
    func windowWillClose(_ notification:Notification) { test.stringValue = "" }
    func createWindow(){
        window = NSWindow(contentRect:NSRect(x:0,y:0,width:478,height:294),
                          styleMask:[.titled,.closable],backing:.buffered,defer:false)
        window.title = "滚轮语音"
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.center()
        let view = window.contentView!
        let icon = NSImageView(image:NSApp.applicationIconImage)
        icon.frame = NSRect(x:22,y:205,width:66,height:66)
        view.addSubview(icon)
        header.frame = NSRect(x:99,y:237,width:355,height:29)
        header.font = .systemFont(ofSize:21,weight:.semibold)
        state.frame = NSRect(x:100,y:212,width:350,height:21)
        state.font = .systemFont(ofSize:13,weight:.medium)
        note.frame = NSRect(x:28,y:71,width:422,height:119)
        note.font = .systemFont(ofSize:14)
        note.textColor = .labelColor
        note.maximumNumberOfLines = 7
        test.frame = NSRect(x:28,y:89,width:422,height:34)
        test.placeholderString = "在这里试说一句话，关闭窗口后清空"
        test.font = .systemFont(ofSize:15)
        test.bezelStyle = .roundedBezel
        test.focusRingType = .default
        test.isHidden = true
        [header,state,note,test].forEach{view.addSubview($0)}
        func button(_ b:NSButton,_ t:String,_ x:CGFloat,_ w:CGFloat,_ act:Selector) {
            b.frame = NSRect(x:x,y:20,width:w,height:36)
            b.title = t
            b.bezelStyle = .rounded
            b.target = self
            b.action = act
            view.addSubview(b)
        }
        button(quit,"退出",21,72,#selector(terminate))
        button(reveal,"在访达中显示",176,124,#selector(locate))
        button(action,"打开系统设置…",306,150,#selector(proceed))
        action.bezelColor = .controlAccentColor
    }
}

if CommandLine.arguments.contains("--self-test") { dryRun() }
else {
    let app = NSApplication.shared
    let delegate = WheelVoice()
    app.setActivationPolicy(.accessory)
    app.delegate = delegate
    app.run()
}
