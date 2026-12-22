import AppKit
import MetalKit
import ServiceManagement

final class DesktopPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class Wallpaper: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var renderer: EyeRenderer!
    private var canvas: MTKView!
    private let gaze = NSMenuItem(title:"瞳孔跟随鼠标",action:#selector(toggleFollow),keyEquivalent:"")
    private var w: DesktopPanel!
    private var status: NSStatusItem!
    private let toggle = NSMenuItem(title:"暂停动画", action:#selector(pauseOrResume), keyEquivalent:"")
    private let launch = NSMenuItem(title:"登录时自动启动", action:#selector(login), keyEquivalent:"")
    private let power = NSMenuItem(title:"低电量模式下暂停", action:#selector(lowPowerToggle), keyEquivalent:"")
    private let state = NSMenuItem(title:"龙瞳 · 琥珀", action:nil, keyEquivalent:"")
    private var paused = false
    private var asleep = false
    private var inactive = false
    private var suspendedByCover = false
    private var conservePower: Bool { UserDefaults.standard.bool(forKey:"ConserveOnLowPower") }
    private var launching = true
    private var keyDisplay: NSScreen? {
        NSScreen.screens.first
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        do {
            guard let url=Bundle.main.resourceURL else {throw GazeIssue.resource}
            renderer = try EyeRenderer(resources:url)
        } catch {
            NSLog("Unable to start Metal renderer %@",String(describing:error))
            NSApp.terminate(nil)
            return
        }
        renderer.following = !UserDefaults.standard.bool(forKey:"DisableGaze")

        setupMenu()
        let frame = keyDisplay?.frame ?? .zero
        w = DesktopPanel(contentRect: frame, styleMask:[.borderless,.nonactivatingPanel], backing:.buffered, defer:false)
        w.isOpaque = true
        w.title = "龙瞳 · 动态壁纸"
        w.isFloatingPanel = false
        w.isReleasedWhenClosed = false
        w.isExcludedFromWindowsMenu = true
        w.isRestorable = false
        w.hidesOnDeactivate = false
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.canHide = false
        w.collectionBehavior = [.canJoinAllSpaces,.stationary,.ignoresCycle,.fullScreenNone]
        w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 2)
        w.backgroundColor = NSColor.black
        canvas = MTKView(frame:NSRect(origin:.zero,size:frame.size),device:renderer.device)
        canvas.isPaused = true
        canvas.enableSetNeedsDisplay = false
        canvas.preferredFramesPerSecond = 60
        canvas.colorPixelFormat = .bgra8Unorm
        canvas.colorspace = CGColorSpace(name:CGColorSpace.sRGB)
        canvas.framebufferOnly = true
        canvas.autoResizeDrawable = true
        canvas.delegate = renderer
        w.contentView = canvas
        let nc = NotificationCenter.default
        nc.addObserver(self,selector:#selector(adjust),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        nc.addObserver(self,selector:#selector(occlusion),name:NSWindow.didChangeOcclusionStateNotification,object:w)
        nc.addObserver(self,selector:#selector(refresh),name:.NSProcessInfoPowerStateDidChange,object:nil)
        let dc = NSWorkspace.shared.notificationCenter
        dc.addObserver(self,selector:#selector(sleep),name:NSWorkspace.screensDidSleepNotification,object:nil)
        dc.addObserver(self,selector:#selector(wake),name:NSWorkspace.screensDidWakeNotification,object:nil)
        dc.addObserver(self,selector:#selector(inactiveSession),name:NSWorkspace.sessionDidResignActiveNotification,object:nil)
        dc.addObserver(self,selector:#selector(activeSession),name:NSWorkspace.sessionDidBecomeActiveNotification,object:nil)
        dc.addObserver(self,selector:#selector(adjust),name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
        DistributedNotificationCenter.default().addObserver(self, selector:#selector(sleep),name:NSNotification.Name("com.apple.screenIsLocked"),object:nil)
        DistributedNotificationCenter.default().addObserver(self, selector:#selector(wake),name:NSNotification.Name("com.apple.screenIsUnlocked"),object:nil)
        adjust()
        DispatchQueue.main.asyncAfter(deadline:.now()+1.5){ [weak self] in
            self?.launching = false
            self?.occlusion()
        }
        if CommandLine.arguments.contains("--check-playback") {
            for wait:Double in [0.65, 2.2, 3.3, 6.2, 25.8, 29] {
                DispatchQueue.main.asyncAfter(deadline:.now()+wait) { [weak self] in self?.diagnostic() }
            }
        }
    }
    private func diagnostic(){
        let ready = renderer.lastCompleted?.status == .completed
        let info = "desktop=\(w.isOnActiveSpace) visible=\(w.occlusionState.contains(.visible)) clickThrough=\(w.ignoresMouseEvents) pixels=\(canvas.drawableSize) follow=\(renderer.following) centered=\(renderer.atRest) pointerAccess=\(renderer.readPointer) frameCount=\(renderer.frameCount) completed=\(ready) fpsTarget=\(canvas.preferredFramesPerSecond) paused=\(canvas.isPaused)"
        print(info)
        fflush(stdout)
    }
    @objc private func toggleFollow() {
        renderer.following.toggle()
        UserDefaults.standard.set(!renderer.following,forKey:"DisableGaze")
        gaze.state = renderer.following ? .on : .off
    }
    private func setupMenu() {
        status = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        let eye = NSImage(systemSymbolName:"eye.fill",accessibilityDescription:"龙瞳动态壁纸")
        eye?.isTemplate = true
        status.button?.image = eye
        status.button?.toolTip = "龙瞳 · 琥珀"
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        state.isEnabled = false
        menu.addItem(state)
        menu.addItem(.separator())
        for entry in [gaze,toggle,power,launch] {
            entry.target = self
            menu.addItem(entry)
        }
        menu.addItem(.separator())
        for entry in [NSMenuItem(title:"在访达中显示应用",action:#selector(reveal),keyEquivalent:""),NSMenuItem(title:"退出并恢复原壁纸",action:#selector(quit),keyEquivalent:"q")]{
            entry.target = self
            menu.addItem(entry)
        }
        status.menu = menu
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        gaze.state = renderer.following ? .on : .off
        toggle.title = paused ? "继续播放" : "暂停动画"
        let loginStatus = SMAppService.mainApp.status
        launch.state = loginStatus == .enabled ? .on : .off
        launch.title = loginStatus == .requiresApproval ? "在系统设置中允许登录启动…" : "登录时自动启动"
        power.state = conservePower ? .on : .off
        state.title = "龙瞳 · 琥珀　" + (paused ? "已暂停" : (suspendedByCover || (conservePower && ProcessInfo.processInfo.isLowPowerModeEnabled)) ? "节能中" : "播放中")
    }
    @objc private func pauseOrResume(){ paused.toggle();refresh() }
    @objc private func lowPowerToggle(){ UserDefaults.standard.set(!conservePower,forKey:"ConserveOnLowPower");refresh() }
    @objc private func reveal(){NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])}
    @objc private func quit(){NSApp.terminate(nil)}
    @objc private func login(){
        do {
            switch SMAppService.mainApp.status {
            case .enabled: try SMAppService.mainApp.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default:
                try SMAppService.mainApp.register()
                if SMAppService.mainApp.status == .requiresApproval {SMAppService.openSystemSettingsLoginItems()}
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "未能更改登录项"
            alert.informativeText = "可以在系统设置的「通用」中打开「登录项与扩展」，把龙瞳壁纸加入登录时打开的应用。"
            alert.addButton(withTitle:"好")
            alert.runModal()
        }
    }
    @objc private func adjust() {
        guard let display = keyDisplay else {w.orderOut(nil);canvas.isPaused = true;return}
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        w.setFrame(display.frame,display:true)
        canvas.frame = NSRect(origin:.zero,size:display.frame.size)
        canvas.drawableSize = CGSize(width:display.frame.width*display.backingScaleFactor,height:display.frame.height*display.backingScaleFactor)
        CATransaction.commit()
        w.orderFrontRegardless()
        occlusion()
    }
    @objc private func occlusion(){
        suspendedByCover = !launching && !w.occlusionState.contains(.visible)
        refresh()
    }
    @objc private func inactiveSession(){inactive = true;refresh()}
    @objc private func activeSession(){inactive = false;adjust()}
    @objc private func sleep(){asleep = true;refresh()}
    @objc private func wake(){asleep = false;adjust()}
    @objc private func refresh(){
        let stop = paused || !w.isVisible || asleep || inactive || suspendedByCover || (conservePower && ProcessInfo.processInfo.isLowPowerModeEnabled)
        if canvas.isPaused != stop {
            if !stop {renderer.resync()}
            canvas.isPaused = stop
        }
    }
    func applicationWillTerminate(_ notification: Notification) {
        canvas?.isPaused = true
        canvas?.delegate = nil
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
        NotificationCenter.default.removeObserver(self)
    }
}
let app = NSApplication.shared
let wallpaper = Wallpaper()
app.delegate = wallpaper
app.run()
