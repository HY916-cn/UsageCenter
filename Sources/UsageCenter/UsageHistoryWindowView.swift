import AppKit
import Charts
import SwiftUI
import UsageCenterCore

/// Detailed CodexMeter-aligned Liquid Glass Usage History Window.
struct UsageHistoryWindowView: View {
    @ObservedObject var store: UsageCenterStore

    private var activeProvider: ProviderID {
        store.historyProvider
    }

    private var snapshot: ProviderSnapshot {
        store.snapshot(for: activeProvider)
    }

    private var samples: [QuotaHistoryPoint] {
        store.windowSamples(for: activeProvider, windowID: store.historyWindowID)
    }

    private var activeWindow: QuotaWindow? {
        store.activeWindowObject(for: activeProvider, windowID: store.historyWindowID)
    }

    private var chartSeries: QuotaChartSeries? {
        let liveBal = snapshot.preferredBalance(currencyPreference: store.preferences.deepSeekCurrencyPreference)?.numericTotal
        return HistoryAnalytics.buildQuotaSeries(
            samples: samples,
            mode: store.historyMode,
            calendarUnit: store.historyCalendarUnit,
            calendarOffset: store.historyCalendarOffset,
            activeWindow: activeWindow,
            isBalance: activeProvider == .deepseek,
            liveBalance: liveBal
        )
    }

    var body: some View {
        ZStack {
            HistoryBackdrop()
            scrollBody
                .safeAreaBar(edge: .top, spacing: 0) {
                    topBar
                }
        }
        .frame(minWidth: 780, idealWidth: 940, minHeight: 660, idealHeight: 860)
        .applyDarkLiquidGlassTheme()
    }

