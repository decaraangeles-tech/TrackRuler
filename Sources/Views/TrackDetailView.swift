import SwiftData
import SwiftUI
import UIKit

struct TrackDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var record: TrackRecord

    @State private var points: [TrackPoint] = []
    @State private var waypoints: [TrackWaypoint] = []

    @State private var mapStyle: MapStyleOption = .standard
    @State private var colorMode: RouteColorMode = .speed
    @State private var milestoneInterval: MilestoneInterval = .oneKm
    @State private var fitTrigger: Int = 0

    // Two-Point Segment Ruler State
    @State private var rulerModeEnabled: Bool = true
    @State private var anchorA: RouteAnchor?
    @State private var anchorB: RouteAnchor?
    @State private var chartCursorAnchor: RouteAnchor?

    // Sheets & Export
    @State private var selectedWaypoint: TrackWaypoint?
    @State private var showEditSheet: Bool = false
    @State private var editTitle: String = ""
    @State private var editNotes: String = ""
    @State private var editMode: ActivityMode = .walking

    @State private var shareItems: [Any] = []
    @State private var showShareSheet: Bool = false
    @State private var isGeneratingPoster: Bool = false
    @State private var posterPreviewImage: UIImage?
    @State private var showPosterSheet: Bool = false
    @State private var posterSaveBanner: String?

    private var totalDistance: Double {
        max(1.0, points.last?.cumulativeDistance ?? record.totalDistance)
    }

    private var segmentMetrics: SegmentMetrics? {
        guard let a = anchorA, let b = anchorB else { return nil }
        return RouteMath.computeSegmentMetrics(points: points, anchorA: a, anchorB: b)
    }

    private var sliderABinding: Binding<Double> {
        Binding(
            get: { anchorA?.cumulativeDistance ?? 0 },
            set: { newDist in
                anchorA = RouteMath.anchor(atDistance: newDist, in: points)
            }
        )
    }

    private var sliderBBinding: Binding<Double> {
        Binding(
            get: { anchorB?.cumulativeDistance ?? totalDistance },
            set: { newDist in
                anchorB = RouteMath.anchor(atDistance: newDist, in: points)
            }
        )
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                mapSection
                if rulerModeEnabled {
                    rulerSection
                }
                summaryGrid
                if points.count >= 2 {
                    ElevationSpeedChartView(
                        points: points,
                        activityMode: record.activityMode,
                        anchorA: anchorA,
                        anchorB: anchorB,
                        cursorAnchor: $chartCursorAnchor
                    )
                }
                if !waypoints.isEmpty {
                    waypointsSection
                }
                if !record.notes.isEmpty {
                    notesSection
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 28)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(record.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        generatePosterAndShow()
                    } label: {
                        Label("生成路线海报", systemImage: "photo.artframe")
                    }

                    Button {
                        exportGPXAndShare()
                    } label: {
                        Label("导出 GPX 轨迹文件", systemImage: "square.and.arrow.up")
                    }

                    Divider()

                    Button {
                        editTitle = record.title
                        editNotes = record.notes
                        editMode = record.activityMode
                        showEditSheet = true
                    } label: {
                        Label("编辑名称与备注", systemImage: "pencil")
                    }
                } label: {
                    if isGeneratingPoster {
                        ProgressView()
                    } else {
                        Image(systemName: "ellipsis.circle")
                            .font(.body.weight(.semibold))
                    }
                }
            }
        }
        .onAppear {
            loadDecodedData()
        }
        .sheet(item: $selectedWaypoint) { wp in
            WaypointDetailSheet(waypoint: wp)
        }
        .sheet(isPresented: $showEditSheet) {
            editTrackSheet
        }
        .sheet(isPresented: $showShareSheet) {
            ShareSheet(items: shareItems)
        }
        .sheet(isPresented: $showPosterSheet) {
            posterPreviewSheet
        }
    }

    // MARK: - Interactive Map Section

    private var mapSection: some View {
        ZStack(alignment: .topTrailing) {
            TrackMapView(
                points: points,
                waypoints: waypoints,
                activityMode: record.activityMode,
                mapStyle: mapStyle,
                colorMode: colorMode,
                milestoneInterval: milestoneInterval,
                showsUserLocation: false,
                followUserLocation: false,
                userLocation: nil,
                rulerModeEnabled: rulerModeEnabled,
                anchorA: rulerModeEnabled ? anchorA : nil,
                anchorB: rulerModeEnabled ? anchorB : nil,
                chartCursorAnchor: chartCursorAnchor,
                fitRouteTrigger: fitTrigger,
                recenterUserTrigger: 0,
                onTapRouteAnchor: { snapped in
                    handleRouteTap(snapped)
                },
                onDragRulerAnchor: { isA, snapped in
                    if isA { anchorA = snapped } else { anchorB = snapped }
                },
                onSelectWaypoint: { wp in
                    selectedWaypoint = wp
                }
            )
            .frame(height: 390)
            .clipShape(RoundedRectangle(cornerRadius: 20))

            // Top-right controls
            VStack(spacing: 8) {
                Button {
                    withAnimation(.snappy) {
                        rulerModeEnabled.toggle()
                        if !rulerModeEnabled {
                            anchorA = nil
                            anchorB = nil
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "ruler.fill")
                        Text("两点测距")
                            .font(.caption.bold())
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .foregroundStyle(rulerModeEnabled ? .white : .primary)
                    .background(
                        rulerModeEnabled ? AnyShapeStyle(Color.blue) : AnyShapeStyle(.ultraThinMaterial),
                        in: Capsule()
                    )
                    .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
                }
                .buttonStyle(.plain)

                HStack(spacing: 8) {
                    Button {
                        fitTrigger += 1
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: 36, height: 36)
                            .background(.ultraThinMaterial, in: Circle())
                            .shadow(color: .black.opacity(0.16), radius: 4, y: 2)
                    }
                    .buttonStyle(.plain)

                    Menu {
                        Picker("地图图层", selection: $mapStyle) {
                            ForEach(MapStyleOption.allCases) { style in
                                Label(style.displayName, systemImage: style.systemImage).tag(style)
                            }
                        }
                        Picker("路线颜色", selection: $colorMode) {
                            ForEach(RouteColorMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        Picker("里程碑间隔", selection: $milestoneInterval) {
                            ForEach(MilestoneInterval.allCases) { interval in
                                Text(interval.displayName).tag(interval)
                            }
                        }
                    } label: {
                        Image(systemName: "square.3.layers.3d")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: 36, height: 36)
                            .background(.ultraThinMaterial, in: Circle())
                            .shadow(color: .black.opacity(0.16), radius: 4, y: 2)
                    }
                }
            }
            .padding(12)

            // Speed color legend pill (bottom-left of map)
            if colorMode == .speed && segmentMetrics == nil {
                VStack {
                    Spacer()
                    HStack {
                        HStack(spacing: 6) {
                            Text("慢")
                                .font(.caption2.bold())
                            LinearGradient(
                                colors: [.green, .yellow, .red],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: 56, height: 6)
                            .clipShape(Capsule())
                            Text("快")
                                .font(.caption2.bold())
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.ultraThinMaterial, in: Capsule())
                        Spacer()
                    }
                    .padding(10)
                }
            }
        }
        .shadow(color: .black.opacity(0.10), radius: 10, y: 4)
    }

    // MARK: - Two-Point Segment Ruler Card (核心交互区)

    private var rulerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("两点区间测距尺", systemImage: "ruler.fill")
                    .font(.headline)
                    .foregroundStyle(.blue)

                Spacer()

                if anchorA != nil && anchorB != nil {
                    Button {
                        let tmp = anchorA
                        anchorA = anchorB
                        anchorB = tmp
                    } label: {
                        Label("互换", systemImage: "arrow.left.arrow.right")
                            .font(.caption.bold())
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                    Button("清除") {
                        anchorA = nil
                        anchorB = nil
                    }
                    .font(.caption.bold())
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .tint(.secondary)
                } else if points.count >= 2 {
                    Button("快速选段") {
                        anchorA = RouteMath.anchor(atDistance: totalDistance * 0.2, in: points)
                        anchorB = RouteMath.anchor(atDistance: totalDistance * 0.65, in: points)
                    }
                    .font(.caption.bold())
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                }
            }

            if let metrics = segmentMetrics {
                // Hero measured distance readout
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("A → B 沿线实际距离")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(TrackFormatters.distance(metrics.alongTrackDistance))
                            .font(.system(size: 32, weight: .heavy, design: .rounded).monospacedDigit())
                            .foregroundStyle(.blue)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("精确米数")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text("\(Int(round(metrics.alongTrackDistance))) m")
                            .font(.title3.monospacedDigit().bold())
                            .foregroundStyle(.primary)
                    }
                }

                // 4 sub-metrics for A -> B
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    segmentMiniStat(
                        icon: "line.diagonal",
                        title: "两点直线距离",
                        value: TrackFormatters.distance(metrics.straightLineDistance),
                        tint: .orange
                    )
                    segmentMiniStat(
                        icon: "timer",
                        title: "区间耗时",
                        value: TrackFormatters.duration(metrics.movingDuration),
                        tint: .purple
                    )
                    segmentMiniStat(
                        icon: "speedometer",
                        title: record.activityMode.speedMetricTitle,
                        value: TrackFormatters.speedOrPace(speedMps: metrics.averageSpeed, mode: record.activityMode),
                        tint: .teal
                    )
                    segmentMiniStat(
                        icon: "mountain.2.fill",
                        title: "爬升 / 下降",
                        value: "+\(Int(round(metrics.elevationGain)))m / -\(Int(round(metrics.elevationLoss)))m",
                        tint: .green
                    )
                }

                // Dual Range Slider synced with A & B on map
                VStack(spacing: 4) {
                    DualRangeSlider(
                        lowerValue: sliderABinding,
                        upperValue: sliderBBinding,
                        totalRange: 0...totalDistance
                    )
                    HStack {
                        Text("A: \(TrackFormatters.distance(anchorA?.cumulativeDistance ?? 0))")
                            .foregroundStyle(.blue)
                        Spacer()
                        Text("可拖动 A/B 滑块或在地图上直接点击路线微调")
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer()
                        Text("B: \(TrackFormatters.distance(anchorB?.cumulativeDistance ?? totalDistance))")
                            .foregroundStyle(.orange)
                    }
                    .font(.caption2.monospacedDigit().weight(.medium))
                }
            } else {
                HStack(spacing: 10) {
                    Image(systemName: anchorA == nil ? "hand.tap.fill" : "mappin.and.ellipse")
                        .font(.title3)
                        .foregroundStyle(anchorA == nil ? .blue : .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(anchorA == nil ? "点击地图路线上的第 1 个点设为 A 点" : "已选 A 点（\(TrackFormatters.distance(anchorA?.cumulativeDistance ?? 0))），请再点击第 2 个点设为 B 点")
                            .font(.subheadline.weight(.medium))
                        Text("系统会自动吸附到路线最近点，也支持长按拖动 A/B 标记或点右上角「快速选段」")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.blue.opacity(0.24), lineWidth: 1)
        )
    }

    private func segmentMiniStat(icon: String, title: String, value: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption.bold())
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.subheadline.monospacedDigit().bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(9)
        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 11))
    }

    // MARK: - Full Trip Summary Grid

    private var summaryGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(record.activityMode.displayName, systemImage: record.activityMode.systemImage)
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(record.activityMode.tintColor, in: Capsule())

                Text(TrackFormatters.shortDateTime(record.startDate))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                Text("\(record.pointCount) 定位点")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            LazyVGrid(
                columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())],
                spacing: 10
            ) {
                summaryCard(title: "总里程", value: TrackFormatters.distance(record.totalDistance))
                summaryCard(title: "移动时长", value: TrackFormatters.duration(record.movingDuration))
                summaryCard(
                    title: record.activityMode.speedMetricTitle,
                    value: TrackFormatters.speedOrPace(speedMps: record.averageSpeed, mode: record.activityMode)
                )
                summaryCard(title: "最高时速", value: TrackFormatters.speedKmh(speedMps: record.maxSpeed))
                summaryCard(title: "累计爬升", value: "+\(TrackFormatters.elevation(record.elevationGain))")
                summaryCard(title: "累计下降", value: "-\(TrackFormatters.elevation(record.elevationLoss))")
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func summaryCard(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.monospacedDigit().bold())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Waypoints & Notes

    private var waypointsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("途中标记 (\(waypoints.count))", systemImage: "flag.fill")
                .font(.headline)

            ForEach(waypoints) { wp in
                Button {
                    selectedWaypoint = wp
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: wp.photoFileName != nil ? "camera.fill" : "mappin.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.purple)
                            .frame(width: 34, height: 34)
                            .background(Color.purple.opacity(0.12), in: Circle())

                        VStack(alignment: .leading, spacing: 2) {
                            Text(wp.title)
                                .font(.subheadline.bold())
                                .foregroundStyle(.primary)
                            if !wp.note.isEmpty {
                                Text(wp.note)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }

                        Spacer()

                        Text(TrackFormatters.distance(wp.distanceOffset))
                            .font(.caption.monospacedDigit().bold())
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var notesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("行程备注", systemImage: "note.text")
                .font(.headline)
            Text(record.notes)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - Edit & Poster Sheets

    private var editTrackSheet: some View {
        NavigationStack {
            Form {
                Section("标题与模式") {
                    TextField("行程标题", text: $editTitle)
                    Picker("出行模式", selection: $editMode) {
                        ForEach(ActivityMode.allCases) { mode in
                            Label(mode.displayName, systemImage: mode.systemImage).tag(mode)
                        }
                    }
                }
                Section("备注") {
                    TextField("补充路况、感受或备忘...", text: $editNotes, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle("编辑行程")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showEditSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let trimmed = editTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty { record.title = trimmed }
                        record.notes = editNotes
                        record.activityMode = editMode
                        try? modelContext.save()
                        showEditSheet = false
                    }
                    .bold()
                }
            }
        }
    }

    private var posterPreviewSheet: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if let img = posterPreviewImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
                        .padding(.horizontal)

                    if let banner = posterSaveBanner {
                        Text(banner)
                            .font(.caption.bold())
                            .foregroundStyle(.green)
                    }

                    HStack(spacing: 12) {
                        Button {
                            UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
                            posterSaveBanner = "已保存到系统相册"
                        } label: {
                            Label("保存到相册", systemImage: "square.and.arrow.down")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)

                        Button {
                            shareItems = [img]
                            showPosterSheet = false
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                                showShareSheet = true
                            }
                        } label: {
                            Label("系统分享", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.horizontal)
                }
            }
            .padding(.vertical)
            .navigationTitle("路线分享海报")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showPosterSheet = false }
                }
            }
        }
    }

    // MARK: - Actions

    private func loadDecodedData() {
        points = record.decodedPoints()
        waypoints = record.decodedWaypoints()
        fitTrigger += 1
        // Pre-select a helpful sample interval on demo tracks so user immediately sees A/B ruler in action
        if record.isDemo && anchorA == nil && anchorB == nil && points.count >= 4 {
            let total = points.last?.cumulativeDistance ?? 0
            anchorA = RouteMath.anchor(atDistance: total * 0.18, in: points)
            anchorB = RouteMath.anchor(atDistance: total * 0.56, in: points)
        }
    }

    private func handleRouteTap(_ snapped: RouteAnchor) {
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

    private func exportGPXAndShare() {
        do {
            let url = try GPXCodec.writeTempGPXFile(record: record)
            shareItems = [url]
            showShareSheet = true
        } catch {
            // Silently ignore write error
        }
    }

    private func generatePosterAndShow() {
        guard !isGeneratingPoster else { return }
        isGeneratingPoster = true
        posterSaveBanner = nil
        Task {
            let image = await PosterGenerator.generatePoster(
                for: record,
                points: points,
                colorMode: colorMode,
                mapStyle: mapStyle
            )
            await MainActor.run {
                isGeneratingPoster = false
                if let image {
                    posterPreviewImage = image
                    showPosterSheet = true
                }
            }
        }
    }
}
