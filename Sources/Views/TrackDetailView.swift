import SwiftData
import SwiftUI
import UIKit

struct TrackDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var colorScheme
    @Environment(ThemeManager.self) private var theme
    @Bindable var record: TrackRecord

    @State private var points: [TrackPoint] = []
    @State private var waypoints: [TrackWaypoint] = []
    @State private var places: [PlaceVisit] = []

    @State private var mapStyle: MapStyleOption = .standard
    @State private var colorMode: RouteColorMode = .solid
    @State private var milestoneInterval: MilestoneInterval = .oneKm
    @State private var fitTrigger: Int = 0

    // Two-Point Segment Ruler State
    @State private var rulerModeEnabled: Bool = true
    @State private var anchorA: RouteAnchor?
    @State private var anchorB: RouteAnchor?
    @State private var chartCursorAnchor: RouteAnchor?

    // Sheets & Export
    @State private var selectedWaypoint: TrackWaypoint?
    @State private var selectedPlace: PlaceVisit?
    @State private var showThemeSheet: Bool = false
    @State private var showEditSheet: Bool = false
    @State private var editTitle: String = ""
    @State private var editNotes: String = ""
    @State private var editMode: ActivityMode = .daily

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
                if !places.isEmpty {
                    placesTimelineSection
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
            .padding(.top, 6)
            .padding(.bottom, 28)
        }
        .background {
            ZStack {
                theme.pageBackground.ignoresSafeArea()
                Circle()
                    .fill(theme.accent.opacity(0.16))
                    .frame(width: 280, height: 280)
                    .blur(radius: 70)
                    .offset(x: 120, y: -140)
                Circle()
                    .fill(FreshPalette.lavender.opacity(0.12))
                    .frame(width: 260, height: 260)
                    .blur(radius: 70)
                    .offset(x: -120, y: 220)
            }
            .ignoresSafeArea()
        }
        .navigationTitle(record.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        showThemeSheet = true
                    } label: {
                        Label("主题、路线颜色与地图地名", systemImage: "paintpalette")
                    }

                    Button {
                        generatePosterAndShow()
                    } label: {
                        Label("生成小清新海报", systemImage: "photo.artframe")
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
                            .font(.body.weight(.medium))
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
        .sheet(item: $selectedPlace) { place in
            PlaceDetailSheet(place: place)
        }
        .sheet(isPresented: $showThemeSheet) {
            ThemePickerSheet(theme: theme)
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

    // MARK: - Map Section

    private var mapSection: some View {
        ZStack(alignment: .topTrailing) {
            TrackMapView(
                points: points,
                waypoints: waypoints,
                places: places,
                activityMode: record.activityMode,
                mapStyle: mapStyle,
                colorMode: colorMode,
                routeColorKey: "\(theme.colorTheme.rawValue)-\(theme.routeLineColor.rawValue)",
                customRouteUIColor: theme.resolvedRouteUIColor,
                showMapPOIs: theme.showMapPOIs,
                milestoneInterval: milestoneInterval,
                appearanceMode: theme.appearanceMode,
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
                },
                onSelectPlace: { place in
                    selectedPlace = place
                }
            )
            .frame(height: 380)
            .clipShape(RoundedRectangle(cornerRadius: 24))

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
                        Image(systemName: "ruler")
                        Text("两点测距")
                            .font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .foregroundStyle(rulerModeEnabled ? .white : .primary)
                    .background(
                        rulerModeEnabled ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.ultraThinMaterial),
                        in: Capsule()
                    )
                    .shadow(color: .black.opacity(0.10), radius: 6, y: 2)
                }
                .buttonStyle(.plain)

                HStack(spacing: 8) {
                    Button {
                        fitTrigger += 1
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 36, height: 36)
                            .background(.ultraThinMaterial, in: Circle())
                            .shadow(color: .black.opacity(0.08), radius: 5, y: 2)
                    }
                    .buttonStyle(.plain)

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
                        Picker("里程碑间隔", selection: $milestoneInterval) {
                            ForEach(MilestoneInterval.allCases) { interval in
                                Text(interval.displayName).tag(interval)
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
                            Label("更改路线颜色…", systemImage: "paintpalette")
                        }
                    } label: {
                        Image(systemName: "square.3.layers.3d")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 36, height: 36)
                            .background(.ultraThinMaterial, in: Circle())
                            .shadow(color: .black.opacity(0.08), radius: 5, y: 2)
                    }
                }
            }
            .padding(12)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 24)
                .stroke(theme.hairline, lineWidth: 1)
        )
    }

    // MARK: - Two-Point Segment Ruler Card

    private var rulerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("两点区间测距", systemImage: "ruler")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.accent)

                Spacer()

                if anchorA != nil && anchorB != nil {
                    Button {
                        let tmp = anchorA
                        anchorA = anchorB
                        anchorB = tmp
                    } label: {
                        Label("互换", systemImage: "arrow.left.arrow.right")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .tint(theme.accent)

                    Button("清除") {
                        anchorA = nil
                        anchorB = nil
                    }
                    .font(.caption.weight(.medium))
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .tint(.secondary)
                } else if points.count >= 2 {
                    Button("快速选段") {
                        anchorA = RouteMath.anchor(atDistance: totalDistance * 0.2, in: points)
                        anchorB = RouteMath.anchor(atDistance: totalDistance * 0.65, in: points)
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .tint(theme.accent)
                    .controlSize(.mini)
                }
            }

            if let metrics = segmentMetrics {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("A → B 沿线距离")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(TrackFormatters.distance(metrics.alongTrackDistance))
                            .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(theme.accent)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("精确米数")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text("\(Int(round(metrics.alongTrackDistance))) m")
                            .font(.headline.monospacedDigit())
                    }
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    segmentMiniStat(
                        icon: "line.diagonal",
                        title: "两点直线",
                        value: TrackFormatters.distance(metrics.straightLineDistance),
                        tint: FreshPalette.apricot
                    )
                    segmentMiniStat(
                        icon: "clock",
                        title: "区间耗时",
                        value: TrackFormatters.duration(metrics.movingDuration),
                        tint: FreshPalette.lavender
                    )
                    segmentMiniStat(
                        icon: "speedometer",
                        title: record.activityMode.speedMetricTitle,
                        value: TrackFormatters.speedOrPace(speedMps: metrics.averageSpeed, mode: record.activityMode),
                        tint: FreshPalette.sky
                    )
                    segmentMiniStat(
                        icon: "mountain.2",
                        title: "爬升 / 下降",
                        value: "+\(Int(round(metrics.elevationGain)))m / -\(Int(round(metrics.elevationLoss)))m",
                        tint: theme.accent
                    )
                }

                VStack(spacing: 4) {
                    DualRangeSlider(
                        lowerValue: sliderABinding,
                        upperValue: sliderBBinding,
                        totalRange: 0...totalDistance
                    )
                    HStack {
                        Text("A: \(TrackFormatters.distance(anchorA?.cumulativeDistance ?? 0))")
                            .foregroundStyle(theme.accent)
                        Spacer()
                        Text("滑动滑块或轻点路线微调")
                            .foregroundStyle(.tertiary)
                        Spacer()
                        Text("B: \(TrackFormatters.distance(anchorB?.cumulativeDistance ?? totalDistance))")
                            .foregroundStyle(FreshPalette.apricot)
                    }
                    .font(.caption2.monospacedDigit())
                }
            } else {
                HStack(spacing: 10) {
                    Image(systemName: anchorA == nil ? "hand.tap" : "mappin.and.ellipse")
                        .font(.title3)
                        .foregroundStyle(anchorA == nil ? theme.accent : FreshPalette.apricot)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(anchorA == nil ? "轻点路线任意位置设 A 点" : "已选 A 点，再轻点另一处设 B 点")
                            .font(.subheadline.weight(.medium))
                        Text("自动吸附最近路线点，也可以直接点右上角「快速选段」")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.subtleSurface, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .padding(16)
        .jellyGlass(theme: theme, cornerRadius: 22)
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
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(9)
        .jellyInnerWell(theme: theme, cornerRadius: 13)
    }

    // MARK: - Visited Places Timeline

    private var placesTimelineSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("当日停留地点 (\(places.count))", systemImage: "mappin.and.ellipse")
                .font(.subheadline.weight(.semibold))

            VStack(spacing: 0) {
                ForEach(Array(places.enumerated()), id: \.element.id) { index, place in
                    Button {
                        selectedPlace = place
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            VStack(spacing: 0) {
                                Circle()
                                    .fill(FreshPalette.lavender)
                                    .frame(width: 9, height: 9)
                                    .padding(.top, 5)
                                if index < places.count - 1 {
                                    Rectangle()
                                        .fill(FreshPalette.lavender.opacity(0.28))
                                        .frame(width: 2, height: 34)
                                }
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(place.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Text(TrackFormatters.dwellSummary(place.dwellDuration))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(theme.accent)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(theme.accent.opacity(0.12), in: Capsule())
                                }

                                HStack(spacing: 6) {
                                    let arrivalStr = TrackFormatters.hourMinute(place.arrivalDate)
                                    let departStr = place.departureDate.map { TrackFormatters.hourMinute($0) } ?? "至今"
                                    Text("\(arrivalStr) - \(departStr)")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    if !place.address.isEmpty {
                                        Text("· \(place.address)")
                                            .font(.caption)
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            .padding(.bottom, index < places.count - 1 ? 12 : 2)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .jellyGlass(theme: theme, cornerRadius: 22)
    }

    // MARK: - Summary Grid

    private var summaryGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(record.activityMode.displayName, systemImage: record.activityMode.systemImage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(theme.accent, in: Capsule())

                Text(TrackFormatters.shortDateTime(record.startDate))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                Text("\(record.pointCount) 点")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            LazyVGrid(
                columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())],
                spacing: 8
            ) {
                summaryCard(title: "当日总里程", value: TrackFormatters.distance(record.totalDistance))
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
        .padding(16)
        .jellyGlass(theme: theme, cornerRadius: 22)
    }

    private func summaryCard(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.monospacedDigit().weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .jellyInnerWell(theme: theme, cornerRadius: 13)
    }

    // MARK: - Waypoints & Notes

    private var waypointsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("途中随手标记 (\(waypoints.count))", systemImage: "bookmark.fill")
                .font(.subheadline.weight(.semibold))

            ForEach(waypoints) { wp in
                Button {
                    selectedWaypoint = wp
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: wp.photoFileName != nil ? "camera.fill" : "bookmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(FreshPalette.apricot)
                            .frame(width: 34, height: 34)
                            .background(FreshPalette.apricot.opacity(0.14), in: Circle())

                        VStack(alignment: .leading, spacing: 2) {
                            Text(wp.title)
                                .font(.subheadline.weight(.semibold))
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
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .background(theme.subtleSurface, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .jellyGlass(theme: theme, cornerRadius: 22)
    }

    private var notesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("日记备注", systemImage: "note.text")
                .font(.subheadline.weight(.semibold))
            Text(record.notes)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .jellyGlass(theme: theme, cornerRadius: 22)
    }

    // MARK: - Sheets

    private var editTrackSheet: some View {
        NavigationStack {
            Form {
                Section("标题与标签") {
                    TextField("今日日记标题", text: $editTitle)
                    Picker("出行分类", selection: $editMode) {
                        ForEach(ActivityMode.allCases) { mode in
                            Label(mode.displayName, systemImage: mode.systemImage).tag(mode)
                        }
                    }
                }
                Section("日记随笔") {
                    TextField("写点今天的记录...", text: $editNotes, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle("编辑足迹日记")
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
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                        .padding(.horizontal)

                    if let banner = posterSaveBanner {
                        Text(banner)
                            .font(.caption.bold())
                            .foregroundStyle(theme.accent)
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
                        .tint(theme.accent)

                        Button {
                            shareItems = [img]
                            showPosterSheet = false
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                                showShareSheet = true
                            }
                        } label: {
                            Label("分享", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.horizontal)
                }
            }
            .padding(.vertical)
            .background {
            ZStack {
                theme.pageBackground.ignoresSafeArea()
                Circle()
                    .fill(theme.accent.opacity(0.16))
                    .frame(width: 280, height: 280)
                    .blur(radius: 70)
                    .offset(x: 120, y: -140)
                Circle()
                    .fill(FreshPalette.lavender.opacity(0.12))
                    .frame(width: 260, height: 260)
                    .blur(radius: 70)
                    .offset(x: -120, y: 220)
            }
            .ignoresSafeArea()
        }
            .navigationTitle("每日足迹海报")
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
        places = record.decodedPlaces()
        fitTrigger += 1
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
            // Ignore write errors
        }
    }

    private func generatePosterAndShow() {
        guard !isGeneratingPoster else { return }
        isGeneratingPoster = true
        posterSaveBanner = nil
        let isDarkPoster = (theme.appearanceMode == .dark) || (theme.appearanceMode == .system && colorScheme == .dark)
        Task {
            let image = await PosterGenerator.generatePoster(
                for: record,
                points: points,
                colorMode: colorMode,
                routeUIColor: theme.resolvedRouteUIColor,
                mapStyle: mapStyle,
                showMapPOIs: theme.showMapPOIs,
                isDark: isDarkPoster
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