    private var topBar: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("用量历史")
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                Text("多周期配额轨迹 · 消耗速率预测 · Token 统计")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.68))
            }

            Spacer()

            HStack(spacing: 6) {
                ForEach(ProviderID.allCases) { p in
                    let selected = (p == activeProvider)
                    Button {
                        store.historyProvider = p
                        store.historyWindowID = store.defaultHistoryWindowID(for: p)
                        store.hoveredQuotaPointID = nil
                        store.resetQuotaZoom()
                    } label: {
                        HStack(spacing: 5) {
                            BrandBadgeView(provider: p, size: 13)
                            Text(p.displayName)
                                .font(.caption.weight(selected ? .semibold : .medium))
                        }
                        .padding(.horizontal, 11)
                        .frame(height: 28)
                        .background {
                            if selected {
                                Capsule().fill(CodexPalette.chartAccent.opacity(0.28))
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(selected ? .white : .white.opacity(0.70))
                }
            }
            .padding(4)
            .glassEffect(.regular, in: .capsule)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    private var scrollBody: some View {
        ScrollView {
            GlassEffectContainer(spacing: 18) {
                VStack(alignment: .leading, spacing: 18) {
                    quotaCard

                    if let tokenActivity = store.effectiveTokenActivity() {
                        tokenCard(tokenActivity)
                    }

                    recentSamplesLogCard
                }
                .padding(.horizontal, 22)
                .padding(.top, 10)
                .padding(.bottom, 26)
            }
        }
        .onScrollPhaseChange { _, phase in
            let scrolling = phase.isScrolling
            store.isHistoryScrolling = scrolling
            if scrolling {
                if store.hoveredQuotaPointID != nil {
                    store.hoveredQuotaPointID = nil
                }
                if store.hoveredTokenDate != nil {
                    store.hoveredTokenDate = nil
                }
            }
        }
    }

    // MARK: - 1. Detailed Quota & Cycle History Card

    private var quotaCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(activeProvider == .deepseek ? "API 余额历史" : "配额历史")
                        .font(.title3.weight(.bold))
                    Text(rangeSubtitle)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.68))
                }

                Spacer()

                if activeProvider == .antigravity, snapshot.windows.count > 1 {
                    let isThirdParty = !(activeWindow?.groupName?.lowercased().contains("gemini") ?? true)
                    let currentKind: WindowKind = (activeWindow?.kind == .fiveHour) ? .fiveHour : .weekly
                    let groupWindows = snapshot.windows.filter {
                        (!(($0.groupName ?? "").lowercased().contains("gemini")) == isThirdParty)
                    }
                    let hasBothKinds = groupWindows.contains(where: { $0.kind == .fiveHour })
                        && groupWindows.contains(where: { $0.kind == .weekly })

                    HStack(spacing: 8) {
                        capsulePair(
                            items: [("Gemini", false), ("第三方", true)],
                            selected: isThirdParty
                        ) { pickThirdParty in
                            if let target = snapshot.windows.first(where: {
                                (!(($0.groupName ?? "").lowercased().contains("gemini")) == pickThirdParty) && $0.kind == currentKind
                            }) ?? snapshot.windows.first(where: {
                                !(($0.groupName ?? "").lowercased().contains("gemini")) == pickThirdParty
                            }) {
                                store.historyWindowID = target.id
                                store.hoveredQuotaPointID = nil
                                store.resetQuotaZoom()
                            }
                        }

                        if hasBothKinds {
                            capsulePair(
                                items: [("5h", WindowKind.fiveHour), ("7d", WindowKind.weekly)],
                                selected: currentKind
                            ) { pickKind in
                                if let target = snapshot.windows.first(where: {
                                    (!(($0.groupName ?? "").lowercased().contains("gemini")) == isThirdParty) && $0.kind == pickKind
                                }) ?? snapshot.windows.first(where: { $0.kind == pickKind }) {
                                    store.historyWindowID = target.id
                                    store.hoveredQuotaPointID = nil
                                    store.resetQuotaZoom()
                                }
                            }
                        }
                    }
                } else if activeProvider != .deepseek, snapshot.windows.count > 1 {
                    capsulePair(
                        items: snapshot.windows.map { (shortHistoryWindowLabel($0), $0.id) },
                        selected: store.historyWindowID ?? store.defaultHistoryWindowID(for: activeProvider) ?? ""
                    ) { pickedID in
                        store.historyWindowID = pickedID
                        store.hoveredQuotaPointID = nil
                        store.resetQuotaZoom()
                    }
                }
            }

            // 5 Range Modes (Current Cycle / 7d / 14d / 30d / Browse Calendar)
            capsuleOptionBar(
                options: HistoryQueryMode.allCases,
                selected: store.historyMode,
                title: \.localizedName
            ) { mode in
                store.historyMode = mode
                store.hoveredQuotaPointID = nil
                store.resetQuotaZoom()
            }

            if store.historyMode == .browse {
                calendarBrowserControls
            }

            if let series = chartSeries, !series.points.isEmpty {
                quotaHeadlineRow(series: series)

                quotaChartToolbar(series: series)

                interactiveQuotaChart(series: series)
                    .frame(height: store.quotaChartExpanded ? 440 : 270)

                HStack(spacing: 18) {
                    ChartLegendItem(
                        kind: .actualCurve,
                        title: series.isBalanceSeries ? "余额曲线" : "实际配额"
                    )
                    if store.quotaShowIdealLine && !series.idealSegments.isEmpty {
                        ChartLegendItem(
                            kind: .idealPace,
                            title: "理想匀速线"
                        )
                    }
                    if !series.gaps.isEmpty {
                        ChartLegendItem(
                            kind: .unrecordedGap,
                            title: "未记录区间"
                        )
                    }
                    if store.quotaShowThresholdLine && !series.isBalanceSeries {
                        HStack(spacing: 5) {
                            Rectangle()
                                .fill(CodexPalette.warningYellow.opacity(0.85))
                                .frame(width: 14, height: 1.5)
                            Text("警戒线 \(store.preferences.lowQuotaThreshold)%")
                                .foregroundStyle(.white.opacity(0.76))
                        }
                    }
                    if store.quotaShowAverageLine {
                        HStack(spacing: 5) {
                            Rectangle()
                                .fill(Color.white.opacity(0.75))
                                .frame(width: 14, height: 1.5)
                            Text("区间均值")
                                .foregroundStyle(.white.opacity(0.76))
                        }
                    }
                    Spacer()
                    if let proj = series.projectedExhaustionDate {
                        Text("按当前速率预计 \(TimeFormatting.fullDateTime(proj)) 耗尽")
                            .foregroundStyle(CodexPalette.warningYellow)
                    } else if let remProj = series.projectedRemainingAtReset {
                        Text("按当前速率预计重置时剩余 \(remProj)%")
                            .foregroundStyle(.white.opacity(0.72))
                    } else if store.quotaZoomDomain != nil {
                        Text("提示：拖拽可继续框选放大 · 双击图表还原")
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }
                .font(.caption)
            } else {
                emptyChartPlaceholder(
                    title: "暂无该区间采样记录",
                    hint: "可在「设置 → 开发者」中一键生成多周期演示曲线查看完整效果。"
                )
            }
        }
        .padding(22)
        .liquidGlassSurface(cornerRadius: 22)
    }

    private var calendarBrowserControls: some View {
        let interval = store.historyCalendarUnit.interval(offset: store.historyCalendarOffset)
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy/MM/dd"
        let rangeLabel = "\(f.string(from: interval.start)) – \(f.string(from: interval.end.addingTimeInterval(-1)))"

        return HStack(spacing: 12) {
            capsuleOptionBar(
                options: HistoryCalendarUnit.allCases,
                selected: store.historyCalendarUnit,
                title: \.localizedName
            ) { unit in
                store.historyCalendarUnit = unit
                store.historyCalendarOffset = 0
                store.resetQuotaZoom()
            }

            HStack(spacing: 8) {
                Button {
                    store.historyCalendarOffset -= 1
                    store.resetQuotaZoom()
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)

                Text(rangeLabel)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .frame(minWidth: 165)

                Button {
                    store.historyCalendarOffset = min(0, store.historyCalendarOffset + 1)
                    store.resetQuotaZoom()
                } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .disabled(store.historyCalendarOffset >= 0)

                if store.historyCalendarOffset != 0 {
                    Button("回到当前") {
                        store.historyCalendarOffset = 0
                        store.resetQuotaZoom()
                    }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(CodexPalette.chartAccentBright)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.08), in: Capsule())

            Spacer()
        }
    }

    private func quotaHeadlineRow(series: QuotaChartSeries) -> some View {
        let hoveredPoint = series.points.first { $0.id == store.hoveredQuotaPointID }
        let displayPoint = hoveredPoint ?? series.points.last

        return HStack(alignment: .lastTextBaseline, spacing: 26) {
            if series.isBalanceSeries {
                metricBlock(
                    title: hoveredPoint != nil ? "悬停时刻余额" : "当前余额",
                    value: String(format: "¥%.2f", displayPoint?.value ?? 0),
                    tint: CodexPalette.chartAccentBright
                )
            } else {
                metricBlock(
                    title: hoveredPoint != nil ? "悬停剩余配额" : "剩余配额",
                    value: "\(Int((displayPoint?.value ?? 0).rounded()))%",
                    tint: CodexPalette.chartAccentBright
                )

                let prefix = series.isLowerBoundConsumption ? "≥" : ""
                metricBlock(
                    title: "区间观测消耗",
                    value: "\(prefix)\(series.observedConsumedPercent)%",
                    tint: .white
                )

                if store.historyMode == .currentCycle {
                    if let reset = activeWindow?.resetsAt {
                        metricBlock(
                            title: "距离重置",
                            value: TimeFormatting.compactCountdown(until: reset, from: Date()),
                            tint: .white
                        )
                    } else if activeWindow?.remainingPercent == 100 {
                        metricBlock(
                            title: "距离重置",
                            value: "未开始",
                            tint: .white.opacity(0.85)
                        )
                    }
                }
            }

            if let hoveredPoint {
                metricBlock(
                    title: "采样时间",
                    value: TimeFormatting.fullDateTime(hoveredPoint.date),
                    tint: .white.opacity(0.85)
                )
            }

            Spacer()
        }
    }

    private func quotaVisibleDomain(for series: QuotaChartSeries) -> ClosedRange<Date> {
        guard let z = store.quotaZoomDomain else { return series.domain }
        let lo = max(series.domain.lowerBound, z.lowerBound)
        let hi = min(series.domain.upperBound, z.upperBound)
        return hi > lo ? (lo...hi) : series.domain
    }

    private func quotaYDomain(for series: QuotaChartSeries, visibleDomain: ClosedRange<Date>) -> ClosedRange<Double> {
        let visiblePts = series.points.filter { $0.date >= visibleDomain.lowerBound && $0.date <= visibleDomain.upperBound }
        let targetPts = visiblePts.isEmpty ? series.points : visiblePts
        if store.quotaAutoFitYAxis,
           let minVal = targetPts.map(\.value).min(),
           let maxVal = targetPts.map(\.value).max() {
            let spread = max(series.isBalanceSeries ? 1.0 : 4.0, maxVal - minVal)
            let pad = spread * 0.16
            if series.isBalanceSeries {
                let lo = max(0, minVal - pad)
                let hi = max(lo + 1.0, maxVal + pad)
                return lo...hi
            } else {
                let lo = max(0, floor(minVal - pad))
                let hi = min(100, ceil(maxVal + pad))
                return (hi > lo) ? (lo...hi) : (0...100)
            }
        }
        if series.isBalanceSeries {
            return 0...(max(10, (series.points.map(\.value).max() ?? 50) * 1.15))
        }
        return 0...100
    }

    private func quotaVisibleAverage(for series: QuotaChartSeries, visibleDomain: ClosedRange<Date>) -> Double? {
        let visiblePts = series.points.filter { $0.date >= visibleDomain.lowerBound && $0.date <= visibleDomain.upperBound }
        let targetPts = visiblePts.isEmpty ? series.points : visiblePts
        guard !targetPts.isEmpty else { return nil }
        return targetPts.map(\.value).reduce(0, +) / Double(targetPts.count)
    }

    private func quotaZoomFactor(for series: QuotaChartSeries) -> Double {
        let visible = quotaVisibleDomain(for: series)
        let fullSpan = max(1, series.domain.upperBound.timeIntervalSince(series.domain.lowerBound))
        let curSpan = max(1, visible.upperBound.timeIntervalSince(visible.lowerBound))
        return max(1.0, fullSpan / curSpan)
    }

    private func quotaChartToolbar(series: QuotaChartSeries) -> some View {
        let zoomFactor = quotaZoomFactor(for: series)
        let isZoomed = (store.quotaZoomDomain != nil)

        return HStack(spacing: 8) {
            // Zoom & Pan controls
            HStack(spacing: 2) {
                toolbarIconButton(systemName: "chevron.left", help: "向左平移", disabled: !isZoomed) {
                    store.panQuotaChart(fullDomain: series.domain, direction: -1)
                }
                toolbarIconButton(systemName: "minus.magnifyingglass", help: "缩小时间范围", disabled: !isZoomed) {
                    store.zoomQuotaChart(fullDomain: series.domain, factor: 1.6)
                }
                Button {
                    store.resetQuotaZoom()
                } label: {
                    Text(isZoomed ? String(format: "%.1fx", zoomFactor) : "1.0x")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(isZoomed ? CodexPalette.chartAccentBright : .white.opacity(0.75))
                        .frame(minWidth: 34, minHeight: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("点击重置为原始缩放")
                toolbarIconButton(systemName: "plus.magnifyingglass", help: "放大时间范围", disabled: zoomFactor >= 11.8) {
                    store.zoomQuotaChart(fullDomain: series.domain, factor: 0.625)
                }
                toolbarIconButton(systemName: "chevron.right", help: "向右平移", disabled: !isZoomed) {
                    store.panQuotaChart(fullDomain: series.domain, direction: 1)
                }
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Color.white.opacity(0.08), in: Capsule())

            // Curve style toggle (Smooth vs Step)
            capsulePair(
                items: QuotaChartCurveStyle.allCases.map { ($0.localizedName, $0) },
                selected: store.quotaChartCurveStyle
            ) { style in
                store.quotaChartCurveStyle = style
            }

            // Layer & Y-Axis toggles
            toolbarToggleChip("自适应 Y 轴", isOn: store.quotaAutoFitYAxis) {
                store.quotaAutoFitYAxis.toggle()
            }
            toolbarToggleChip("采样点", isOn: store.quotaShowSampleDots) {
                store.quotaShowSampleDots.toggle()
            }
            if !series.idealSegments.isEmpty {
                toolbarToggleChip("理想线", isOn: store.quotaShowIdealLine) {
                    store.quotaShowIdealLine.toggle()
                }
            }
            if !series.isBalanceSeries {
                toolbarToggleChip("警戒线", isOn: store.quotaShowThresholdLine) {
                    store.quotaShowThresholdLine.toggle()
                }
            }
            toolbarToggleChip("均值线", isOn: store.quotaShowAverageLine) {
                store.quotaShowAverageLine.toggle()
            }

            Spacer(minLength: 4)

            // Expand height & Export PNG
            toolbarToggleChip(
                store.quotaChartExpanded ? "收起" : "大图",
                icon: store.quotaChartExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                isOn: store.quotaChartExpanded
            ) {
                store.quotaChartExpanded.toggle()
            }

            Button {
                exportQuotaChartPNG(series: series)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 10, weight: .semibold))
                    Text("PNG")
                        .font(.caption2.weight(.semibold))
                }
                .foregroundStyle(.white.opacity(0.86))
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(Color.white.opacity(0.10), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("导出当前图表为高清 PNG")
        }
    }

    private func exportQuotaChartPNG(series: QuotaChartSeries) {
        let visible = quotaVisibleDomain(for: series)
        let yDom = quotaYDomain(for: series, visibleDomain: visible)
        let avgVal = store.quotaShowAverageLine ? quotaVisibleAverage(for: series, visibleDomain: visible) : nil
        let threshold: Double? = (!series.isBalanceSeries && store.quotaShowThresholdLine)
            ? Double(store.preferences.lowQuotaThreshold) : nil

        let exportCard = VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(activeProvider.displayName) · \(series.isBalanceSeries ? "余额历史" : "配额历史")")
                    .font(.headline)
                    .foregroundStyle(.white)
                Spacer()
                Text(TimeFormatting.fullDateTime(Date()))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.65))
            }
            StaticQuotaPlotView(
                series: series,
                visibleDomain: visible,
                yDomain: yDom,
                curveStyle: store.quotaChartCurveStyle,
                showSampleDots: store.quotaShowSampleDots,
                showIdealLine: store.quotaShowIdealLine,
                thresholdPercent: threshold,
                averageValue: avgVal
            )
            .frame(width: 820, height: 320)
        }
        .padding(24)
        .background(Color(red: 0.08, green: 0.11, blue: 0.14))
        .preferredColorScheme(.dark)

        let renderer = ImageRenderer(content: exportCard)
        renderer.scale = 2.0
        guard let nsImage = renderer.nsImage,
              let tiff = nsImage.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let pngData = rep.representation(using: .png, properties: [:]) else {
            return
        }

        let panel = NSSavePanel()
        panel.nameFieldStringValue = "UsageCenter-\(activeProvider.rawValue)-Chart.png"
        if panel.runModal() == .OK, let url = panel.url {
            try? pngData.write(to: url, options: .atomic)
        }
    }

    private func interactiveQuotaChart(series: QuotaChartSeries) -> some View {
        let hoveredPoint = series.points.first { $0.id == store.hoveredQuotaPointID }
        let visibleDomain = quotaVisibleDomain(for: series)
        let yDomain = quotaYDomain(for: series, visibleDomain: visibleDomain)
        let avgVal = store.quotaShowAverageLine ? quotaVisibleAverage(for: series, visibleDomain: visibleDomain) : nil
        let threshold: Double? = (!series.isBalanceSeries && store.quotaShowThresholdLine)
            ? Double(store.preferences.lowQuotaThreshold) : nil

        return StaticQuotaPlotView(
            series: series,
            visibleDomain: visibleDomain,
            yDomain: yDomain,
            curveStyle: store.quotaChartCurveStyle,
            showSampleDots: store.quotaShowSampleDots,
            showIdealLine: store.quotaShowIdealLine,
            thresholdPercent: threshold,
            averageValue: avgVal
        )
        .equatable()
        .chartOverlay { proxy in
            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let location):
                                guard !store.isHistoryScrolling,
                                      store.quotaDragRange == nil,
                                      let plotAnchor = proxy.plotFrame else { return }
                                let plotRect = geo[plotAnchor]
                                guard plotRect.contains(location) else {
                                    if store.hoveredQuotaPointID != nil {
                                        store.hoveredQuotaPointID = nil
                                    }
                                    return
                                }
                                let relX = location.x - plotRect.minX
                                if let hoveredDate: Date = proxy.value(atX: relX) {
                                    let visiblePts = series.points.filter {
                                        $0.date >= visibleDomain.lowerBound && $0.date <= visibleDomain.upperBound
                                    }
                                    let searchPool = visiblePts.isEmpty ? series.points : visiblePts
                                    let nearestID = searchPool.min {
                                        abs($0.date.timeIntervalSince(hoveredDate)) < abs($1.date.timeIntervalSince(hoveredDate))
                                    }?.id
                                    if store.hoveredQuotaPointID != nearestID {
                                        store.hoveredQuotaPointID = nearestID
                                    }
                                }
                            case .ended:
                                if store.hoveredQuotaPointID != nil {
                                    store.hoveredQuotaPointID = nil
                                }
                            }
                        }
                        .gesture(
                            DragGesture(minimumDistance: 8)
                                .onChanged { value in
                                    guard let plotAnchor = proxy.plotFrame else { return }
                                    let plotRect = geo[plotAnchor]
                                    let startRelX = min(max(0, value.startLocation.x - plotRect.minX), plotRect.width)
                                    let curRelX = min(max(0, value.location.x - plotRect.minX), plotRect.width)
                                    if let d1: Date = proxy.value(atX: startRelX),
                                       let d2: Date = proxy.value(atX: curRelX) {
                                        let lo = min(d1, d2)
                                        let hi = max(d1, d2)
                                        if hi > lo {
                                            store.hoveredQuotaPointID = nil
                                            store.quotaDragRange = lo...hi
                                        }
                                    }
                                }
                                .onEnded { _ in
                                    if let range = store.quotaDragRange {
                                        store.applyQuotaBrushZoom(range, fullDomain: series.domain)
                                    }
                                    store.quotaDragRange = nil
                                }
                        )
                        .onTapGesture(count: 2) {
                            store.resetQuotaZoom()
                        }

                    // Active brush-to-zoom selection band + delta summary
                    if let dragRange = store.quotaDragRange,
                       let plotAnchor = proxy.plotFrame,
                       let rawX1 = proxy.position(forX: dragRange.lowerBound),
                       let rawX2 = proxy.position(forX: dragRange.upperBound) {
                        let plotRect = geo[plotAnchor]
                        let x1 = plotRect.minX + min(rawX1, rawX2)
                        let x2 = plotRect.minX + max(rawX1, rawX2)
                        let selW = max(2, x2 - x1)

                        Rectangle()
                            .fill(CodexPalette.chartAccent.opacity(0.22))
                            .overlay(
                                Rectangle()
                                    .strokeBorder(CodexPalette.chartAccentBright.opacity(0.75), lineWidth: 1)
                            )
                            .frame(width: selW, height: plotRect.height)
                            .position(x: x1 + selW / 2, y: plotRect.midY)
                            .allowsHitTesting(false)

                        let ptsInSel = series.points.filter {
                            $0.date >= dragRange.lowerBound && $0.date <= dragRange.upperBound
                        }
                        let deltaText: String = {
                            if let first = ptsInSel.first, let last = ptsInSel.last, ptsInSel.count >= 2 {
                                let diff = last.value - first.value
                                let sign = diff > 0 ? "+" : ""
                                return series.isBalanceSeries
                                    ? String(format: "Δ %@¥%.2f", sign, diff)
                                    : String(format: "Δ %@%d%%", sign, Int(diff.rounded()))
                            }
                            return "松开以放大"
                        }()

                        Text(deltaText)
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.68), in: Capsule())
                            .position(
                                x: min(max(plotRect.minX + 46, x1 + selW / 2), plotRect.maxX - 46),
                                y: plotRect.minY + 16
                            )
                            .allowsHitTesting(false)
                    }

                    if let hoveredPoint,
                       store.quotaDragRange == nil,
                       let plotAnchor = proxy.plotFrame,
                       let px = proxy.position(forX: hoveredPoint.date),
                       let py = proxy.position(forY: hoveredPoint.value) {
                        let plotRect = geo[plotAnchor]
                        let xPos = plotRect.minX + px
                        let yPos = plotRect.minY + py

                        if xPos >= plotRect.minX && xPos <= plotRect.maxX {
                            Path { path in
                                path.move(to: CGPoint(x: xPos, y: plotRect.minY))
                                path.addLine(to: CGPoint(x: xPos, y: plotRect.maxY))
                            }
                            .stroke(Color.white.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            .allowsHitTesting(false)

                            Circle()
                                .fill(Color.white)
                                .frame(width: 8.5, height: 8.5)
                                .position(x: xPos, y: min(max(plotRect.minY, yPos), plotRect.maxY))
                                .allowsHitTesting(false)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 2. Detailed Token Activity Card (7d / 30d / 90d / 1y Weekly / All Monthly)

    private func tokenCard(_ activity: TokenActivitySnapshot) -> some View {
        let bars = HistoryAnalytics.aggregateTokens(
            dailyBuckets: activity.dailyBuckets,
            range: store.tokenRange
        )
        let totalInRange = bars.reduce(0) { $0 + $1.tokens }
        let peakBar = bars.max { $0.tokens < $1.tokens }
        let latestBar = bars.last
        let hoveredBar = bars.first { $0.bucketDate == store.hoveredTokenDate }

        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Token 活动 (ChatGPT / Codex)")
                        .font(.title3.weight(.bold))
                    Text(store.tokenRange == .year1 ? "按周聚合统计" : (store.tokenRange == .all ? "按月聚合统计" : "每日消耗统计"))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.68))
                }
                Spacer()
                if let streak = activity.currentStreakDays, streak > 0 {
                    Text("连续活跃 \(streak) 天")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(CodexPalette.chartAccentBright)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(CodexPalette.chartAccent.opacity(0.18), in: Capsule())
                }
            }

            capsuleOptionBar(
                options: TokenHistoryRange.allCases,
                selected: store.tokenRange,
                title: \.localizedName
            ) { r in
                store.tokenRange = r
                store.hoveredTokenDate = nil
                store.resetTokenZoom()
            }

            HStack(alignment: .lastTextBaseline, spacing: 26) {
                if let hoveredBar {
                    metricBlock(
                        title: "悬停周期 (\(hoveredBar.label))",
                        value: CompactTokenFormatter.format(hoveredBar.tokens),
                        tint: CodexPalette.chartAccentBright
                    )
                } else {
                    metricBlock(
                        title: "\(store.tokenRange.localizedName)总计",
                        value: CompactTokenFormatter.format(totalInRange),
                        tint: CodexPalette.chartAccentBright
                    )
                }

                if let latestBar {
                    metricBlock(
                        title: "最新周期",
                        value: CompactTokenFormatter.format(latestBar.tokens),
                        tint: .white
                    )
                }

                if let peakBar {
                    metricBlock(
                        title: "峰值 (\(peakBar.label))",
                        value: CompactTokenFormatter.format(peakBar.tokens),
                        tint: .white
                    )
                }

                if let lifetime = activity.lifetimeTokens {
                    metricBlock(
                        title: "历史累计",
                        value: CompactTokenFormatter.format(lifetime),
                        tint: .white.opacity(0.85)
                    )
                }

                Spacer()
            }

            if !bars.isEmpty {
                let calUnit = HistoryAnalytics.tokenCalendarComponent(for: store.tokenRange)
                let fullDomain = HistoryAnalytics.tokenDomain(for: store.tokenRange, bars: bars)
                let visibleDomain: ClosedRange<Date> = {
                    guard let z = store.tokenZoomDomain else { return fullDomain }
                    let lo = max(fullDomain.lowerBound, z.lowerBound)
                    let hi = min(fullDomain.upperBound, z.upperBound)
                    return hi > lo ? (lo...hi) : fullDomain
                }()
                let fullSpan = max(1, fullDomain.upperBound.timeIntervalSince(fullDomain.lowerBound))
                let curSpan = max(1, visibleDomain.upperBound.timeIntervalSince(visibleDomain.lowerBound))
                let tokenZoomFactor = max(1.0, fullSpan / curSpan)
                let isTokenZoomed = (store.tokenZoomDomain != nil)

                let visibleBars = bars.filter {
                    let m = bucketMidpoint(for: $0.bucketDate, unit: calUnit)
                    return m >= visibleDomain.lowerBound && m <= visibleDomain.upperBound
                }
                let avgPool = visibleBars.isEmpty ? bars : visibleBars
                let avgTokens: Double? = store.tokenShowAverageLine && !avgPool.isEmpty
                    ? Double(avgPool.reduce(0) { $0 + $1.tokens }) / Double(avgPool.count)
                    : nil
                let trendPoints: [TokenTrendPoint] = store.tokenShowTrendLine
                    ? computeMovingAverageTrend(bars: bars, unit: calUnit, windowSize: 7)
                    : []

                let barRatio: CGFloat = switch store.tokenRange {
                case .days7: 0.46
                case .days30: 0.72
                case .days90: 0.76
                case .year1: 0.72
                case .all: 0.54
                }

                HStack(spacing: 8) {
                    HStack(spacing: 2) {
                        toolbarIconButton(systemName: "chevron.left", help: "向左平移", disabled: !isTokenZoomed) {
                            store.panTokenChart(fullDomain: fullDomain, direction: -1)
                        }
                        toolbarIconButton(systemName: "minus.magnifyingglass", help: "缩小时间范围", disabled: !isTokenZoomed) {
                            store.zoomTokenChart(fullDomain: fullDomain, factor: 1.6)
                        }
                        Button {
                            store.resetTokenZoom()
                        } label: {
                            Text(isTokenZoomed ? String(format: "%.1fx", tokenZoomFactor) : "1.0x")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(isTokenZoomed ? CodexPalette.chartAccentBright : .white.opacity(0.75))
                                .frame(minWidth: 34, minHeight: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("点击重置缩放")
                        toolbarIconButton(systemName: "plus.magnifyingglass", help: "放大时间范围", disabled: tokenZoomFactor >= 11.8) {
                            store.zoomTokenChart(fullDomain: fullDomain, factor: 0.625)
                        }
                        toolbarIconButton(systemName: "chevron.right", help: "向右平移", disabled: !isTokenZoomed) {
                            store.panTokenChart(fullDomain: fullDomain, direction: 1)
                        }
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.08), in: Capsule())

                    toolbarToggleChip("均值线", isOn: store.tokenShowAverageLine) {
                        store.tokenShowAverageLine.toggle()
                    }
                    toolbarToggleChip("趋势线", isOn: store.tokenShowTrendLine) {
                        store.tokenShowTrendLine.toggle()
                    }

                    if let avgTokens {
                        Text("均值 \(CompactTokenFormatter.format(Int64(avgTokens.rounded())))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.65))
                    }

                    Spacer(minLength: 4)

                    toolbarToggleChip(
                        store.tokenChartExpanded ? "收起" : "大图",
                        icon: store.tokenChartExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                        isOn: store.tokenChartExpanded
                    ) {
                        store.tokenChartExpanded.toggle()
                    }
                }

                StaticTokenBarsPlotView(
                    bars: bars,
                    calUnit: calUnit,
                    domain: visibleDomain,
                    barRatio: barRatio,
                    averageTokens: avgTokens,
                    trendPoints: trendPoints
                )
                .equatable()
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        ZStack(alignment: .topLeading) {
                            Rectangle()
                                .fill(.clear)
                                .contentShape(Rectangle())
                                .onContinuousHover { phase in
                                    switch phase {
                                    case .active(let loc):
                                        guard !store.isHistoryScrolling,
                                              let plotAnchor = proxy.plotFrame else { return }
                                        let plotRect = geo[plotAnchor]
                                        guard plotRect.contains(loc) else {
                                            if store.hoveredTokenDate != nil {
                                                store.hoveredTokenDate = nil
                                            }
                                            return
                                        }
                                        if let d: Date = proxy.value(atX: loc.x - plotRect.minX) {
                                            let nearestDate = avgPool.min {
                                                let m1 = bucketMidpoint(for: $0.bucketDate, unit: calUnit)
                                                let m2 = bucketMidpoint(for: $1.bucketDate, unit: calUnit)
                                                return abs(m1.timeIntervalSince(d)) < abs(m2.timeIntervalSince(d))
                                            }?.bucketDate
                                            if store.hoveredTokenDate != nearestDate {
                                                store.hoveredTokenDate = nearestDate
                                            }
                                        }
                                    case .ended:
                                        if store.hoveredTokenDate != nil {
                                            store.hoveredTokenDate = nil
                                        }
                                    }
                                }
                                .onTapGesture(count: 2) {
                                    store.resetTokenZoom()
                                }

                            if let hoveredBar,
                               let plotAnchor = proxy.plotFrame,
                               let px = proxy.position(forX: bucketMidpoint(for: hoveredBar.bucketDate, unit: calUnit)) {
                                let plotRect = geo[plotAnchor]
                                let xPos = plotRect.minX + px
                                if xPos >= plotRect.minX && xPos <= plotRect.maxX {
                                    Path { path in
                                        path.move(to: CGPoint(x: xPos, y: plotRect.minY))
                                        path.addLine(to: CGPoint(x: xPos, y: plotRect.maxY))
                                    }
                                    .stroke(Color.white.opacity(0.65), style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                                    .allowsHitTesting(false)
                                }
                            }
                        }
                    }
                }
                .frame(height: store.tokenChartExpanded ? 360 : 224)
            }
        }
        .padding(22)
        .liquidGlassSurface(cornerRadius: 22)
    }

    // MARK: - 3. Recent Sample Log & CSV Export Card

    private var recentSamplesLogCard: some View {
        let recent = Array(samples.suffix(8).reversed())

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("最近采样明细与导出")
                        .font(.headline)
                    Text("存储占用 \(ByteCountFormatter.string(fromByteCount: store.historyStorageBytes, countStyle: .file)) · 共 \(store.historySamples.count) 条记录")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.68))
                }
                Spacer()
                Button("导出 CSV") {
                    store.exportHistoryCSVInteractive()
                }
                .buttonStyle(.glass)
            }

            if !recent.isEmpty {
                VStack(spacing: 6) {
                    ForEach(recent) { item in
                        HStack {
                            Text(TimeFormatting.fullDateTime(item.timestamp))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.white.opacity(0.75))
                            Text(item.windowTitle)
                                .font(.caption)
                                .foregroundStyle(.white)
                            Spacer()
                            if let bal = item.balanceAmount {
                                Text(String(format: "¥%.2f", bal))
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(CodexPalette.chartAccentBright)
                            } else {
                                Text("剩余 \(item.remainingPercent)%")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(CodexPalette.chartAccentBright)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
        .padding(20)
        .liquidGlassSurface(cornerRadius: 22)
    }

    // MARK: - Shared Helpers

    private func toolbarIconButton(
        systemName: String,
        help: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(disabled ? .white.opacity(0.28) : .white.opacity(0.86))
                .frame(width: 24, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(help)
    }

    private func toolbarToggleChip(
        _ title: String,
        icon: String? = nil,
        isOn: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 9.5, weight: .semibold))
                }
                Text(title)
                    .font(.caption2.weight(isOn ? .semibold : .regular))
            }
            .foregroundStyle(isOn ? .white : .white.opacity(0.68))
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(
                isOn ? CodexPalette.chartAccent.opacity(0.32) : Color.white.opacity(0.08),
                in: Capsule()
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func computeMovingAverageTrend(
        bars: [AggregatedTokenBar],
        unit: Calendar.Component,
        windowSize: Int
    ) -> [TokenTrendPoint] {
        guard bars.count >= 2 else { return [] }
        let span = max(2, min(windowSize, bars.count))
        return bars.indices.map { idx in
            let lo = max(0, idx - span + 1)
            let slice = bars[lo...idx]
            let avg = Double(slice.reduce(0) { $0 + $1.tokens }) / Double(slice.count)
            return TokenTrendPoint(
                id: bars[idx].id,
                date: bucketMidpoint(for: bars[idx].bucketDate, unit: unit),
                value: avg
            )
        }
    }

    private func bucketMidpoint(for date: Date, unit: Calendar.Component) -> Date {
        guard let iv = Calendar.current.dateInterval(of: unit, for: date) else { return date }
        return iv.start.addingTimeInterval(iv.duration / 2)
    }

    private func shortHistoryWindowLabel(_ win: QuotaWindow) -> String {
        switch win.kind {
        case .fiveHour:
            return "5h"
        case .weekly:
            return "7d"
        case .other:
            if let open = win.title.firstIndex(of: "("),
               let close = win.title.lastIndex(of: ")"),
               open < close {
                return String(win.title[win.title.index(after: open)..<close])
            }
            if let grp = win.groupName, !grp.isEmpty {
                let short = grp
                    .replacingOccurrences(of: "GPT-5.3-Codex-", with: "", options: .caseInsensitive)
                    .replacingOccurrences(of: " models", with: "", options: .caseInsensitive)
                return win.durationMinutes == 300 ? "\(short) 5h" : "\(short) 7d"
            }
            return win.title
        }
    }

    private func capsulePair<Value: Equatable>(
        items: [(String, Value)],
        selected: Value,
        onSelect: @escaping (Value) -> Void
    ) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                let isSel = (item.1 == selected)
                Button {
                    onSelect(item.1)
                } label: {
                    Text(item.0)
                        .font(.caption.weight(isSel ? .semibold : .regular))
                        .padding(.horizontal, 11)
                        .frame(height: 26)
                        .background {
                            if isSel {
                                Capsule().fill(CodexPalette.chartAccent.opacity(0.32))
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(isSel ? .white : .white.opacity(0.68))
            }
        }
        .padding(3)
        .background(Color.white.opacity(0.08), in: Capsule())
        .animation(.easeOut(duration: 0.14), value: selected)
    }

    private var rangeSubtitle: String {
        switch store.historyMode {
        case .currentCycle: return "当前重置周期实测与理想匀速对比"
        case .days7: return "滚动近 7 天"
        case .days14: return "滚动近 14 天"
        case .days30: return "滚动近 30 天"
        case .browse: return "按日历周期浏览"
        }
    }

    private func capsuleOptionBar<T: Identifiable & Equatable>(
        options: [T],
        selected: T,
        title: @escaping (T) -> String,
        onSelect: @escaping (T) -> Void
    ) -> some View {
        HStack(spacing: 5) {
            ForEach(options) { opt in
                let isSel = (opt == selected)
                Button {
                    onSelect(opt)
                } label: {
                    Text(title(opt))
                        .font(.caption.weight(isSel ? .semibold : .regular))
                        .padding(.horizontal, 12)
                        .frame(height: 27)
                        .background {
                            if isSel {
                                Capsule().fill(CodexPalette.chartAccent.opacity(0.26))
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(isSel ? .white : .white.opacity(0.68))
            }
        }
        .padding(4)
        .background(Color.white.opacity(0.08), in: Capsule())
        .animation(.easeOut(duration: 0.14), value: selected)
    }

    private func metricBlock(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.68))
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(tint)
        }
    }

    private func emptyChartPlaceholder(title: String, hint: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "chart.xyaxis.line")
                .font(.title2)
                .foregroundStyle(CodexPalette.chartAccentBright)
            Text(title)
                .font(.subheadline.weight(.semibold))
            Text(hint)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.68))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity, minHeight: 170)
    }
}

