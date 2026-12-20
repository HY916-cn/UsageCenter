import AppKit
import SwiftUI
import UsageCenterCore

@MainActor
final class WindowPolicyCoordinator {
    static let shared = WindowPolicyCoordinator()
    private var openWindowCount = 0

    func windowDidOpen() {
        openWindowCount += 1
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func windowDidClose() {
        openWindowCount = max(0, openWindowCount - 1)
        if openWindowCount == 0 {
            NSApplication.shared.setActivationPolicy(.accessory)
        }
    }
}

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let store: UsageCenterStore
    private let onOpenHistory: (ProviderID) -> Void
    private var isTrackedOpen = false

    init(store: UsageCenterStore, onOpenHistory: @escaping (ProviderID) -> Void) {
        self.store = store
        self.onOpenHistory = onOpenHistory
        super.init()
    }

    func show() {
        if !isTrackedOpen {
            isTrackedOpen = true
            WindowPolicyCoordinator.shared.windowDidOpen()
        }

        if let existing = window {
            store.refreshLaunchAtLoginStatus()
            existing.makeKeyAndOrderFront(nil)
            NSApplication.shared.activate(ignoringOtherApps: true)
            return
        }

        let rootView = SettingsWindowView(store: store, onOpenHistory: onOpenHistory)
        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = [.minSize]
        let win = NSWindow(contentViewController: hosting)
        win.title = "UsageCenter 设置"
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        win.appearance = NSAppearance(named: .darkAqua)
        win.minSize = NSSize(width: 900, height: 640)
        win.setContentSize(NSSize(width: 960, height: 720))
        win.center()
        win.isReleasedWhenClosed = false
        win.delegate = self
        self.window = win

        store.refreshLaunchAtLoginStatus()
        win.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        if isTrackedOpen {
            isTrackedOpen = false
            WindowPolicyCoordinator.shared.windowDidClose()
        }
    }
}

@MainActor
final class HistoryWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let store: UsageCenterStore
    private var isTrackedOpen = false

    init(store: UsageCenterStore) {
        self.store = store
        super.init()
    }

    func show(for provider: ProviderID) {
        store.historyProvider = provider
        store.historyWindowID = store.defaultHistoryWindowID(for: provider)
        store.reloadHistoryMetadata()

        if !isTrackedOpen {
            isTrackedOpen = true
            WindowPolicyCoordinator.shared.windowDidOpen()
        }

        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApplication.shared.activate(ignoringOtherApps: true)
            return
        }

        let rootView = UsageHistoryWindowView(store: store)
        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = [.minSize]
        let win = NSWindow(contentViewController: hosting)
        win.title = "用量历史"
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        win.collectionBehavior.insert(.fullScreenPrimary)
        win.appearance = NSAppearance(named: .darkAqua)
        win.setContentSize(NSSize(width: 940, height: 840))
        win.minSize = NSSize(width: 780, height: 640)
        win.center()
        win.isReleasedWhenClosed = false
        win.delegate = self
        self.window = win

        win.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        if isTrackedOpen {
            isTrackedOpen = false
            WindowPolicyCoordinator.shared.windowDidClose()
        }
    }
}

@MainActor
final class UsageCenterAppDelegate: NSObject, NSApplicationDelegate {
    private var store: UsageCenterStore?
    private var statusBarController: StatusBarController?
    private var settingsController: SettingsWindowController?
    private var historyController: HistoryWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.accessory)
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
            ?? Bundle.main.url(forResource: "UsageCenter_UsageCenter", withExtension: "bundle")
                .flatMap({ Bundle(url: $0)?.url(forResource: "AppIcon", withExtension: "icns") }),
           let iconImage = NSImage(contentsOf: iconURL) {
            NSApplication.shared.applicationIconImage = iconImage
        }
        installMainMenuForShortcuts()

        let store = UsageCenterStore()
        let history = HistoryWindowController(store: store)
        let settings = SettingsWindowController(store: store) { provider in
            history.show(for: provider)
        }
        let statusBar = StatusBarController(
            store: store,
            onOpenSettings: { settings.show() },
            onOpenHistory: { provider in history.show(for: provider) }
        )

        self.store = store
        self.historyController = history
        self.settingsController = settings
        self.statusBarController = statusBar
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsController?.show()
        return true
    }

    private func installMainMenuForShortcuts() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "退出 UsageCenter", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApplication.shared.mainMenu = mainMenu
    }
}

