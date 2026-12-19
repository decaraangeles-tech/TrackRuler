import SwiftData
import SwiftUI
import UIKit

struct RecordTabView: View {
    @Environment(ThemeManager.self) private var theme
    @Query(sort: \TrackRecord.startDate, order: .reverse) private var allRecords: [TrackRecord]
    @Bindable var tracker: LocationTrackingManager

    @State private var mapStyle: MapStyleOption = .standard
    @State private var colorMode: RouteColorMode = .solid
    @State private var followUser: Bool = true
    @State private var recenterTrigger: Int = 0
    @State private var fitTrigger: Int = 0

    // Day Swipe Navigation (0 = Today, -1 = Yesterday, -2 = 2 days ago...)
    @State private var selectedDayOffset: Int = 0
    @State private var cardDragOffsetX: CGFloat = 0

    // Live Two-Point Segment Ruler on whichever day is currently viewed
    @State private var rulerEnabled: Bool = false
    @State private var anchorA: RouteAnchor?
    @State private var anchorB: RouteAnchor?

    // Sheets & Alerts
    @State private var showAddWaypoint: Bool = false
    @State private var showSettingsSheet: Bool = false
    @State private var showThemeSheet: Bool = false
    @State private var selectedWaypoint: TrackWaypoint?
    @State private var selectedPlace: PlaceVisit?
    @State private var showClearTodayAlert: Bool = false
    @State private var detailRecordToOpen: TrackRecord?

    // MARK: - Active Day Computed Data

    private var isViewingToday: Bool {
        selectedDayOffset == 0
    }

    private var displayedDate: Date {
        Calendar.current.date(byAdding: .day, value: selectedDayOffset, to: Date()) ?? Date()
    }

    private var displayedDayKey: String {
        DayKeyHelper.key(for: displayedDate)
    }

    private var displayedHistoricalRecord: TrackRecord? {
        guard !isViewingToday else { return nil }
        return allRecords.first { record in
            let recordKey = record.dayKey.isEmpty ? DayKeyHelper.key(for: record.startDate) : record.dayKey
            return recordKey == displayedDayKey && (record.pointCount >= 2 || !record.decodedPlaces().isEmpty)
        }
    }

    /// Nearest earlier recorded day when swiping onto an empty calendar day.
    private var previousRecordedDayOffset: Int? {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let currentViewingStart = cal.startOfDay(for: displayedDate)
        let earlier = allRecords.filter {
            ($0.pointCount >= 2 || !$0.decodedPlaces().isEmpty) &&
            cal.startOfDay(for: $0.startDate) < currentViewingStart
        }
        guard let nearest = earlier.first else { return nil }
        let targetStart = cal.startOfDay(for: nearest.startDate)
        return cal.dateComponents([.day], from: todayStart, to: targetStart).day
    }

    private var displayedPoints: [TrackPoint] {
        isViewingToday ? tracker.todayPoints : (displayedHistoricalRecord?.decodedPoints() ?? [])
    }

    private var displayedWaypoints: [TrackWaypoint] {
        isViewingToday ? tracker.todayWaypoints : (displayedHistoricalRecord?.decodedWaypoints() ?? [])
    }

    private var displayedPlaces: [PlaceVisit] {
        isViewingToday ? tracker.todayPlaces : (displayedHistoricalRecord?.decodedPlaces() ?? [])
    }

    private var displayedDistance: Double {
        isViewingToday ? tracker.totalDistance : (displayedHistoricalRecord?.totalDistance ?? 0)
    }

    private var displayedMovingDuration: TimeInterval {
        isViewingToday ? tracker.movingDuration : (displayedHistoricalRecord?.movingDuration ?? 0)
    }

    private var displayedActivityMode: ActivityMode {
        isViewingToday ? .daily : (displayedHistoricalRecord?.activityMode ?? .daily)
    }

    private var activeTotalDistance: Double {
        max(1.0, displayedPoints.last?.cumulativeDistance ?? displayedDistance)
    }