// MARK: - Equatable Static Swift Charts Subviews (Zero Re-Tessellation During Hover & Scroll)

private struct TokenTrendPoint: Identifiable, Equatable {
    let id: Date
    let date: Date
    let value: Double
}

private struct StaticQuotaPlotView: View, Equatable {
    let series: QuotaChartSeries
    let visibleDomain: ClosedRange<Date>
    let yDomain: ClosedRange<Double>
    let curveStyle: QuotaChartCurveStyle
    let showSampleDots: Bool
    let showIdealLine: Bool
    let thresholdPercent: Double?
    let averageValue: Double?

    private var interpolation: InterpolationMethod {
        curveStyle == .stepEnd ? .stepEnd : .monotone
    }

    var body: some View {
        Chart {
            ForEach(series.gaps) { gap in
                RectangleMark(
                    xStart: .value("缺口起点", gap.start),
                    xEnd: .value("缺口终点", gap.end),
                    yStart: .value("下界", yDomain.lowerBound),
                    yEnd: .value("上界", yDomain.upperBound)
                )
                .foregroundStyle(Color.white.opacity(0.07))
            }

            if showIdealLine {
                ForEach(series.idealSegments) { seg in
                    LineMark(
                        x: .value("时间", seg.start),
                        y: .value("理想线", seg.startValue),
                        series: .value("理想", seg.id)
                    )
                    .foregroundStyle(Color.white.opacity(0.45))
                    .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 5]))

                    LineMark(
                        x: .value("时间", seg.end),
                        y: .value("理想线", seg.endValue),
                        series: .value("理想", seg.id)
                    )
                    .foregroundStyle(Color.white.opacity(0.45))
                    .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 5]))
                }
            }

            if let thresholdPercent {
                RuleMark(y: .value("警戒阈值", thresholdPercent))
                    .foregroundStyle(CodexPalette.warningYellow.opacity(0.75))
                    .lineStyle(StrokeStyle(lineWidth: 1.1, dash: [4, 4]))
            }

            if let averageValue {
                RuleMark(y: .value("区间均值", averageValue))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .lineStyle(StrokeStyle(lineWidth: 1.0, dash: [2, 3]))
            }

            ForEach(series.points) { pt in
                AreaMark(
                    x: .value("时间", pt.date),
                    yStart: .value("底线", yDomain.lowerBound),
                    yEnd: .value("数值", pt.value),
                    series: .value("周期面", pt.cycleID)
                )
                .interpolationMethod(interpolation)
                .foregroundStyle(
                    LinearGradient(
                        colors: [CodexPalette.chartAccent.opacity(0.30), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                LineMark(
                    x: .value("时间", pt.date),
                    y: .value("数值", pt.value),
                    series: .value("周期线", pt.cycleID)
                )
                .interpolationMethod(interpolation)
                .foregroundStyle(CodexPalette.chartAccentBright)
                .lineStyle(StrokeStyle(lineWidth: 1.8, lineCap: .round))

                if showSampleDots {
                    PointMark(
                        x: .value("时间", pt.date),
                        y: .value("数值", pt.value)
                    )
                    .foregroundStyle(Color.white.opacity(0.82))
                    .symbolSize(16)
                }
            }

            if let latest = series.points.last {
                PointMark(
                    x: .value("时间", latest.date),
                    y: .value("数值", latest.value)
                )
                .foregroundStyle(CodexPalette.chartAccentBright)
                .symbolSize(40)
            }
        }
        .chartXScale(domain: visibleDomain)
        .chartYScale(domain: yDomain)
        .clipped()
        .transaction { transaction in
            transaction.animation = nil
        }
    }
}

