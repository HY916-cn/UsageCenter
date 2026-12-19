import AppKit
import SwiftUI
import UsageCenterCore

/// Native macOS 27 Liquid Glass Settings Window with guaranteed single-click sidebar navigation.
struct SettingsWindowView: View {
    @ObservedObject var store: UsageCenterStore
    let onOpenHistory: (ProviderID) -> Void

    var body: some View {
        ZStack {
            HistoryBackdrop()

            HStack(spacing: 16) {
                sidebarRail
                detailPanel
            }
            .padding(.horizontal, 18)
            .padding(.top, 38)
            .padding(.bottom, 18)
        }
        .frame(minWidth: 900, idealWidth: 960, minHeight: 640, idealHeight: 720)
        .applyDarkLiquidGlassTheme()
        .onAppear {
            store.refreshLaunchAtLoginStatus()
            store.refreshDSHLoginStatus()
            store.reloadHistoryMetadata()
        }
        .alert("确认清空本地历史？", isPresented: $store.showsClearHistoryAlert) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) {
                store.clearHistory()
            }
        } message: {
            Text("已记录的配额和余额历史将无法恢复。")
        }
    }

    // MARK: - Interactive Liquid Glass Sidebar Rail

    private var sidebarRail: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 9) {
                UsageCenterAppIconView(size: 24)
                Text("UsageCenter")
                    .font(.headline)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)

            ForEach(SettingsCategory.allCases) { category in
                let isSelected = (store.selectedSettingsCategory == category)
                Button {
                    store.selectedSettingsCategory = category
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: category.symbol)
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 18)
                        Text(category.title)
                            .font(.subheadline.weight(isSelected ? .semibold : .regular))
                        Spacer()
                    }
                    .foregroundStyle(isSelected ? .white : .white.opacity(0.72))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.white.opacity(0.16))
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            Spacer()
        }
        .padding(10)
        .frame(width: 204)
        .frame(maxHeight: .infinity)
        .liquidGlassSurface(cornerRadius: 20)
    }

    // MARK: - Detail Panel

    private var detailPanel: some View {
        ScrollView {
            GlassEffectContainer(spacing: 16) {
                VStack(alignment: .leading, spacing: 16) {
                    if let msg = store.statusBannerMessage {
                        HStack {
                            Label(msg, systemImage: "info.circle.fill")
                                .font(.caption)
                            Spacer()
                            Button("关闭") { store.statusBannerMessage = nil }
                                .buttonStyle(.plain)
                                .font(.caption.weight(.semibold))
                        }
                        .padding(12)
                        .liquidGlassSurface(cornerRadius: 14)
                    }

                    switch store.selectedSettingsCategory {
                    case .menuAndPopover:
                        menuAndPopoverPage
                    case .cliAndAccounts:
                        cliAndAccountsPage
                    case .general:
                        generalPage
                    case .notifications:
                        notificationsPage
                    case .history:
                        historyPage
                    case .developer:
                        developerPage
                    case .about:
                        aboutPage
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 1. Menu Bar & Popover

    @ViewBuilder
    private var menuAndPopoverPage: some View {
        glassCard("实时预览") {
            let previewImg = StatusSegmentRenderer.renderCompositePreviewImage(
                preferences: store.preferences,
                snapshots: store.snapshots
            )
            HStack {
                Spacer(minLength: 8)
                Image(nsImage: previewImg)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(maxWidth: previewImg.size.width, maxHeight: previewImg.size.height)
                Spacer(minLength: 8)
            }
            .frame(minHeight: 40)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        }

        glassCard("菜单栏样式") {
            settingDropdownRow(
                "默认样式",
                selection: $store.preferences.globalStyle,
                choices: SegmentDisplayStyle.allCases.map { DropdownChoice(title: $0.localizedName, value: $0) }
            )
            settingDropdownRow(
                "百分比模式",
                selection: $store.preferences.percentMode,
                choices: QuotaPercentMode.allCases.map { DropdownChoice(title: $0.localizedName, value: $0) }
            )
            settingDropdownRow(
                "下标内容",
                selection: $store.preferences.timeDisplayMode,
                choices: TimeDisplayMode.allCases.map { DropdownChoice(title: $0.localizedName, value: $0) }
            )
            HStack(spacing: 24) {
                Toggle("显示分隔竖线", isOn: $store.preferences.showsDividers)
                Toggle("等宽数字", isOn: $store.preferences.monospacedDigits)
            }
            .font(.subheadline)
            .padding(.top, 2)
        }

        glassCard("各部分显示与顺序") {
            ForEach(Array(store.preferences.sections.enumerated()), id: \.element.provider) { idx, section in
                if idx > 0 {
                    Divider().overlay(Color.white.opacity(0.12))
                }
                providerRow(section: section, index: idx, total: store.preferences.sections.count)
            }
        }

        glassCard("弹窗模块与顺序") {
            ForEach(Array(store.preferences.popoverSections.enumerated()), id: \.element.id) { idx, kind in
                HStack(spacing: 10) {
                    Toggle(
                        kind.localizedName,
                        isOn: Binding(
                            get: { store.preferences.isPopoverSectionVisible(kind) },
                            set: { store.preferences.setPopoverSection(kind, visible: $0) }
                        )
                    )
                    Spacer()
                    Button {
                        store.preferences.movePopoverSection(kind, by: -1)
                    } label: {
                        Image(systemName: "arrow.up")
                    }
                    .buttonStyle(.borderless)
                    .disabled(idx == 0)

                    Button {
                        store.preferences.movePopoverSection(kind, by: 1)
                    } label: {
                        Image(systemName: "arrow.down")
                    }
                    .buttonStyle(.borderless)
                    .disabled(idx >= store.preferences.popoverSections.count - 1)
                }
            }

            HStack {
                Button("恢复默认设置") {
                    store.restoreDefaultPreferences()
                }
                .buttonStyle(.glass)
                Spacer()
            }
            .padding(.top, 4)
        }
    }

    private func providerRow(section: ProviderSectionConfig, index: Int, total: Int) -> some View {
        let provider = section.provider
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                BrandBadgeView(provider: provider, size: 15)
                Text(provider.displayName)
                    .font(.subheadline.weight(.semibold))

                Spacer()

                Button {
                    store.preferences.moveSection(provider, by: -1)
                } label: {
                    Image(systemName: "arrow.up")
                }
                .buttonStyle(.borderless)
                .disabled(index == 0)

                Button {
                    store.preferences.moveSection(provider, by: 1)
                } label: {
                    Image(systemName: "arrow.down")
                }
                .buttonStyle(.borderless)
                .disabled(index >= total - 1)

                Toggle("", isOn: Binding(
                    get: { section.isEnabled },
                    set: { val in store.preferences.updateSection(provider) { $0.isEnabled = val } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }

            if section.isEnabled {
                let styleChoices: [DropdownChoice<SegmentDisplayStyle?>] =
                    [DropdownChoice(title: "跟随全局", value: nil)]
                    + SegmentDisplayStyle.allCases.map { DropdownChoice(title: $0.localizedName, value: Optional($0)) }

                HStack(spacing: 14) {
                    inlineSubControl(
                        label: "样式",
                        labelWidth: 30,
                        dropdownWidth: 138,
                        selection: Binding<SegmentDisplayStyle?>(
                            get: { section.styleOverride },
                            set: { val in store.preferences.updateSection(provider) { $0.styleOverride = val } }
                        ),
                        choices: styleChoices
                    )

                    if provider.isQuotaProvider {
                        inlineSubControl(
                            label: "窗口",
                            labelWidth: 30,
                            dropdownWidth: 116,
                            selection: Binding(
                                get: { section.windowVisibility },
                                set: { val in store.preferences.updateSection(provider) { $0.windowVisibility = val } }
                            ),
                            choices: WindowVisibilityMode.allCases.map { DropdownChoice(title: $0.localizedName, value: $0) }
                        )
                    } else {
                        inlineSubControl(
                            label: "币种",
                            labelWidth: 30,
                            dropdownWidth: 116,
                            selection: $store.preferences.deepSeekCurrencyPreference,
                            choices: [
                                DropdownChoice(title: "自动", value: "AUTO"),
                                DropdownChoice(title: "CNY", value: "CNY"),
                                DropdownChoice(title: "USD", value: "USD")
                            ]
                        )
                    }

                    if provider == .antigravity {
                        inlineSubControl(
                            label: "模型组",
                            labelWidth: 42,
                            dropdownWidth: 138,
                            selection: $store.preferences.antigravityGroup,
                            choices: AntigravityGroupPreference.allCases.map { DropdownChoice(title: $0.localizedName, value: $0) }
                        )
                    }

                    Spacer(minLength: 0)
                }
                .padding(.leading, 25)
            }
        }
        .padding(.vertical, 3)
    }

    // MARK: - 2. CLI & Accounts

    @ViewBuilder
    private var cliAndAccountsPage: some View {
        glassCard("DeepSeek (DSH 本地账户)") {
            HStack {
                Text("登录状态")
                    .foregroundStyle(.white.opacity(0.75))
                Spacer()
                if store.hasDSHLocalLogin {
                    Label("已读取 ~/.dsh/.credentials.yaml", systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                } else {
                    Label("未检测到 DSH 登录", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(CodexPalette.warningYellow)
                }
            }

            if let bal = store.snapshot(for: .deepseek).preferredBalance(currencyPreference: store.preferences.deepSeekCurrencyPreference) {
                HStack {
                    Text("当前余额")
                        .foregroundStyle(.white.opacity(0.75))
                    Spacer()
                    Text("\(bal.formattedTotal)（充值 \(bal.formattedToppedUp) / 赠送 \(bal.formattedGranted)）")
                        .font(.subheadline.monospacedDigit())
                }
            }

            HStack {
                Button("刷新 DSH 额度") {
                    Task { await store.refresh(provider: .deepseek) }
                }
                .buttonStyle(.glass)
                Spacer()
            }
        }

        glassCard("本地 CLI 路径") {
            ForEach([ProviderID.claude, .chatgpt, .antigravity]) { provider in
                let detected = store.detectedCLIPath(for: provider)
                let cfg = store.preferences.config(for: provider)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        BrandBadgeView(provider: provider, size: 14)
                        Text(provider.displayName)
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        if let detected {
                            Text(detected)
                                .font(.caption.monospaced())
                                .foregroundStyle(.green)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        } else {
                            Text("未找到 \(provider.defaultBinaryName)")
                                .font(.caption)
                                .foregroundStyle(CodexPalette.warningYellow)
                        }
                        Button("刷新") {
                            Task { await store.refresh(provider: provider) }
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                    }

                    TextField(
                        "自定义路径（留空自动检测）",
                        text: Binding(
                            get: { cfg.customCLIPath },
                            set: { val in store.preferences.updateSection(provider) { $0.customCLIPath = val } }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(.caption.monospaced())
                }
                .padding(.vertical, 4)
            }
        }

        glassCard("备用 DeepSeek Key / CLI") {
            HStack(spacing: 8) {
                SecureField("备用 API Key（未登录 DSH 时生效）", text: $store.deepSeekAPIKeyInput)
                    .textFieldStyle(.roundedBorder)
                Button("保存") {
                    store.saveDeepSeekKey()
                }
                .buttonStyle(.glass)
                if store.hasStoredDeepSeekKey {
                    Button("清除") {
                        store.clearDeepSeekKey()
                    }
                    .buttonStyle(.glass)
                }
            }
        }
    }

    // MARK: - 3. General

    private var generalPage: some View {
        glassCard("刷新与启动") {
            settingDropdownRow(
                "后台刷新频率",
                selection: $store.preferences.refreshIntervalSeconds,
                choices: [
                    DropdownChoice(title: "30 秒", value: 30),
                    DropdownChoice(title: "60 秒（默认）", value: 60),
                    DropdownChoice(title: "2 分钟", value: 120),
                    DropdownChoice(title: "5 分钟", value: 300),
                    DropdownChoice(title: "仅手动", value: 0)
                ]
            )

            Toggle("登录 macOS 时自动启动", isOn: Binding(
                get: { store.launchAtLoginEnabled },
                set: { store.setLaunchAtLogin($0) }
            ))
        }
    }

    // MARK: - 4. Notifications

    private var notificationsPage: some View {
        glassCard("配额提醒") {
            Toggle("启用本地通知提醒", isOn: Binding(
                get: { store.preferences.notificationsEnabled },
                set: { store.setNotificationsEnabled($0) }
            ))

            Stepper(
                "低配额阈值：剩余低于 \(store.preferences.lowQuotaThreshold)%",
                value: $store.preferences.lowQuotaThreshold,
                in: 5...50,
                step: 5
            )

            Toggle("消耗超速时提醒", isOn: $store.preferences.notifyOnOverPace)
        }
    }

    // MARK: - 5. History

    private var historyPage: some View {
        glassCard("历史记录管理") {
            settingDropdownRow(
                "保留周期",
                selection: $store.preferences.historyRetention,
                choices: HistoryRetentionPolicy.allCases.map { DropdownChoice(title: $0.localizedName, value: $0) }
            )

            HStack {
                Text("存储占用")
                    .foregroundStyle(.white.opacity(0.75))
                Spacer()
                Text("\(ByteCountFormatter.string(fromByteCount: store.historyStorageBytes, countStyle: .file)) · \(store.historySamples.count) 条")
                    .monospacedDigit()
            }

            HStack(spacing: 10) {
                Button("打开用量历史") {
                    onOpenHistory(store.activeProvider)
                }
                .buttonStyle(.glass)

                Button("导出 CSV") {
                    store.exportHistoryCSVInteractive()
                }
                .buttonStyle(.glass)
                .disabled(store.historySamples.isEmpty)

                Button("清空历史") {
                    store.showsClearHistoryAlert = true
                }
                .buttonStyle(.glass)
                .disabled(store.historySamples.isEmpty)
            }
        }
    }

    // MARK: - 6. Developer

    @ViewBuilder
    private var developerPage: some View {
        glassCard("实时菜单栏预览") {
            let previewImg = StatusSegmentRenderer.renderCompositePreviewImage(
                preferences: store.preferences,
                snapshots: store.snapshots
            )
            HStack {
                Spacer(minLength: 8)
                Image(nsImage: previewImg)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(maxWidth: previewImg.size.width, maxHeight: previewImg.size.height)
                Spacer(minLength: 8)
            }
            .frame(minHeight: 40)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        }

        glassCard("菜单栏模拟测试") {
            Toggle("启用菜单栏模拟预览", isOn: $store.preferences.developerPreviewEnabled)

            settingDropdownRow(
                "模拟场景",
                selection: $store.preferences.developerPreviewScenario,
                choices: DeveloperPreviewScenario.allCases.map { DropdownChoice(title: $0.localizedName, value: $0) }
            )

            settingDropdownRow(
                "作用平台",
                selection: $store.preferences.developerPreviewTarget,
                choices: DeveloperPreviewTarget.allCases.map { DropdownChoice(title: $0.localizedName, value: $0) }
            )

            HStack {
                Text("剩余配额 \(Int(store.preferences.developerPreviewRemaining.rounded()))%")
                    .monospacedDigit()
                    .frame(width: 140, alignment: .leading)
                Slider(value: $store.preferences.developerPreviewRemaining, in: 0...100, step: 1)
            }

            HStack {
                Text("剩余时间 \(Int(store.preferences.developerPreviewTimeRemaining.rounded()))%")
                    .monospacedDigit()
                    .frame(width: 140, alignment: .leading)
                Slider(value: $store.preferences.developerPreviewTimeRemaining, in: 0...100, step: 1)
            }

            HStack {
                Text(String(format: "DeepSeek 余额 ¥%.2f", store.preferences.developerPreviewDeepSeekBalance))
                    .monospacedDigit()
                    .frame(width: 140, alignment: .leading)
                Slider(value: $store.preferences.developerPreviewDeepSeekBalance, in: 0...100, step: 0.5)
            }

            HStack(spacing: 10) {
                Button("重置模拟参数") {
                    store.resetDeveloperPreview()
                }
                .buttonStyle(.glass)

                Button("强制刷新全部平台") {
                    Task { await store.refreshAll() }
                }
                .buttonStyle(.glass)

                Button("发送测试通知") {
                    store.sendTestNotification()
                }
                .buttonStyle(.glass)
            }
        }

        glassCard("演示历史数据") {
            HStack(spacing: 10) {
                Button("生成 14 天多周期演示历史") {
                    store.generateDemoHistory()
                }
                .buttonStyle(.glass)

                Button("清空演示历史") {
                    store.clearHistory()
                }
                .buttonStyle(.glass)
            }
        }
    }

    // MARK: - 7. About

    private var aboutPage: some View {
        glassCard("关于 UsageCenter") {
            HStack(spacing: 14) {
                UsageCenterAppIconView(size: 56)

                VStack(alignment: .leading, spacing: 4) {
                    Text("UsageCenter 1.4.8")
                        .font(.title3.weight(.bold))
                    Text("Claude · ChatGPT · Antigravity · DeepSeek (DSH)")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.70))
                    Link("https://github.com/HY916-cn/UsageCenter",
                         destination: URL(string: "https://github.com/HY916-cn/UsageCenter")!)
                        .font(.caption)
                }
            }
        }
    }

    // MARK: - Card & Row Builders

    private func glassCard<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .liquidGlassSurface(cornerRadius: 20)
    }

    private func settingDropdownRow<SelectionValue: Hashable>(
        _ label: String,
        selection: Binding<SelectionValue>,
        choices: [DropdownChoice<SelectionValue>]
    ) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.85))
            Spacer()
            UniformDropdown(
                selection: selection,
                choices: choices,
                width: 228,
                height: 28
            )
        }
    }

    private func inlineSubControl<SelectionValue: Hashable>(
        label: String,
        labelWidth: CGFloat,
        dropdownWidth: CGFloat,
        selection: Binding<SelectionValue>,
        choices: [DropdownChoice<SelectionValue>]
    ) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: labelWidth, alignment: .leading)
            UniformDropdown(
                selection: selection,
                choices: choices,
                width: dropdownWidth,
                height: 25
            )
        }
    }
}