    private var segmentMetrics: SegmentMetrics? {
        guard let a = anchorA, let b = anchorB else { return nil }
        return RouteMath.computeSegmentMetrics(points: displayedPoints, anchorA: a, anchorB: b)
    }

    private var sliderABinding: Binding<Double> {
        Binding(
            get: { anchorA?.cumulativeDistance ?? 0 },
            set: { newDist in
                anchorA = RouteMath.anchor(atDistance: newDist, in: displayedPoints)
            }
        )
    }

    private var sliderBBinding: Binding<Double> {
        Binding(
            get: { anchorB?.cumulativeDistance ?? activeTotalDistance },
            set: { newDist in
                anchorB = RouteMath.anchor(atDistance: newDist, in: displayedPoints)
            }
        )
    }

    var body: some View {
        NavigationStack {
            ZStack {
                TrackMapView(
                    points: displayedPoints,
                    waypoints: displayedWaypoints,
                    places: displayedPlaces,
                    activityMode: displayedActivityMode,
                    mapStyle: mapStyle,
                    colorMode: colorMode,
                    routeColorKey: "\(theme.colorTheme.rawValue)-\(theme.routeLineColor.rawValue)",
                    customRouteUIColor: theme.resolvedRouteUIColor,
                    showMapPOIs: theme.showMapPOIs,
                    milestoneInterval: displayedDistance >= 1000 ? .oneKm : .off,
                    appearanceMode: theme.appearanceMode,
                    showsUserLocation: isViewingToday && !tracker.isSimulating,
                    followUserLocation: isViewingToday && followUser && !rulerEnabled,
                    userLocation: tracker.latestLocation,
                    rulerModeEnabled: rulerEnabled,
                    anchorA: rulerEnabled ? anchorA : nil,
                    anchorB: rulerEnabled ? anchorB : nil,
                    chartCursorAnchor: nil,
                    fitRouteTrigger: fitTrigger,
                    recenterUserTrigger: recenterTrigger,
                    onTapRouteAnchor: { snapped in
                        handleRulerTap(snapped)
                    },
                    onDragRulerAnchor: { isA, snapped in
                        if isA { anchorA = snapped } else { anchorB = snapped }
                    },
                    onSelectWaypoint: { wp in
                        selectedWaypoint = wp
                    },
                    onSelectPlace: { place in
                        selectedPlace = place
                    },
                    onUserPannedMap: {
                        if followUser { followUser = false }
                    }
                )
                .ignoresSafeArea(edges: .top)

                VStack(spacing: 10) {
                    topBar
                    if rulerEnabled {
                        dayRulerBanner
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    Spacer()
                    daySwipeCard
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 12)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $detailRecordToOpen) { record in
                TrackDetailView(record: record)
            }
        }
        .sheet(isPresented: $showAddWaypoint) {
            AddWaypointSheet(distanceOffset: tracker.totalDistance) { title, note, photoData in
                tracker.addWaypoint(title: title, note: note, photoData: photoData)
            }
        }
        .sheet(item: $selectedWaypoint) { wp in
            WaypointDetailSheet(waypoint: wp)
        }
        .sheet(item: $selectedPlace) { place in
            PlaceDetailSheet(place: place)
        }
        .sheet(isPresented: $showThemeSheet) {
            ThemePickerSheet(theme: theme)
        }
        .sheet(isPresented: $showSettingsSheet) {
            settingsSheet
        }
        .alert("清空今日足迹？", isPresented: $showClearTodayAlert) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) {
                resetRuler()
                tracker.clearTodayTrack()
            }
        } message: {
            Text("仅清除今天已记录的路线与地点，历史日记不受影响。")
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(alignment: .top) {
            if isViewingToday {
                Button {
                    if !tracker.hasAlwaysPermission {
                        tracker.requestPermission()
                    } else {
                        showSettingsSheet = true
                    }
                } label: {
                    HStack(spacing: 7) {
                        Circle()
                            .fill(statusDotColor)
                            .frame(width: 8, height: 8)
                        Text(tracker.isSimulating ? "模拟今日出行中" : tracker.permissionBannerText)
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(theme.hairline, lineWidth: 1))
                    .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    switchDay(to: 0)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.uturn.right.circle.fill")
                            .foregroundStyle(theme.accent)
                        Text("回到今天")
                            .font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(theme.accent.opacity(0.35), lineWidth: 1))
                    .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
                }
                .buttonStyle(.plain)
            }

            Spacer()

            // Right Floating Icon Column
            VStack(spacing: 8) {
                // Multi-color Theme & Route Color & POI Customizer
                Button {
                    showThemeSheet = true
                } label: {
                    floatingCircle("paintpalette.fill", tint: theme.accent)
                }
                .buttonStyle(.plain)

                // Quick Map Style + POI Toggle + Route Mode Menu
                Menu {
                    Picker("地图图层", selection: $mapStyle) {
                        ForEach(MapStyleOption.allCases) { style in
                            Label(style.displayName, systemImage: style.systemImage).tag(style)
                        }
                    }
                    Picker("路线模式", selection: $colorMode) {
                        ForEach(RouteColorMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    Divider()
                    Button {
                        theme.showMapPOIs.toggle()
                    } label: {
                        Label(
                            theme.showMapPOIs ? "隐藏地图详细地名" : "显示地图详细地名",
                            systemImage: theme.showMapPOIs ? "eye.slash" : "eye"
                        )
                    }
                    Button {
                        showThemeSheet = true
                    } label: {
                        Label("自定义路线颜色与主题…", systemImage: "paintpalette")
                    }
                } label: {
                    floatingCircle("map")
                }

                if isViewingToday {
                    Button {
                        followUser = true
                        recenterTrigger += 1
                    } label: {
                        floatingCircle(followUser ? "location.fill" : "location", active: followUser)
                    }
                    .buttonStyle(.plain)
                } else if displayedPoints.count >= 2 {
                    Button {
                        fitTrigger += 1
                    } label: {
                        floatingCircle("arrow.up.left.and.arrow.down.right")
                    }
                    .buttonStyle(.plain)
                }

                if displayedPoints.count >= 2 {
                    Button {
                        withAnimation(.snappy) {
                            rulerEnabled.toggle()
                            if !rulerEnabled {
                                anchorA = nil
                                anchorB = nil
                            } else {
                                fitTrigger += 1
                            }
                        }
                    } label: {
                        floatingCircle("ruler", active: rulerEnabled)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    showSettingsSheet = true
                } label: {
                    floatingCircle("slider.horizontal.3")
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func floatingCircle(_ systemName: String, active: Bool = false, tint: Color? = nil) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(active ? .white : (tint ?? .primary))
            .frame(width: 40, height: 40)
            .background(
                active ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.ultraThinMaterial),
                in: Circle()
            )
            .overlay(Circle().stroke(theme.hairline, lineWidth: active ? 0 : 1))
            .shadow(color: .black.opacity(0.07), radius: 6, y: 2)
    }

    private var statusDotColor: Color {
        switch tracker.trackingStatus {
        case .active: return theme.accent
        case .simulating: return FreshPalette.sky
        case .pausedByUser: return FreshPalette.apricot
        case .needsPermission: return .red
        }
    }

    // MARK: - Floating Two-Point Segment Ruler Banner

    private var dayRulerBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("两点区间测距", systemImage: "ruler")
                    .font(.caption.bold())
                    .foregroundStyle(theme.accent)
                Spacer()
                if anchorA != nil || anchorB != nil {
                    Button("清除") {
                        anchorA = nil
                        anchorB = nil
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(FreshPalette.apricot)
                } else {
                    Button("快速选段") {
                        anchorA = RouteMath.anchor(atDistance: activeTotalDistance * 0.2, in: displayedPoints)
                        anchorB = RouteMath.anchor(atDistance: activeTotalDistance * 0.7, in: displayedPoints)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.accent)
                }
                Button("完成") {
                    withAnimation {
                        resetRuler()
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            }

            if let metrics = segmentMetrics {
                HStack(alignment: .firstTextBaseline) {
                    Text(TrackFormatters.distance(metrics.alongTrackDistance))
                        .font(.title2.monospacedDigit().bold())
                        .foregroundStyle(theme.accent)
                    Text("(\(Int(round(metrics.alongTrackDistance))) m)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("直线 \(TrackFormatters.distance(metrics.straightLineDistance)) · \(TrackFormatters.duration(metrics.movingDuration))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                DualRangeSlider(
                    lowerValue: sliderABinding,
                    upperValue: sliderBBinding,
                    totalRange: 0...activeTotalDistance
                )
            } else {
                Text(anchorA == nil ? "轻点路线上的第 1 个点（A 点）" : "已选 A 点，再轻点路线上的第 2 个点（B 点）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(theme.cardBackground.opacity(0.95), in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(theme.accent.opacity(0.28), lineWidth: 1))
        .shadow(color: .black.opacity(0.08), radius: 10, y: 3)
    }

    // MARK: - Bottom Swipeable Day Card (左滑切换前一天路线!)

    private var daySwipeCard: some View {
        VStack(alignment: .leading, spacing: 13) {
            // Swipe Hint & Date Switcher Row
            HStack(spacing: 8) {
                Button {
                    switchDay(to: selectedDayOffset - 1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.caption.bold())
                        .foregroundStyle(theme.accent)
                        .frame(width: 28, height: 28)
                        .background(theme.subtleSurface, in: Circle())
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(DayKeyHelper.friendlyDayTitle(for: displayedDate))
                            .font(.headline.weight(.semibold))
                        if isViewingToday {
                            Text("今天")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .foregroundStyle(.white)
                                .background(theme.accent, in: Capsule())
                        }
                    }

                    HStack(spacing: 5) {
                        if isViewingToday {
                            Image(systemName: "location.north.circle.fill")
                                .font(.caption2)
                                .foregroundStyle(theme.accent)
                            Text(tracker.currentPlaceName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        } else {
                            Text("← 左滑看前一天 · 右滑回后一天 →")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Spacer()

                if isViewingToday {
                    Toggle("", isOn: $tracker.autoDailyEnabled)
                        .labelsHidden()
                        .tint(theme.accent)
                } else {
                    Button {
                        switchDay(to: min(0, selectedDayOffset + 1))
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.caption.bold())
                            .foregroundStyle(theme.accent)
                            .frame(width: 28, height: 28)
                            .background(theme.subtleSurface, in: Circle())
                    }
                    .buttonStyle(.plain)
                }
            }

            // Metrics or Empty Day Message
            if isViewingToday || displayedHistoricalRecord != nil {
                HStack(spacing: 10) {
                    freshMetricTile(
                        title: isViewingToday ? "今日里程" : "当日里程",
                        value: TrackFormatters.distance(displayedDistance),
                        accent: theme.accent
                    )
                    freshMetricTile(
                        title: "停留地点",
                        value: "\(displayedPlaces.count) 处",
                        accent: FreshPalette.lavender
                    )
                    freshMetricTile(
                        title: "移动时长",
                        value: TrackFormatters.duration(displayedMovingDuration),
                        accent: FreshPalette.sky
                    )
                }

                // Visited Places Horizontal Strip
                if !displayedPlaces.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(displayedPlaces) { place in
                                Button {
                                    selectedPlace = place
                                } label: {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(FreshPalette.lavender)
                                            .frame(width: 6, height: 6)
                                        Text(TrackFormatters.hourMinute(place.arrivalDate))
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                        Text(place.name)
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(.primary)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(theme.subtleSurface, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                } else if isViewingToday {
                    HStack {
                        Text(tracker.lastStatusNote)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer()
                        Text("← 左滑看昨天")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }

                // Bottom Action Row
                if isViewingToday {
                    HStack(spacing: 10) {
                        Button {
                            showAddWaypoint = true
                        } label: {
                            Label("随手打点", systemImage: "bookmark.fill")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .foregroundStyle(FreshPalette.apricot)
                                .background(FreshPalette.apricot.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)

                        Button {
                            if tracker.isSimulating {
                                tracker.stopSimulation()
                            } else {
                                followUser = true
                                tracker.startSimulation()
                            }
                        } label: {
                            Label(
                                tracker.isSimulating ? "停止模拟" : "模拟今日出行",
                                systemImage: tracker.isSimulating ? "stop.circle.fill" : "sparkles"
                            )
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .foregroundStyle(tracker.isSimulating ? .white : theme.accent)
                            .background(
                                tracker.isSimulating ? FreshPalette.apricot : theme.accent.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 12)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                } else if let record = displayedHistoricalRecord {
                    HStack(spacing: 10) {
                        Button {
                            withAnimation(.snappy) {
                                rulerEnabled.toggle()
                                if !rulerEnabled {
                                    anchorA = nil
                                    anchorB = nil
                                } else {
                                    fitTrigger += 1
                                }
                            }
                        } label: {
                            Label(rulerEnabled ? "关闭测距" : "两点测距", systemImage: "ruler")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .foregroundStyle(rulerEnabled ? .white : theme.accent)
                                .background(
                                    rulerEnabled ? theme.accent : theme.accent.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: 12)
                                )
                        }
                        .buttonStyle(.plain)

                        Button {
                            detailRecordToOpen = record
                        } label: {
                            Label("详情与海报", systemImage: "chart.xyaxis.line")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .foregroundStyle(.primary)
                                .background(theme.subtleSurface, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                // Empty Historical Day State with Quick Jump
                VStack(spacing: 10) {
                    Text("这一天没有记录到出行路线")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if let prevOffset = previousRecordedDayOffset {
                        let prevDate = Calendar.current.date(byAdding: .day, value: prevOffset, to: Date()) ?? Date()
                        Button {
                            switchDay(to: prevOffset)
                        } label: {
                            Label("跳到上一个有记录的日子（\(DayKeyHelper.shortMonthDay(for: prevDate))）", systemImage: "arrow.left.circle.fill")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .foregroundStyle(.white)
                                .background(theme.accent, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
        }
        .padding(16)
        .background(theme.cardBackground.opacity(0.96), in: RoundedRectangle(cornerRadius: 26))
        .overlay(RoundedRectangle(cornerRadius: 26).stroke(theme.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.08), radius: 14, y: 4)
        .offset(x: cardDragOffsetX)
        .gesture(
            DragGesture(minimumDistance: 24)
                .onChanged { value in
                    // Only respond to clearly horizontal swipes
                    if abs(value.translation.width) > abs(value.translation.height) {
                        cardDragOffsetX = value.translation.width * 0.28
                    }
                }
                .onEnded { value in
                    let dx = value.translation.width
                    withAnimation(.snappy) {
                        cardDragOffsetX = 0
                    }
                    guard abs(dx) > abs(value.translation.height) else { return }
                    if dx < -48 {
                        // Swipe LEFT -> switch to previous day!
                        switchDay(to: selectedDayOffset - 1)
                    } else if dx > 48 && selectedDayOffset < 0 {
                        // Swipe RIGHT -> switch to next day (up to Today)
                        switchDay(to: min(0, selectedDayOffset + 1))
                    }
                }
        )
    }

    private func freshMetricTile(title: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline.monospacedDigit().weight(.bold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(theme.subtleSurface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .leading) {
            Capsule()
                .fill(accent)
                .frame(width: 3, height: 18)
                .padding(.leading, 4)
        }
    }

    // MARK: - Settings Sheet (停留时长设置 + 精度 + 权限)

    private var settingsSheet: some View {
        NavigationStack {
            Form {
                Section("停留地点自动记录") {
                    Picker("停留多久自动记录", selection: $tracker.dwellThresholdMinutes) {
                        Text("3 分钟").tag(3)
                        Text("5 分钟").tag(5)
                        Text("10 分钟").tag(10)
                        Text("15 分钟").tag(15)
                        Text("30 分钟").tag(30)
                    }
                    .pickerStyle(.segmented)
                    Text("在同一位置（半径 80 米内）停留超过设定时长，会自动记录该停留地点并获取中文地名。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("全天自动记录与精度") {
                    Toggle("每天自动记录足迹", isOn: $tracker.autoDailyEnabled)
                        .tint(theme.accent)

                    Picker("GPS 精度过滤", selection: $tracker.filterConfig.maxHorizontalAccuracy) {
                        Text("精细 (±20m)").tag(20.0)
                        Text("均衡 (±30m)").tag(30.0)
                        Text("宽松 (±45m)").tag(45.0)
                    }
                    .pickerStyle(.segmented)
                }

                Section("外观、路线颜色与地图地名") {
                    Button {
                        showSettingsSheet = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            showThemeSheet = true
                        }
                    } label: {
                        LabeledContent("主题与路线颜色") {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(theme.colorTheme.swatchColor)
                                    .frame(width: 14, height: 14)
                                Text(theme.colorTheme.displayName)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Toggle("显示地图详细地名 (POI)", isOn: Binding(
                        get: { theme.showMapPOIs },
                        set: { theme.showMapPOIs = $0 }
                    ))
                    .tint(theme.accent)
                }

                Section("锁屏后台定位权限") {
                    LabeledContent("当前权限", value: tracker.hasAlwaysPermission ? "始终允许（最佳）" : "未开启始终允许")
                    Button("前往 iPhone 设置开启「始终」定位") {
                        tracker.openSystemSettings()
                    }
                }

                if !tracker.todayPoints.isEmpty {
                    Section {
                        Button("清空今日已记录足迹", role: .destructive) {
                            showSettingsSheet = false
                            showClearTodayAlert = true
                        }
                    }
                }
            }
            .navigationTitle("记录与停留设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showSettingsSheet = false }
                }
            }
        }
    }

    // MARK: - Helpers

    private func switchDay(to newOffset: Int) {
        let clamped = min(0, newOffset)
        guard clamped != selectedDayOffset else { return }
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
        withAnimation(.snappy) {
            selectedDayOffset = clamped
            resetRuler()
        }
        if clamped == 0 {
            followUser = true
            recenterTrigger += 1
        } else {
            followUser = false
            fitTrigger += 1
        }
    }

    private func resetRuler() {
        rulerEnabled = false
        anchorA = nil
        anchorB = nil
    }

    private func handleRulerTap(_ snapped: RouteAnchor) {
        if anchorA == nil {
            anchorA = snapped
        } else if anchorB == nil {
            anchorB = snapped
        } else if let a = anchorA, let b = anchorB {
            let dA = abs(snapped.cumulativeDistance - a.cumulativeDistance)
            let dB = abs(snapped.cumulativeDistance - b.cumulativeDistance)
            if dA <= dB {
                anchorA = snapped
            } else {
                anchorB = snapped
            }
        }
    }
}

// MARK: - Place Visit Detail Sheet

struct PlaceDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeManager.self) private var theme
    let place: PlaceVisit

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.title2)
                        .foregroundStyle(FreshPalette.lavender)
                        .frame(width: 44, height: 44)
                        .background(FreshPalette.lavender.opacity(0.14), in: Circle())

                    VStack(alignment: .leading, spacing: 4) {
                        Text(place.name)
                            .font(.title3.bold())
                        if !place.address.isEmpty {
                            Text(place.address)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                VStack(spacing: 10) {
                    HStack {
                        Text("到达时间")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(TrackFormatters.shortDateTime(place.arrivalDate))
                            .font(.subheadline.monospacedDigit().weight(.medium))
                    }
                    Divider()
                    HStack {
                        Text("离开时间")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(place.departureDate.map { TrackFormatters.shortDateTime($0) } ?? "仍在停留中")
                            .font(.subheadline.monospacedDigit().weight(.medium))
                    }
                    Divider()
                    HStack {
                        Text("停留时长")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(TrackFormatters.dwellSummary(place.dwellDuration))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.accent)
                    }
                }
                .padding(14)
                .background(theme.cardBackground, in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.hairline, lineWidth: 1))

                Spacer()
            }
            .padding()
            .background(theme.pageBackground)
            .navigationTitle("停留地点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