@main
struct UsageCenterMain {
    static func main() {
        if CommandLine.arguments.contains("--self-check") {
            runSelfCheckAndExit()
        }
        let app = NSApplication.shared
        let delegate = MainActor.assumeIsolated {
            UsageCenterAppDelegate()
        }
        app.delegate = delegate
        app.run()
    }

    private static func runSelfCheckAndExit() -> Never {
        do {
            // 1. Verify White SVG Icons
            for p in ProviderID.allCases {
                let img = BrandIconRenderer.whiteIcon(for: p, size: 16)
                precondition(img.size.width == 16 && !img.representations.isEmpty, "Missing SVG for \(p)")
            }

            // 2. Verify Slot Coordinate Resolution & Fixed Non-Moving Geometry Across Value Changes
            let nowCheck = Date()
            for style in SegmentDisplayStyle.allCases {
                var prefs = UsageCenterPreferences()
                prefs.globalStyle = style

                let loadingSnaps: [ProviderID: ProviderSnapshot] = Dictionary(uniqueKeysWithValues: ProviderID.allCases.map {
                    ($0, ProviderSnapshot(provider: $0, isLoading: true))
                })
                let singleDigitSnaps: [ProviderID: ProviderSnapshot] = [
                    .claude: ProviderSnapshot(provider: .claude, windows: [
                        QuotaWindow(id: "c5", title: "5小时", kind: .fiveHour, usedPercent: 93, durationMinutes: 300, resetsAt: nowCheck.addingTimeInterval(1800)),
                        QuotaWindow(id: "c7", title: "每周", kind: .weekly, usedPercent: 99, durationMinutes: 10_080, resetsAt: nowCheck.addingTimeInterval(86_400))
                    ], isLoading: false),
                    .chatgpt: ProviderSnapshot(provider: .chatgpt, windows: [
                        QuotaWindow(id: "g5", title: "5小时", kind: .fiveHour, usedPercent: 95, durationMinutes: 300, resetsAt: nowCheck.addingTimeInterval(3600)),
                        QuotaWindow(id: "g7", title: "每周", kind: .weekly, usedPercent: 91, durationMinutes: 10_080, resetsAt: nowCheck.addingTimeInterval(90_000))
                    ], isLoading: false),
                    .antigravity: ProviderSnapshot(provider: .antigravity, windows: [
                        QuotaWindow(id: "a5", title: "5小时", kind: .fiveHour, usedPercent: 98, durationMinutes: 300, resetsAt: nowCheck.addingTimeInterval(600)),
                        QuotaWindow(id: "a7", title: "每周", kind: .weekly, usedPercent: 96, durationMinutes: 10_080, resetsAt: nowCheck.addingTimeInterval(50_000))
                    ], isLoading: false),
                    .deepseek: ProviderSnapshot(provider: .deepseek, balances: [
                        DeepSeekBalanceItem(currency: "CNY", totalBalance: "3.20", grantedBalance: "0.00", toppedUpBalance: "3.20")
                    ], isAvailable: true, isLoading: false)
                ]
                let tripleDigitSnaps: [ProviderID: ProviderSnapshot] = [
                    .claude: ProviderSnapshot(provider: .claude, windows: [
                        QuotaWindow(id: "c5", title: "5小时", kind: .fiveHour, usedPercent: 0, durationMinutes: 300, resetsAt: nowCheck.addingTimeInterval(17_900)),
                        QuotaWindow(id: "c7", title: "每周", kind: .weekly, usedPercent: 0, durationMinutes: 10_080, resetsAt: nowCheck.addingTimeInterval(600_000))
                    ], isLoading: false),
                    .chatgpt: ProviderSnapshot(provider: .chatgpt, windows: [
                        QuotaWindow(id: "g5", title: "5小时", kind: .fiveHour, usedPercent: 0, durationMinutes: 300, resetsAt: nowCheck.addingTimeInterval(17_900)),
                        QuotaWindow(id: "g7", title: "每周", kind: .weekly, usedPercent: 0, durationMinutes: 10_080, resetsAt: nowCheck.addingTimeInterval(600_000))
                    ], isLoading: false),
                    .antigravity: ProviderSnapshot(provider: .antigravity, windows: [
                        QuotaWindow(id: "a5", title: "5小时", kind: .fiveHour, usedPercent: 0, durationMinutes: 300, resetsAt: nowCheck.addingTimeInterval(17_900)),
                        QuotaWindow(id: "a7", title: "每周", kind: .weekly, usedPercent: 0, durationMinutes: 10_080, resetsAt: nowCheck.addingTimeInterval(600_000))
                    ], isLoading: false),
                    .deepseek: ProviderSnapshot(provider: .deepseek, balances: [
                        DeepSeekBalanceItem(currency: "CNY", totalBalance: "1288.45", grantedBalance: "0.00", toppedUpBalance: "1288.45")
                    ], isAvailable: true, isLoading: false)
                ]

                let framesLoading = MainActor.assumeIsolated { () -> [NSRect] in
                    let v = CompositeStatusBarView(frame: .zero)
                    _ = v.update(preferences: prefs, snapshots: loadingSnaps, selectedProvider: nil)
                    return v.slots.map(\.frame)
                }
                let framesSingle = MainActor.assumeIsolated { () -> [NSRect] in
                    let v = CompositeStatusBarView(frame: .zero)
                    _ = v.update(preferences: prefs, snapshots: singleDigitSnaps, selectedProvider: nil)
                    return v.slots.map(\.frame)
                }
                let framesTriple = MainActor.assumeIsolated { () -> [NSRect] in
                    let v = CompositeStatusBarView(frame: .zero)
                    _ = v.update(preferences: prefs, snapshots: tripleDigitSnaps, selectedProvider: nil)
                    for slot in v.slots {
                        let resolved = v.resolveSlot(atLocalX: slot.frame.midX)?.provider
                        precondition(resolved == slot.provider, "Slot hit mismatch for \(slot.provider)")
                    }
                    return v.slots.map(\.frame)
                }

                precondition(framesLoading == framesSingle && framesSingle == framesTriple, "Slot frames shifted in style \(style)")
            }
            print("[OK] White SVG icons, fixed non-moving widths across all 4 styles, & exact X-coordinate resolution verified")

            // 3. Verify History Multi-Cycle, Zero-Sample Live Cycle Synthesis, & Token Aggregation Analytics
            let now = Date()
            let liveWin = QuotaWindow(id: "claude-week", title: "每周配额", kind: .weekly, usedPercent: 1, durationMinutes: 10_080, resetsAt: now.addingTimeInterval(3 * 86_400))
            let singleCycleSeries = HistoryAnalytics.buildQuotaSeries(
                samples: [],
                mode: .currentCycle,
                calendarUnit: .week,
                calendarOffset: 0,
                activeWindow: liveWin,
                isBalance: false,
                now: now
            )
            precondition(singleCycleSeries != nil && singleCycleSeries!.points.count >= 2, "Expected expanded inline history series from live window")
            let samplePts = [
                QuotaHistoryPoint(provider: .chatgpt, windowID: "w", windowTitle: "周", durationMinutes: 10_080, timestamp: now.addingTimeInterval(-3600 * 10), remainingPercent: 90, resetsAt: now.addingTimeInterval(3600 * 50)),
                QuotaHistoryPoint(provider: .chatgpt, windowID: "w", windowTitle: "周", durationMinutes: 10_080, timestamp: now, remainingPercent: 76, resetsAt: now.addingTimeInterval(3600 * 40))
            ]
            let series = HistoryAnalytics.buildQuotaSeries(
                samples: samplePts,
                mode: .currentCycle,
                calendarUnit: .week,
                calendarOffset: 0,
                activeWindow: nil,
                isBalance: false,
                now: now
            )
            precondition(series != nil && series!.observedConsumedPercent >= 14)

            // Verify epoch-zero reset_time filtering & unused 100% sliding-window stability
            let zeroResetWin = QuotaWindow(
                id: "agy-3p-weekly",
                title: "每周配额",
                kind: .weekly,
                usedPercent: 0,
                durationMinutes: 10_080,
                resetsAt: Date(timeIntervalSince1970: 0),
                resetRawText: "1970-01-01T00:00:00Z"
            )
            precondition(zeroResetWin.resetsAt == nil && zeroResetWin.resetRawText == nil, "Epoch-zero reset must be normalized to nil")
            precondition(zeroResetWin.remainingTimePercent(at: now) == 100.0, "Unstarted window must report 100% remaining time")
            var dualPrefs = UsageCenterPreferences()
            dualPrefs.globalStyle = .dualBars
            let unstartedLayout = StatusSegmentRenderer.buildLayout(
                config: ProviderSectionConfig(provider: .claude, windowVisibility: .weeklyOnly),
                snapshot: ProviderSnapshot(provider: .claude, windows: [zeroResetWin], isLoading: false),
                preferences: dualPrefs,
                now: now
            )
            precondition(unstartedLayout.units.first?.quotaPercent == 100.0 && unstartedLayout.units.first?.timePercent == 100.0, "Unstarted window must fill both quota and time bars to 100%")
            let slidingUnusedSamples: [QuotaHistoryPoint] = (0..<40).map { idx in
                let sampleTime = now.addingTimeInterval(Double(idx - 40) * 900)
                let slidingReset = idx < 35 ? sampleTime.addingTimeInterval(7 * 86_400) : Date(timeIntervalSince1970: 0)
                return QuotaHistoryPoint(
                    provider: .antigravity,
                    windowID: "agy-3p-weekly",
                    windowTitle: "每周配额",
                    durationMinutes: 10_080,
                    timestamp: sampleTime,
                    remainingPercent: 100,
                    resetsAt: slidingReset
                )
            }
            let unusedSeries = HistoryAnalytics.buildQuotaSeries(
                samples: slidingUnusedSamples,
                mode: .currentCycle,
                calendarUnit: .week,
                calendarOffset: 0,
                activeWindow: zeroResetWin,
                isBalance: false,
                now: now
            )
            precondition(unusedSeries != nil && unusedSeries!.idealSegments.isEmpty && Set(unusedSeries!.points.map(\.cycleID)).count == 1, "Unused 100% sliding window must stay in a single cycle without fake ideal lines")

            // Verify quota reset + transient stale-replica flap filtering + non-overlapping cycles
            let flapSamples: [QuotaHistoryPoint] = [
                QuotaHistoryPoint(provider: .antigravity, windowID: "agy-gemini-weekly", windowTitle: "周", durationMinutes: 10_080, timestamp: now.addingTimeInterval(-7200), remainingPercent: 53, resetsAt: now.addingTimeInterval(5 * 86_400)),
                QuotaHistoryPoint(provider: .antigravity, windowID: "agy-gemini-weekly", windowTitle: "周", durationMinutes: 10_080, timestamp: now.addingTimeInterval(-3600), remainingPercent: 100, resetsAt: now.addingTimeInterval(7 * 86_400 - 3600)),
                QuotaHistoryPoint(provider: .antigravity, windowID: "agy-gemini-weekly", windowTitle: "周", durationMinutes: 10_080, timestamp: now.addingTimeInterval(-3500), remainingPercent: 53, resetsAt: now.addingTimeInterval(5 * 86_400)),
                QuotaHistoryPoint(provider: .antigravity, windowID: "agy-gemini-weekly", windowTitle: "周", durationMinutes: 10_080, timestamp: now.addingTimeInterval(-3400), remainingPercent: 100, resetsAt: now.addingTimeInterval(7 * 86_400 - 3400)),
                QuotaHistoryPoint(provider: .antigravity, windowID: "agy-gemini-weekly", windowTitle: "周", durationMinutes: 10_080, timestamp: now.addingTimeInterval(-600), remainingPercent: 95, resetsAt: now.addingTimeInterval(7 * 86_400 - 600))
            ]
            let curResetSeries = HistoryAnalytics.buildQuotaSeries(
                samples: flapSamples,
                mode: .currentCycle,
                calendarUnit: .week,
                calendarOffset: 0,
                activeWindow: QuotaWindow(id: "agy-gemini-weekly", title: "周", kind: .weekly, usedPercent: 5, durationMinutes: 10_080, resetsAt: now.addingTimeInterval(7 * 86_400 - 600)),
                isBalance: false,
                now: now
            )
            precondition(curResetSeries != nil && curResetSeries!.observedConsumedPercent == 5 && !curResetSeries!.points.contains(where: { $0.value == 53 }), "Current cycle after reset must exclude pre-reset and stale-flap 53% points")

            let histResetSeries = HistoryAnalytics.buildQuotaSeries(
                samples: flapSamples,
                mode: .days7,
                calendarUnit: .week,
                calendarOffset: 0,
                activeWindow: QuotaWindow(id: "agy-gemini-weekly", title: "周", kind: .weekly, usedPercent: 5, durationMinutes: 10_080, resetsAt: now.addingTimeInterval(7 * 86_400 - 600)),
                isBalance: false,
                now: now
            )
            precondition(histResetSeries != nil && Set(histResetSeries!.points.map(\.cycleID)).count == 2, "7-day view across one real reset with flaps must produce exactly 2 clean cycles")

            // Verify HTML 502 / <meta charset="utf-8"> gateway error pages are rejected by DeepSeekCLIParser
            let badGatewayHTML = Data("<html><head><meta charset=\"utf-8\"><title>502 Bad Gateway</title></head><body>502</body></html>".utf8)
            var rejectedHTML = false
            do {
                _ = try DeepSeekCLIParser.parseBalanceOutput(badGatewayHTML)
            } catch {
                rejectedHTML = true
            }
            precondition(rejectedHTML, "DeepSeekCLIParser must reject HTML 502 error pages")

            // Verify Claude CLI 2.1.341+ weekly line with "· day X of 7 · resets ..." and logged-out detection
            let claudeSample = """
            Current session: 15% used
            Current week (all models): 42% used · day 3 of 7 · resets Dec 20 at 1pm (Asia/Shanghai)
            Current week (Fable): 5% used · resets Dec 20 at 1pm (Asia/Shanghai)
            """
            let claudeSnap = try! ClaudeCLIParser.parseUsageOutput(
                Data(claudeSample.utf8),
                authInfo: ClaudeCLIParser.AuthInfo(loggedIn: true, subscriptionType: "team", authMethod: "claude.ai"),
                referenceDate: now
            )
            let claudePair = claudeSnap.resolvedWindows(antigravityGroup: .auto)
            precondition(claudePair.fiveHour?.usedPercent == 15 && claudePair.weekly?.usedPercent == 42 && claudePair.weekly?.resetsAt != nil, "Claude parser must match 'Current week (all models)' with intermediate 'day X of 7' segment")

            var caughtLoggedOut = false
            do {
                _ = try ClaudeCLIParser.parseUsageOutput(
                    Data("Estimated cost:        $0.0000\nUsage:                 0 input, 0 output".utf8),
                    authInfo: ClaudeCLIParser.AuthInfo(loggedIn: false, subscriptionType: nil, authMethod: "none"),
                    referenceDate: now
                )
            } catch CLIParserError.unauthenticated {
                caughtLoggedOut = true
            } catch {}
            precondition(caughtLoggedOut, "Claude parser must surface unauthenticated error when authInfo.loggedIn is false")

            // Verify plan name mappings, missing-5h hiding, and CLI error warning state
            precondition(CodexCLIParser.formatPlanDisplayName("prolite") == "Pro 5x", "prolite must map to Pro 5x")
            precondition(CodexCLIParser.formatPlanDisplayName("pro") == "Pro 20x", "pro must map to Pro 20x")
            precondition(CodexCLIParser.formatPlanDisplayName("plus") == "Plus", "plus must map to Plus")
            precondition(ClaudeCLIParser.formatSubscriptionDisplayName("max_5x") == "Max 5x", "max_5x must map to Max 5x")
            precondition(ClaudeCLIParser.formatSubscriptionDisplayName("max_20x") == "Max 20x", "max_20x must map to Max 20x")

            let weeklyOnlySnap = ProviderSnapshot(
                provider: .chatgpt,
                accountLabel: "ChatGPT Pro 5x",
                windows: [QuotaWindow(id: "codex-primary", title: "每周配额", kind: .weekly, usedPercent: 10, durationMinutes: 10_080, resetsAt: now.addingTimeInterval(3 * 86_400))],
                isLoading: false
            )
            let weeklyOnlyLayout = StatusSegmentRenderer.buildLayout(
                config: ProviderSectionConfig(provider: .chatgpt, windowVisibility: .both),
                snapshot: weeklyOnlySnap,
                preferences: UsageCenterPreferences(),
                now: now
            )
            precondition(weeklyOnlyLayout.units.count == 1 && weeklyOnlyLayout.units[0].captionText == "7d", "Missing 5h window must be hidden in menu bar")

            let failedCLISnap = ProviderSnapshot(provider: .claude, isLoading: false, errorMessage: "CLI unavailable")
            let failedLayout = StatusSegmentRenderer.buildLayout(
                config: ProviderSectionConfig(provider: .claude, windowVisibility: .both),
                snapshot: failedCLISnap,
                preferences: UsageCenterPreferences(),
                now: now
            )
            precondition(failedLayout.isError && failedLayout.units.allSatisfy { $0.attention == .warning }, "Failed CLI fetch must render yellow warning state")

            // Verify chart zoom & pan domain clamping math
            let fullDom = now.addingTimeInterval(-7 * 86_400)...now
            let zoomed = MainActor.assumeIsolated { UsageCenterStore.computeZoomedDomain(current: nil, full: fullDom, factor: 0.5) }
            precondition(zoomed != nil && zoomed!.lowerBound >= fullDom.lowerBound && zoomed!.upperBound <= fullDom.upperBound, "Zoomed domain must stay within full bounds")
            let pannedLeft = MainActor.assumeIsolated { UsageCenterStore.computePannedDomain(current: zoomed!, full: fullDom, direction: -10.0) }
            precondition(pannedLeft.lowerBound == fullDom.lowerBound && pannedLeft.upperBound > pannedLeft.lowerBound, "Panned domain must clamp cleanly to left bound")
            let zoomedOut = MainActor.assumeIsolated { UsageCenterStore.computeZoomedDomain(current: zoomed, full: fullDom, factor: 3.0) }
            precondition(zoomedOut == nil, "Zooming out past full span must reset to nil (1.0x)")
            print("[OK] Multi-cycle history analytics, plan mapping, missing-5h hiding, CLI warning, chart zoom/pan, & Claude 2.1.341+ parsing verified")
        }

        // 4. Live CLI + DSH Check
        let semaphore = DispatchSemaphore(value: 0)
        Task {
            let prefs = UsageCenterPreferences()
            for provider in ProviderID.allCases {
                do {
                    let snap = try await ProviderUsageFetcher.fetch(provider: provider, preferences: prefs)
                    if provider == .deepseek {
                        let item = snap.preferredBalance(currencyPreference: "AUTO")
                        print("[LIVE OK] DeepSeek (\(snap.accountLabel ?? "-")): \(item?.formattedTotal ?? "N/A")")
                    } else {
                        let pair = snap.resolvedWindows(antigravityGroup: .auto)
                        let s5 = pair.fiveHour.map { "5h \($0.remainingPercent)%" } ?? "-"
                        let s7 = pair.weekly.map { "7d \($0.remainingPercent)%" } ?? "-"
                        print("[LIVE OK] \(provider.displayName): \(s5), \(s7)")
                    }
                } catch {
                    print("[LIVE ERR] \(provider.displayName): \(error.localizedDescription)")
                }
            }
            semaphore.signal()
        }
        semaphore.wait()
        exit(0)
    }
}
