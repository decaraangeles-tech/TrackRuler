import SwiftData
import SwiftUI

struct RecordTabView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var tracker: LocationTrackingManager
    var onSavedTrack: (TrackRecord) -> Void

    @State private var mapStyle: MapStyleOption = .standard
    @State private var colorMode: RouteColorMode = .speed
    @State private var followUser: Bool = true
    @State private var recenterTrigger: Int = 0
    @State private var fitTrigger: Int = 0

    // Live quick A/B ruler while paused
    @State private var liveRulerEnabled: Bool = false
    @State private var anchorA: RouteAnchor?
    @State private var anchorB: RouteAnchor?

    // Sheets & Alerts
    @State private var showAddWaypoint: Bool = false
    @State private var showSaveSheet: Bool = false
    @State private var showSettingsSheet: Bool = false
    @State private var selectedWaypoint: TrackWaypoint?
    @State private var tripTitleInput: String = ""
    @State private var tripNotesInput: String = ""
    @State private var showDiscardAlert: Bool = false

    private var liveSegmentMetrics: SegmentMetrics? {
        guard let a = anchorA, let b = anchorB else { return nil }
        return RouteMath.computeSegmentMetrics(points: tracker.points, anchorA: a, anchorB: b)
    }

    var body: some View {
        ZStack {
            // Full-screen interactive MapKit view
            TrackMapView(
                points: tracker.points,
                waypoints: tracker.waypoints,
                activityMode: tracker.activityMode,
                mapStyle: mapStyle,
                colorMode: colorMode,
                milestoneInterval: tracker.recordingState == .idle ? .off : .oneKm,
                showsUserLocation: !tracker.isSimulatedSession,
                followUserLocation: followUser && !liveRulerEnabled,
                userLocation: tracker.latestLocation,
                rulerModeEnabled: liveRulerEnabled,
                anchorA: liveRulerEnabled ? anchorA : nil,
                anchorB: liveRulerEnabled ? anchorB : nil,
                chartCursorAnchor: nil,
                fitRouteTrigger: fitTrigger,
                recenterUserTrigger: recenterTrigger,
                onTapRouteAnchor: { snapped in
                    handleLiveRulerTap(snapped)
                },
                onDragRulerAnchor: { isA, snapped in
                    if isA { anchorA = snapped } else { anchorB = snapped }
                },
                onSelectWaypoint: { wp in
                    selectedWaypoint = wp
                },
                onUserPannedMap: {
                    if followUser { followUser = false }
                }
            )
            .ignoresSafeArea(edges: .top)

            // Top overlay controls & permission banner
            VStack(spacing: 10) {
                topStatusBar
                if tracker.recoveredTrip != nil && tracker.recordingState == .idle {
                    recoveryBanner
                }
                if liveRulerEnabled {
                    liveRulerBanner
                }
                Spacer()
                bottomDashboard
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 12)
        }
        .sheet(isPresented: $showAddWaypoint) {
            AddWaypointSheet(distanceOffset: tracker.totalDistance) { title, note, photoData in
                tracker.addWaypoint(title: title, note: note, photoData: photoData)
            }
        }
        .sheet(item: $selectedWaypoint) { wp in
            WaypointDetailSheet(waypoint: wp)
        }
        .sheet(isPresented: $showSaveSheet) {
            saveTripSheet
        }
        .sheet(isPresented: $showSettingsSheet) {
            gpsFilterSettingsSheet
        }
        .alert("放弃本次记录？", isPresented: $showDiscardAlert) {
            Button("继续记录", role: .cancel) {}
            Button("放弃", role: .destructive) {
                liveRulerEnabled = false
                anchorA = nil
                anchorB = nil
                tracker.discardRecording()
            }
        } message: {
            Text("当前未保存的轨迹数据将被清除。")
        }
    }

    // MARK: - Top Bar

    private var topStatusBar: some View {
        HStack(alignment: .top) {
            // Left: Background GPS permission pill
            Button {
                tracker.requestPermission()
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(permissionDotColor)
                        .frame(width: 8, height: 8)
                    Text(tracker.permissionStatusText)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
            }
            .buttonStyle(.plain)

            Spacer()

            // Right: Floating Map Control Stack
            VStack(spacing: 8) {
                Menu {
                    Picker("地图图层", selection: $mapStyle) {
                        ForEach(MapStyleOption.allCases) { style in
                            Label(style.displayName, systemImage: style.systemImage).tag(style)
                        }
                    }
                    Picker("路线着色", selection: $colorMode) {
                        ForEach(RouteColorMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                } label: {
                    mapControlIcon("map.fill")
                }

                Button {
                    followUser = true
                    recenterTrigger += 1
                } label: {
                    mapControlIcon(followUser ? "location.fill" : "location")
                }

                if tracker.points.count >= 2 && tracker.recordingState != .idle {
                    Button {
                        withAnimation(.snappy) {
                            liveRulerEnabled.toggle()
                            if !liveRulerEnabled {
                                anchorA = nil
                                anchorB = nil
                            } else {
                                fitTrigger += 1
                            }
                        }
                    } label: {
                        mapControlIcon("ruler.fill", active: liveRulerEnabled)
                    }
                }

                Button {
                    showSettingsSheet = true
                } label: {
                    mapControlIcon("slider.horizontal.3")
                }
            }
        }
    }

    private func mapControlIcon(_ systemName: String, active: Bool = false) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(active ? .white : .primary)
            .frame(width: 40, height: 40)
            .background(
                active ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.ultraThinMaterial),
                in: Circle()
            )
            .shadow(color: .black.opacity(0.14), radius: 5, y: 2)
    }

    private var permissionDotColor: Color {
        switch tracker.authorizationStatus {
        case .authorizedAlways: return .green
        case .authorizedWhenInUse: return .blue
        case .notDetermined: return .orange
        default: return .red
        }
    }

    // MARK: - Recovery Banner

    private var recoveryBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.clockwise.circle.fill")
                .font(.title3)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("检测到上次未完成的轨迹")
                    .font(.subheadline.bold())
                if let rec = tracker.recoveredTrip {
                    Text("已缓存 \(rec.points.count) 个点 · \(TrackFormatters.distance(rec.points.last?.cumulativeDistance ?? 0))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("恢复") {
                if let saved = tracker.recoverUnfinishedTrip() {
                    modelContext.insert(saved)
                    try? modelContext.save()
                    onSavedTrack(saved)
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

            Button {
                tracker.dismissRecoveredTrip()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }

    // MARK: - Live Quick Ruler Banner

    private var liveRulerBanner: some View {
        VStack(spacing: 6) {
            HStack {
                Label("实时区间测距", systemImage: "ruler")
                    .font(.caption.bold())
                    .foregroundStyle(.blue)
                Spacer()
                if anchorA != nil || anchorB != nil {
                    Button("重置") {
                        anchorA = nil
                        anchorB = nil
                    }
                    .font(.caption.bold())
                }
                Button("退出") {
                    liveRulerEnabled = false
                    anchorA = nil
                    anchorB = nil
                }
                .font(.caption.bold())
                .foregroundStyle(.secondary)
            }

            if let metrics = liveSegmentMetrics {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("A→B 沿线距离")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(TrackFormatters.distanceDetailed(metrics.alongTrackDistance))
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(.blue)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("直线 \(TrackFormatters.distance(metrics.straightLineDistance))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text("用时 \(TrackFormatters.duration(metrics.movingDuration))")
                            .font(.caption.monospacedDigit().bold())
                    }
                }
            } else {
                Text(anchorA == nil ? "点击蓝色路线上的第 1 个点（A 点）" : "已选 A 点，再点击路线上第 2 个点（B 点）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
    }

    // MARK: - Bottom Dashboard

    @ViewBuilder
    private var bottomDashboard: some View {
        if tracker.recordingState == .idle {
            idleControlCard
        } else {
            activeRecordingCard
        }
    }

    private var idleControlCard: some View {
        VStack(spacing: 14) {
            // Activity Mode Picker Pills
            HStack(spacing: 8) {
                ForEach(ActivityMode.allCases) { mode in
                    let isSelected = tracker.activityMode == mode
                    Button {
                        withAnimation(.snappy) {
                            tracker.activityMode = mode
                        }
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: mode.systemImage)
                                .font(.system(size: 16, weight: .semibold))
                            Text(mode.displayName)
                                .font(.caption.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .foregroundStyle(isSelected ? .white : .primary)
                        .background(
                            isSelected ? AnyShapeStyle(mode.tintColor) : AnyShapeStyle(Color.primary.opacity(0.06)),
                            in: RoundedRectangle(cornerRadius: 12)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            // Start Buttons
            HStack(spacing: 10) {
                Button {
                    followUser = true
                    tracker.startRecording(simulated: false)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "record.circle")
                            .font(.title3)
                        Text("开始记录轨迹")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .foregroundStyle(.white)
                    .background(
                        LinearGradient(
                            colors: [tracker.activityMode.tintColor, tracker.activityMode.tintColor.opacity(0.82)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        in: RoundedRectangle(cornerRadius: 16)
                    )
                }
                .buttonStyle(.plain)

                Button {
                    followUser = true
                    tracker.startRecording(simulated: true)
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "play.circle.fill")
                            .font(.title3)
                        Text("模拟测试")
                            .font(.caption2.bold())
                    }
                    .frame(width: 78)
                    .padding(.vertical, 10)
                    .foregroundStyle(.primary)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                Image(systemName: "lock.shield.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
                Text("开始后支持锁屏与后台持续高精度记录 · 数据纯本地存储")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
        .shadow(color: .black.opacity(0.16), radius: 14, y: 4)
    }

    private var activeRecordingCard: some View {
        VStack(spacing: 12) {
            // Live status header
            HStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusBadgeColor)
                        .frame(width: 9, height: 9)
                    Text(statusTitle)
                        .font(.caption.bold())
                        .foregroundStyle(statusBadgeColor)
                }

                Spacer()

                if let acc = tracker.currentAccuracy {
                    Text("GPS ±\(Int(acc))m")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(acc <= 15 ? .green : .orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                }
            }

            // Telemetry Hero Grid
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("累计距离")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(TrackFormatters.distance(tracker.totalDistance))
                        .font(.system(size: 34, weight: .heavy, design: .rounded).monospacedDigit())
                        .minimumScaleFactor(0.75)
                        .lineLimit(1)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text("用时")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(TrackFormatters.duration(tracker.elapsedDuration))
                        .font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
                }
            }

            Divider()

            HStack {
                metricCell(
                    title: tracker.activityMode.currentSpeedTitle,
                    value: TrackFormatters.speedOrPace(speedMps: tracker.currentSpeed, mode: tracker.activityMode)
                )
                Spacer()
                metricCell(
                    title: "累计爬升",
                    value: "+\(TrackFormatters.elevation(tracker.elevationGain))"
                )
                Spacer()
                metricCell(
                    title: "轨迹点",
                    value: "\(tracker.points.count)"
                )
            }

            if !tracker.lastFilterNote.isEmpty {
                Text(tracker.lastFilterNote)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lineLimit(1)
            }

            // Action Controls
            HStack(spacing: 10) {
                Button {
                    showAddWaypoint = true
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: "flag.badge.ellipsis")
                            .font(.system(size: 18, weight: .semibold))
                        Text("打点(\(tracker.waypoints.count))")
                            .font(.caption2.bold())
                    }
                    .frame(width: 72, height: 50)
                    .foregroundStyle(.purple)
                    .background(Color.purple.opacity(0.13), in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)

                Button {
                    if tracker.recordingState == .paused {
                        tracker.resumeRecording()
                    } else {
                        tracker.pauseRecording()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tracker.recordingState == .paused ? "play.fill" : "pause.fill")
                        Text(tracker.recordingState == .paused ? "继续记录" : "暂停")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .foregroundStyle(.white)
                    .background(
                        tracker.recordingState == .paused ? Color.green : Color.orange,
                        in: RoundedRectangle(cornerRadius: 14)
                    )
                }
                .buttonStyle(.plain)

                Button {
                    tripTitleInput = defaultTitleForCurrentTrip()
                    tripNotesInput = ""
                    showSaveSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "stop.fill")
                        Text("结束")
                            .font(.headline)
                    }
                    .frame(width: 92, height: 50)
                    .foregroundStyle(.white)
                    .background(Color.red, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
    }

    private func metricCell(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.monospacedDigit().bold())
        }
    }

    private var statusBadgeColor: Color {
        switch tracker.recordingState {
        case .recording: return .green
        case .autoPaused: return .orange
        case .paused: return .yellow
        case .idle: return .secondary
        }
    }

    private var statusTitle: String {
        let prefix = tracker.isSimulatedSession ? "模拟测试 · " : ""
        switch tracker.recordingState {
        case .recording: return "\(prefix)记录中 · 支持锁屏后台"
        case .autoPaused: return "\(prefix)静止自动暂停中"
        case .paused: return "\(prefix)已手动暂停"
        case .idle: return "就绪"
        }
    }

    // MARK: - Save & Settings Sheets

    private var saveTripSheet: some View {
        NavigationStack {
            Form {
                Section("行程概览") {
                    LabeledContent("距离", value: TrackFormatters.distanceDetailed(tracker.totalDistance))
                    LabeledContent("用时", value: TrackFormatters.duration(tracker.elapsedDuration))
                    LabeledContent("模式", value: tracker.activityMode.displayName)
                    LabeledContent("轨迹点 / 标记", value: "\(tracker.points.count) 点 / \(tracker.waypoints.count) 标记")
                }

                Section("行程命名与备注") {
                    TextField("行程标题", text: $tripTitleInput)
                    TextField("备注（可选）", text: $tripNotesInput, axis: .vertical)
                        .lineLimit(2...5)
                }

                if tracker.points.count < 2 {
                    Section {
                        Text("当前有效 GPS 点少于 2 个，无法保存为完整轨迹。建议继续移动或点击放弃。")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }

                Section {
                    Button("放弃本次记录", role: .destructive) {
                        showSaveSheet = false
                        showDiscardAlert = true
                    }
                }
            }
            .navigationTitle("保存本次出行")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("返回继续") { showSaveSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        liveRulerEnabled = false
                        anchorA = nil
                        anchorB = nil
                        if let record = tracker.finishRecording(
                            customTitle: tripTitleInput,
                            notes: tripNotesInput
                        ) {
                            modelContext.insert(record)
                            try? modelContext.save()
                            showSaveSheet = false
                            onSavedTrack(record)
                        } else {
                            showSaveSheet = false
                        }
                    }
                    .bold()
                    .disabled(tracker.points.count < 2)
                }
            }
        }
    }

    private var gpsFilterSettingsSheet: some View {
        NavigationStack {
            Form {
                Section("GPS 抗漂移精度门槛") {
                    Picker("最大允许误差", selection: $tracker.filterConfig.maxHorizontalAccuracy) {
                        Text("严格 (±15m)").tag(15.0)
                        Text("标准 (±25m)").tag(25.0)
                        Text("宽松 (±40m)").tag(40.0)
                    }
                    .pickerStyle(.segmented)
                    Text("丢弃定位误差大于该阈值的弱信号点，防止高楼/室内飘点虚增里程。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("自动暂停（Auto-Pause）") {
                    Toggle("静止时自动暂停计距与计时", isOn: $tracker.filterConfig.autoPauseEnabled)
                    if tracker.filterConfig.autoPauseEnabled {
                        Stepper(
                            "静止触发延迟：\(Int(tracker.filterConfig.autoPauseIdleSeconds)) 秒",
                            value: $tracker.filterConfig.autoPauseIdleSeconds,
                            in: 4...20,
                            step: 2
                        )
                    }
                }

                Section("锁屏后台定位说明") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("1. 开始记录后，状态栏会出现蓝色定位标识，此时可直接锁屏或切到微信，迹尺会在后台持续记录。")
                        Text("2. 建议前往 iPhone「设置 → 隐私与安全性 → 定位服务 → 迹尺」选择「始终」，并开启「精确位置」。")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Button("打开系统定位设置") {
                        tracker.openSystemSettings()
                    }
                }
            }
            .navigationTitle("记录与滤波设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showSettingsSheet = false }
                }
            }
        }
    }

    // MARK: - Helpers

    private func handleLiveRulerTap(_ snapped: RouteAnchor) {
        if anchorA == nil {
            anchorA = snapped
        } else if anchorB == nil {
            anchorB = snapped
        } else if let a = anchorA, let b = anchorB {
            let distToA = abs(snapped.cumulativeDistance - a.cumulativeDistance)
            let distToB = abs(snapped.cumulativeDistance - b.cumulativeDistance)
            if distToA <= distToB {
                anchorA = snapped
            } else {
                anchorB = snapped
            }
        }
    }

    private func defaultTitleForCurrentTrip() -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "M月d日 HH:mm"
        let prefix = tracker.isSimulatedSession ? "模拟" : ""
        return "\(df.string(from: Date())) \(prefix)\(tracker.activityMode.displayName)"
    }
}
