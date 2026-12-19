import SwiftData
import SwiftUI
import UIKit

struct RecordTabView: View {
    @Environment(ThemeManager.self) private var theme
    @Query(sort: \TrackRecord.startDate, order: .reverse) private var allRecords: [TrackRecord]
    @Bindable var tracker: LocationTrackingManager

    @State private var routeSearch = RouteSearchService()

    @State private var mapStyle: MapStyleOption = .standard
    @State private var colorMode: RouteColorMode = .solid
    @State private var followUser: Bool = true
    @State private var recenterTrigger: Int = 0
    @State private var fitTrigger: Int = 0
    @State private var fitPlannedTrigger: Int = 0

    // Day Swipe Navigation (0 = Today, -1 = Yesterday, -2 = 2 days ago...)
    @State private var selectedDayOffset: Int = 0

    // Live Two-Point Segment Ruler on whichever day is currently viewed
    @State private var rulerEnabled: Bool = false
    @State private var anchorA: RouteAnchor?
    @State private var anchorB: RouteAnchor?

    // Sheets & Alerts
    @State private var activeSearchTarget: PlaceSearchTarget?
    @State private var showAddWaypoint: Bool = false
    @State private var showSettingsSheet: Bool = false
    @State private var showThemeSheet: Bool = false
    @State private var selectedWaypoint: TrackWaypoint?
    @State private var selectedPlace: PlaceVisit?
    @State private var showClearTodayAlert: Bool = false
    @State private var detailRecordToOpen: TrackRecord?

    // MARK: - Day Lookup Helpers

    private func date(forOffset offset: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date()
    }

    private func historicalRecord(forOffset offset: Int) -> TrackRecord? {
        guard offset < 0 else { return nil }
        let key = DayKeyHelper.key(for: date(forOffset: offset))
        return allRecords.first { record in
            let recordKey = record.dayKey.isEmpty ? DayKeyHelper.key(for: record.startDate) : record.dayKey
            return recordKey == key && (record.pointCount >= 2 || !record.decodedPlaces().isEmpty)
        }
    }

    private func previousRecordedDayOffset(before offset: Int) -> Int? {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let currentViewingStart = cal.startOfDay(for: date(forOffset: offset))
        let earlier = allRecords.filter {
            ($0.pointCount >= 2 || !$0.decodedPlaces().isEmpty) &&
            cal.startOfDay(for: $0.startDate) < currentViewingStart
        }
        guard let nearest = earlier.first else { return nil }
        let targetStart = cal.startOfDay(for: nearest.startDate)
        return cal.dateComponents([.day], from: todayStart, to: targetStart).day
    }

    private var isViewingToday: Bool { selectedDayOffset == 0 }

    private var displayedPoints: [TrackPoint] {
        isViewingToday ? tracker.todayPoints : (historicalRecord(forOffset: selectedDayOffset)?.decodedPoints() ?? [])
    }

    private var displayedWaypoints: [TrackWaypoint] {
        isViewingToday ? tracker.todayWaypoints : (historicalRecord(forOffset: selectedDayOffset)?.decodedWaypoints() ?? [])
    }

    private var displayedPlaces: [PlaceVisit] {
        isViewingToday ? tracker.todayPlaces : (historicalRecord(forOffset: selectedDayOffset)?.decodedPlaces() ?? [])
    }

    private var displayedDistance: Double {
        isViewingToday ? tracker.totalDistance : (historicalRecord(forOffset: selectedDayOffset)?.totalDistance ?? 0)
    }