private struct StaticTokenBarsPlotView: View, Equatable {
    let bars: [AggregatedTokenBar]
    let calUnit: Calendar.Component
    let domain: ClosedRange<Date>
    let barRatio: CGFloat
    let averageTokens: Double?
    let trendPoints: [TokenTrendPoint]

    var body: some View {
        Chart {
            ForEach(bars) { bar in
                BarMark(
                    x: .value("时间", bar.bucketDate, unit: calUnit),
                    y: .value("Tokens", bar.tokens),
                    width: .ratio(barRatio)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [CodexPalette.chartAccentBright, CodexPalette.chartAccent.opacity(0.78)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .cornerRadius(4)
            }

            if let averageTokens {
                RuleMark(y: .value("均值", averageTokens))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .lineStyle(StrokeStyle(lineWidth: 1.1, dash: [4, 4]))
            }

            ForEach(trendPoints) { pt in
                LineMark(
                    x: .value("时间", pt.date),
                    y: .value("趋势", pt.value),
                    series: .value("趋势线", "ma7")
                )
                .interpolationMethod(.catmullRom)
                .foregroundStyle(Color.white.opacity(0.92))
                .lineStyle(StrokeStyle(lineWidth: 1.8, lineCap: .round))
            }
        }
        .chartXScale(domain: domain)
        .clipped()
        .transaction { transaction in
            transaction.animation = nil
        }
        .chartYAxis {
            AxisMarks(position: .leading) { val in
                AxisGridLine().foregroundStyle(Color.white.opacity(0.12))
                AxisValueLabel {
                    if let num = val.as(Int64.self) {
                        Text(CompactTokenFormatter.format(num))
                            .foregroundStyle(.white.opacity(0.70))
                    }
                }
            }
        }
    }
}
