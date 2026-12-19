import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct HistoryTabView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ThemeManager.self) private var theme
    @Query(sort: \TrackRecord.startDate, order: .reverse) private var tracks: [TrackRecord]

    @State private var selectedFilter: ActivityMode? = nil
    @State private var showGPXImporter: Bool = false
    @State private var showThemeSheet: Bool = false
    @State private var importErrorMessage: String?
    @State private var navPath = NavigationPath()

    private var visibleTracks: [TrackRecord] {
        let nonEmpty = tracks.filter { $0.pointCount >= 2 || !$0.decodedPlaces().isEmpty }
        guard let filter = selectedFilter else { return nonEmpty }
        return nonEmpty.filter { $0.activityMode == filter }
    }

    private var totalDistanceMeters: Double {
        visibleTracks.reduce(0) { $0 + $1.totalDistance }
    }

    private var totalPlacesCount: Int {
        visibleTracks.reduce(0) { $0 + $1.decodedPlaces().count }
    }

    var body: some View {
        NavigationStack(path: $navPath) {
            ScrollView {
                VStack(spacing: 14) {
                    heroSummaryCard
                    filterRow

                    if visibleTracks.isEmpty {
                        ContentUnavailableView(
                            "还没有足迹日记",
                            systemImage: "leaf",
                            description: Text("打开定位后每天会自动为你记录去过的地方；也可以点右上角导入 GPX 或加载示例。")
                        )
                        .padding(.top, 36)
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(visibleTracks) { record in
                                NavigationLink(value: record.id) {
                                    diaryCard(record)
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button("删除这条日记", role: .destructive) {
                                        deleteRecord(record)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(jellyBackdrop)
            .navigationTitle("足迹日记")
            .navigationDestination(for: UUID.self) { trackID in
                if let target = tracks.first(where: { $0.id == trackID }) {
                    TrackDetailView(record: target)
                } else {
                    ContentUnavailableView("日记不存在", systemImage: "exclamationmark.triangle")
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showThemeSheet = true
                    } label: {
                        Image(systemName: "paintpalette.fill")
                            .foregroundStyle(theme.accent)
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showGPXImporter = true
                        } label: {
                            Label("导入 GPX 文件", systemImage: "square.and.arrow.down")
                        }

                        Button {
                            loadDemoTracks()
                        } label: {
                            Label("加载示例足迹", systemImage: "sparkles")
                        }
                    } label: {
                        Image(systemName: "plus.circle")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(theme.accent)
                    }
                }
            }
            .sheet(isPresented: $showThemeSheet) {
                ThemePickerSheet(theme: theme)
            }
            .fileImporter(
                isPresented: $showGPXImporter,
                allowedContentTypes: [.gpx, .xml],
                allowsMultipleSelection: false
            ) { result in
                handleGPXImport(result)
            }
            .alert("导入失败", isPresented: Binding(
                get: { importErrorMessage != nil },
                set: { if !$0 { importErrorMessage = nil } }
            )) {
                Button("好的", role: .cancel) {}
            } message: {
                Text(importErrorMessage ?? "")
            }
        }
    }

    // MARK: - Hero Card

    private var heroSummaryCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text("累计记录里程")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.85))
                Text(TrackFormatters.distance(totalDistanceMeters))
                    .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                Text("自动记录每一天走过的世界")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.8))
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 8) {
                HStack(spacing: 14) {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("天数")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.78))
                        Text("\(visibleTracks.count) 天")
                            .font(.subheadline.monospacedDigit().bold())
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("地点")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.78))
                        Text("\(totalPlacesCount) 处")
                            .font(.subheadline.monospacedDigit().bold())
                            .foregroundStyle(.white)
                    }
                }
            }
        }
        .padding(20)
        .background(theme.heroGradient, in: RoundedRectangle(cornerRadius: 24))
    }

    private var filterRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip(title: "全部", mode: nil)
                ForEach(ActivityMode.allCases) { mode in
                    filterChip(title: mode.displayName, mode: mode)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func filterChip(title: String, mode: ActivityMode?) -> some View {
        let active = selectedFilter == mode
        return Button {
            withAnimation(.snappy) {
                selectedFilter = mode
            }
        } label: {
            HStack(spacing: 5) {
                if let mode {
                    Image(systemName: mode.systemImage)
                        .font(.caption2)
                }
                Text(title)
                    .font(.caption.weight(.medium))
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .foregroundStyle(active ? .white : .primary)
            .jellyCapsule(theme: theme, active: active)
        }
        .buttonStyle(JellyPressStyle())
    }

    // MARK: - Minimalist Diary Card

    private func diaryCard(_ record: TrackRecord) -> some View {
        let places = record.decodedPlaces()

        return HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 2) {
                Text(monthLabel(record.startDate))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(theme.accent)
                Text(dayNumberLabel(record.startDate))
                    .font(.title3.monospacedDigit().bold())
                    .foregroundStyle(.primary)
            }
            .frame(width: 48, height: 52)
            .jellyInnerWell(theme: theme, cornerRadius: 15)

            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline) {
                    Text(record.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer()
                    Text(TrackFormatters.distance(record.totalDistance))
                        .font(.headline.monospacedDigit().weight(.bold))
                        .foregroundStyle(theme.accent)
                }

                if !places.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.caption2)
                            .foregroundStyle(FreshPalette.lavender)
                        Text(places.map(\.name).joined(separator: " → "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                HStack(spacing: 12) {
                    Label(TrackFormatters.duration(record.movingDuration), systemImage: "clock")
                    Label(record.activityMode.displayName, systemImage: record.activityMode.systemImage)
                    Spacer()
                    if record.isDemo {
                        Text("示例")
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(theme.accent.opacity(0.14), in: Capsule())
                            .foregroundStyle(theme.accent)
                    }
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)
            }
        }
        .padding(15)
        .jellyGlass(theme: theme, cornerRadius: 22)
    }

    private var jellyBackdrop: some View {
        ZStack {
            theme.pageBackground.ignoresSafeArea()
            Circle()
                .fill(theme.accent.opacity(0.18))
                .frame(width: 280, height: 280)
                .blur(radius: 65)
                .offset(x: -110, y: -220)
            Circle()
                .fill(FreshPalette.sky.opacity(0.14))
                .frame(width: 260, height: 260)
                .blur(radius: 65)
                .offset(x: 130, y: 120)
        }
        .ignoresSafeArea()
    }

    private func monthLabel(_ date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "M月"
        return df.string(from: date)
    }

    private func dayNumberLabel(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "dd"
        return df.string(from: date)
    }

    // MARK: - Actions

    private func deleteRecord(_ record: TrackRecord) {
        for wp in record.decodedWaypoints() {
            if let photo = wp.photoFileName {
                WaypointPhotoStore.deleteImage(named: photo)
            }
        }
        modelContext.delete(record)
        try? modelContext.save()
    }

    private func loadDemoTracks() {
        for demo in DemoTrackFactory.makeInitialDemoTracks() {
            modelContext.insert(demo)
        }
        try? modelContext.save()
    }

    private func handleGPXImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            importErrorMessage = error.localizedDescription
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            do {
                let data = try Data(contentsOf: url)
                let fallback = url.deletingPathExtension().lastPathComponent
                let parsed = try GPXCodec.parseGPX(data: data, fallbackTitle: fallback)
                let record = TrackRecord(
                    title: parsed.title,
                    notes: parsed.notes,
                    activityMode: parsed.activityMode,
                    startDate: parsed.startDate,
                    endDate: parsed.endDate,
                    totalDistance: parsed.totalDistance,
                    movingDuration: parsed.movingDuration,
                    elapsedDuration: parsed.elapsedDuration,
                    elevationGain: parsed.elevationGain,
                    elevationLoss: parsed.elevationLoss,
                    maxSpeed: parsed.maxSpeed,
                    averageSpeed: parsed.averageSpeed,
                    points: parsed.points,
                    waypoints: parsed.waypoints,
                    places: [],
                    isDemo: false,
                    dayKey: DayKeyHelper.key(for: parsed.startDate),
                    isAutoDaily: false
                )
                modelContext.insert(record)
                try? modelContext.save()
                navPath.append(record.id)
            } catch {
                importErrorMessage = error.localizedDescription
            }
        }
    }
}