    private var displayedActivityMode: ActivityMode {
        isViewingToday ? .daily : (historicalRecord(forOffset: selectedDayOffset)?.activityMode ?? .daily)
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
                    followUserLocation: isViewingToday && followUser && !rulerEnabled && !routeSearch.hasActivePlan,
                    userLocation: tracker.latestLocation,
                    rulerModeEnabled: rulerEnabled,
                    anchorA: rulerEnabled ? anchorA : nil,
                    anchorB: rulerEnabled ? anchorB : nil,
                    chartCursorAnchor: nil,
                    plannedOrigin: routeSearch.originPlace,
                    plannedDestination: routeSearch.destinationPlace,
                    plannedRoutes: routeSearch.routeOptions,
                    selectedPlannedRouteIndex: routeSearch.selectedRouteIndex,
                    fitPlannedRouteTrigger: fitPlannedTrigger,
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
                    onSelectPlannedRouteIndex: { idx in
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) {
                            routeSearch.selectedRouteIndex = idx
                        }
                    },
                    onUserPannedMap: {
                        if followUser { followUser = false }
                    }
                )
                .ignoresSafeArea(edges: .top)

                VStack(spacing: 10) {
                    // Top Search Bar + Status + Floating Jelly Controls
                    VStack(spacing: 10) {
                        searchBarPill
                        topControlsRow
                        if rulerEnabled {
                            dayRulerBanner
                                .transition(.scale(scale: 0.94).combined(with: .opacity))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 6)

                    Spacer()

                    // Bottom Area: Route Planner Panel OR Peeking Jelly Day Carousel!
                    if routeSearch.hasActivePlan {
                        plannedRouteJellyPanel
                            .padding(.horizontal, 14)
                            .padding(.bottom, 10)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else {
                        JellyDayCarousel(
                            selectedDayOffset: selectedDayOffset,
                            onSwitchDay: { newOffset in
                                switchDay(to: newOffset)
                            },
                            cardBuilder: { offset in
                                dayCardView(forOffset: offset)
                            }
                        )
                        .padding(.bottom, 10)
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $detailRecordToOpen) { record in
                TrackDetailView(record: record)
            }
        }
        .sheet(item: $activeSearchTarget) { target in
            PlaceSearchSheet(
                searchService: routeSearch,
                target: target,
                userWGS84: tracker.latestLocation?.coordinate
            ) { chosenPlace in
                if target == .destination {
                    routeSearch.destinationPlace = chosenPlace
                } else {
                    routeSearch.originPlace = chosenPlace
                }
                followUser = false
                resetRuler()
                routeSearch.calculateRoutes(userWGS84: tracker.latestLocation?.coordinate)
                fitPlannedTrigger += 1
            }
        }
        .onChange(of: routeSearch.routeOptions.count) { _, newCount in
            if newCount > 0 {
                fitPlannedTrigger += 1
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

    // MARK: - Top Jelly Search Bar (搜索地名、规划路线)

    private var searchBarPill: some View {
        HStack(spacing: 10) {
            Button {
                activeSearchTarget = .destination
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.accent)

                    if let dest = routeSearch.destinationPlace {
                        let originName = routeSearch.originPlace?.name ?? "我的位置"
                        Text("\(originName) → \(dest.name)")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    } else {
                        Text("搜索地名、规划路线与距离…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                }
            }
            .buttonStyle(.plain)

            if routeSearch.hasActivePlan {
                Button {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.65)) {
                        routeSearch.clearPlan()
                        followUser = isViewingToday
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .jellyCapsule(theme: theme)
    }

    // MARK: - Status & Floating Controls Row

    private var topControlsRow: some View {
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
                    .padding(.vertical, 8)
                    .jellyCapsule(theme: theme)
                }
                .buttonStyle(JellyPressStyle())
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
                    .padding(.vertical, 8)
                    .jellyCapsule(theme: theme)
                }
                .buttonStyle(JellyPressStyle())
            }

            Spacer()

            // Right Floating Jelly Icon Column
            VStack(spacing: 9) {
                Button {
                    showThemeSheet = true
                } label: {
                    floatingCircle("paintpalette.fill", tint: theme.accent)
                }
                .buttonStyle(JellyPressStyle())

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
                        Label("外观主题与路线颜色…", systemImage: "paintpalette")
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
                    .buttonStyle(JellyPressStyle())
                } else if displayedPoints.count >= 2 {
                    Button {
                        fitTrigger += 1
                    } label: {
                        floatingCircle("arrow.up.left.and.arrow.down.right")
                    }
                    .buttonStyle(JellyPressStyle())
                }

                if displayedPoints.count >= 2 && !routeSearch.hasActivePlan {
                    Button {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.62)) {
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
                    .buttonStyle(JellyPressStyle())
                }

                Button {
                    showSettingsSheet = true
                } label: {
                    floatingCircle("slider.horizontal.3")
                }
                .buttonStyle(JellyPressStyle())
            }
        }
    }

    private func floatingCircle(_ systemName: String, active: Bool = false, tint: Color? = nil) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(active ? .white : (tint ?? .primary))
            .frame(width: 42, height: 42)
            .jellyCircle(theme: theme, active: active)
    }

    private var statusDotColor: Color {
        switch tracker.trackingStatus {
        case .active: return theme.accent
        case .simulating: return FreshPalette.sky
        case .pausedByUser: return FreshPalette.apricot
        case .needsPermission: return .red
        }
    }

    // MARK: - Planned Route Selection & Distance Jelly Panel

    private var plannedRouteJellyPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Origin <-> Destination bar
            HStack(spacing: 8) {
                Button {
                    activeSearchTarget = .origin
                } label: {
                    HStack(spacing: 5) {
                        Circle().fill(theme.accent).frame(width: 7, height: 7)
                        Text(routeSearch.originPlace?.name ?? "我的位置")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .jellyInnerWell(theme: theme, cornerRadius: 12)
                }
                .buttonStyle(JellyPressStyle())

                Button {
                    routeSearch.swapOriginAndDestination(userWGS84: tracker.latestLocation?.coordinate)
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.caption.bold())
                        .foregroundStyle(theme.accent)
                        .frame(width: 28, height: 28)
                        .jellyCircle(theme: theme)
                }
                .buttonStyle(JellyPressStyle())

                Button {
                    activeSearchTarget = .destination
                } label: {
                    HStack(spacing: 5) {
                        Circle().fill(FreshPalette.apricot).frame(width: 7, height: 7)
                        Text(routeSearch.destinationPlace?.name ?? "选择终点")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .jellyInnerWell(theme: theme, cornerRadius: 12)
                }
                .buttonStyle(JellyPressStyle())

                Spacer()

                Button {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.65)) {
                        routeSearch.clearPlan()
                        followUser = isViewingToday
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .jellyCircle(theme: theme)
                }
                .buttonStyle(JellyPressStyle())
            }

            // Transport Mode Switcher (驾车 / 步行 / 公交)
            HStack(spacing: 8) {
                ForEach(RouteTransportMode.allCases) { mode in
                    let isSelected = routeSearch.transportMode == mode
                    Button {
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.6)) {
                            routeSearch.transportMode = mode
                        }
                        routeSearch.calculateRoutes(userWGS84: tracker.latestLocation?.coordinate)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: mode.systemImage)
                                .font(.caption)
                            Text(mode.displayName)
                                .font(.caption.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .foregroundStyle(isSelected ? .white : .primary)
                        .jellyCapsule(theme: theme, active: isSelected)
                    }
                    .buttonStyle(JellyPressStyle())
                }
            }

            // Route Options & Distance Cards
            if routeSearch.isCalculatingRoutes {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("正在规划路线与距离…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            } else if let err = routeSearch.routeErrorMessage {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(FreshPalette.apricot)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .jellyInnerWell(theme: theme, cornerRadius: 14)
            } else if !routeSearch.routeOptions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Array(routeSearch.routeOptions.enumerated()), id: \.element.id) { idx, option in
                            let selected = idx == routeSearch.selectedRouteIndex
                            Button {
                                withAnimation(.spring(response: 0.38, dampingFraction: 0.58)) {
                                    routeSearch.selectedRouteIndex = idx
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 5) {
                                        Text(idx == 0 ? "推荐方案" : "备选方案 \(idx + 1)")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(selected ? .white.opacity(0.9) : theme.accent)
                                        Spacer()
                                        if selected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.caption)
                                                .foregroundStyle(.white)
                                        }
                                    }

                                    Text(TrackFormatters.distance(option.distanceMeters))
                                        .font(.title3.monospacedDigit().bold())
                                        .foregroundStyle(selected ? .white : .primary)

                                    Text("约 \(TrackFormatters.dwellSummary(option.expectedTravelTime)) · \(option.name)")
                                        .font(.caption2)
                                        .foregroundStyle(selected ? .white.opacity(0.85) : .secondary)
                                        .lineLimit(1)
                                }
                                .frame(width: 158, alignment: .leading)
                                .padding(12)
                                .background {
                                    if selected {
                                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                                            .fill(theme.heroGradient)
                                    } else {
                                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                                            .fill(Color.clear)
                                            .jellyInnerWell(theme: theme, cornerRadius: 18)
                                    }
                                }
                                .overlay {
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .strokeBorder(
                                            selected ? Color.white.opacity(0.55) : Color.clear,
                                            lineWidth: 1.2
                                        )
                                }
                            }
                            .buttonStyle(JellyPressStyle())
                        }
                    }
                    .padding(.vertical, 2)
                }

                if let active = routeSearch.selectedRoute {
                    HStack {
                        Text("已选路线精确距离：\(TrackFormatters.distanceDetailed(active.distanceMeters))")
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("全览路线") {
                            fitPlannedTrigger += 1
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.accent)
                    }
                }
            }
        }
        .padding(16)
        .jellyGlass(theme: theme, cornerRadius: 28)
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
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.65)) {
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
        .jellyGlass(theme: theme, cornerRadius: 22)
    }

    // MARK: - Jelly Glass Day Card (Used Inside Peeking JellyDayCarousel!)

    private func dayCardView(forOffset offset: Int) -> some View {
        let isToday = (offset == 0)
        let cardDate = date(forOffset: offset)
        let record = historicalRecord(forOffset: offset)
        let cardDistance = isToday ? tracker.totalDistance : (record?.totalDistance ?? 0)
        let cardDuration = isToday ? tracker.movingDuration : (record?.movingDuration ?? 0)
        let cardPlaces = isToday ? tracker.todayPlaces : (record?.decodedPlaces() ?? [])

        return VStack(alignment: .leading, spacing: 12) {
            // Header: Date + Live Place / Swipe Hint + Switch
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(DayKeyHelper.friendlyDayTitle(for: cardDate))
                            .font(.headline.weight(.semibold))
                            .lineLimit(1)
                        if isToday {
                            Text("今天")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .foregroundStyle(.white)
                                .background(theme.accent, in: Capsule())
                        }
                    }

                    HStack(spacing: 5) {
                        if isToday {
                            Image(systemName: "location.north.circle.fill")
                                .font(.caption2)
                                .foregroundStyle(theme.accent)
                            Text(tracker.currentPlaceName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        } else {
                            Text(record != nil ? "轻点左侧或滑动切换前后一天" : "当日无记录 · 可继续向右拉查看更早")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer()

                if isToday {
                    Toggle("", isOn: $tracker.autoDailyEnabled)
                        .labelsHidden()
                        .tint(theme.accent)
                }
            }

            if isToday || record != nil {
                // 3 Translucent Jelly Stat Wells
                HStack(spacing: 9) {
                    jellyMetricTile(
                        title: isToday ? "今日里程" : "当日里程",
                        value: TrackFormatters.distance(cardDistance),
                        accent: theme.accent
                    )
                    jellyMetricTile(
                        title: "停留地点",
                        value: "\(cardPlaces.count) 处",
                        accent: FreshPalette.lavender
                    )
                    jellyMetricTile(
                        title: "移动时长",
                        value: TrackFormatters.duration(cardDuration),
                        accent: FreshPalette.sky
                    )
                }

                // Visited Places Horizontal Strip
                if !cardPlaces.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(cardPlaces) { place in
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
                                    .jellyInnerWell(theme: theme, cornerRadius: 12)
                                }
                                .buttonStyle(JellyPressStyle())
                            }
                        }
                    }
                } else if isToday {
                    HStack {
                        Text(tracker.lastStatusNote)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer()
                        Text("拉动左侧卡片看昨天 →")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }

                // Bottom Action Buttons
                if isToday {
                    HStack(spacing: 10) {
                        Button {
                            showAddWaypoint = true
                        } label: {
                            Label("随手打点", systemImage: "bookmark.fill")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .foregroundStyle(FreshPalette.apricot)
                                .jellyInnerWell(theme: theme, cornerRadius: 14)
                        }
                        .buttonStyle(JellyPressStyle())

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
                            .background {
                                if tracker.isSimulating {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(FreshPalette.apricot)
                                } else {
                                    Color.clear.jellyInnerWell(theme: theme, cornerRadius: 14)
                                }
                            }
                        }
                        .buttonStyle(JellyPressStyle())
                    }
                } else if let rec = record {
                    HStack(spacing: 10) {
                        Button {
                            withAnimation(.spring(response: 0.38, dampingFraction: 0.6)) {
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
                                .background {
                                    if rulerEnabled {
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(theme.accent)
                                    } else {
                                        Color.clear.jellyInnerWell(theme: theme, cornerRadius: 14)
                                    }
                                }
                        }
                        .buttonStyle(JellyPressStyle())

                        Button {
                            detailRecordToOpen = rec
                        } label: {
                            Label("详情与海报", systemImage: "chart.xyaxis.line")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .foregroundStyle(.primary)
                                .jellyInnerWell(theme: theme, cornerRadius: 14)
                        }
                        .buttonStyle(JellyPressStyle())
                    }
                }
            } else {
                // Empty Historical Day Card
                VStack(spacing: 10) {
                    Text("这一天没有记录到出行路线")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if let prevOffset = previousRecordedDayOffset(before: offset) {
                        let prevDate = date(forOffset: prevOffset)
                        Button {
                            switchDay(to: prevOffset)
                        } label: {
                            Label("跳到上一个有记录的日子（\(DayKeyHelper.shortMonthDay(for: prevDate))）", systemImage: "arrow.left.circle.fill")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .foregroundStyle(.white)
                                .jellyCapsule(theme: theme, active: true)
                        }
                        .buttonStyle(JellyPressStyle())
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
            }
        }
        .padding(16)
        .jellyGlass(theme: theme, cornerRadius: 28, tintStrength: 0.11)
    }

    private func jellyMetricTile(title: String, value: String, accent: Color) -> some View {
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
        .jellyInnerWell(theme: theme, cornerRadius: 15)
        .overlay(alignment: .leading) {
            Capsule()
                .fill(accent)
                .frame(width: 3, height: 18)
                .padding(.leading, 4)
        }
    }

    // MARK: - Settings Sheet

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
                    Text("已启用国内坐标系高精度纠偏（WGS-84 → GCJ-02）与多点加权质心算法，在同一位置停留达到设定时长即精准落点并获取中文地名。")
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

                Section("果冻主题、路线颜色与地图地名") {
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
        selectedDayOffset = clamped
        resetRuler()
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
                        .jellyCircle(theme: theme)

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
                .padding(16)
                .jellyGlass(theme: theme, cornerRadius: 20)

                Spacer()
            }
            .padding()
            .background(theme.pageBackground.ignoresSafeArea())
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
