import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct HistoryTabView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \TrackRecord.startDate, order: .reverse) private var tracks: [TrackRecord]

    @Binding var highlightedTrackID: UUID?

    @State private var selectedFilter: ActivityMode? = nil
    @State private var showGPXImporter: Bool = false
    @State private var importErrorMessage: String?
    @State private var navPath = NavigationPath()

    private var filteredTracks: [TrackRecord] {
        guard let filter = selectedFilter else { return tracks }
        return tracks.filter { $0.activityMode == filter }
    }

    private var totalDistanceMeters: Double {
        filteredTracks.reduce(0) { $0 + $1.totalDistance }
    }

    private var totalDurationSeconds: TimeInterval {
        filteredTracks.reduce(0) { $0 + $1.movingDuration }
    }

    var body: some View {
        NavigationStack(path: $navPath) {
            List {
                // Summary Header
                Section {
                    summaryHeaderCard
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                // Filter Chips
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            filterChip(title: "全部", mode: nil)
                            ForEach(ActivityMode.allCases) { mode in
                                filterChip(title: mode.displayName, mode: mode)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                    .listRowBackground(Color.clear)
                }

                // Track List
                if filteredTracks.isEmpty {
                    ContentUnavailableView(
                        "暂无出行轨迹",
                        systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                        description: Text("前往「记录」页开始记录，或点击右上角导入 GPX / 加载示例轨迹。")
                    )
                    .listRowBackground(Color.clear)
                } else {
                    Section("历史行程（\(filteredTracks.count)）") {
                        ForEach(filteredTracks) { record in
                            NavigationLink(value: record.id) {
                                trackRow(record)
                            }
                        }
                        .onDelete(perform: deleteTracks)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("我的轨迹")
            .navigationDestination(for: UUID.self) { trackID in
                if let target = tracks.first(where: { $0.id == trackID }) {
                    TrackDetailView(record: target)
                } else {
                    ContentUnavailableView("轨迹不存在", systemImage: "exclamationmark.triangle")
                }
            }
            .toolbar {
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
                            Label("加载示例轨迹（西湖 / 滨江）", systemImage: "sparkles")
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                }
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
            .onChange(of: highlightedTrackID) { _, newID in
                if let newID {
                    navPath = NavigationPath()
                    navPath.append(newID)
                    highlightedTrackID = nil
                }
            }
        }
    }

    // MARK: - Summary Header

    private var summaryHeaderCard: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("累计里程")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))
                Text(TrackFormatters.distance(totalDistanceMeters))
                    .font(.system(size: 28, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 6) {
                HStack(spacing: 14) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("总时长")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.75))
                        Text(TrackFormatters.duration(totalDurationSeconds))
                            .font(.subheadline.monospacedDigit().bold())
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("次数")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.75))
                        Text("\(filteredTracks.count) 次")
                            .font(.subheadline.monospacedDigit().bold())
                            .foregroundStyle(.white)
                    }
                }
                Text("点击任意轨迹体验两点区间测距")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.75))
            }
        }
        .padding(18)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.05, green: 0.25, blue: 0.62),
                    Color(red: 0.04, green: 0.52, blue: 0.96)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 20)
        )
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
                        .font(.caption)
                }
                Text(title)
                    .font(.caption.bold())
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .foregroundStyle(active ? .white : .primary)
            .background(
                active ? Color.accentColor : Color(.secondarySystemGroupedBackground),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
    }

    private func trackRow(_ record: TrackRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: record.activityMode.systemImage)
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(record.activityMode.tintColor, in: RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 2) {
                    Text(record.title)
                        .font(.headline)
                        .lineLimit(1)
                    Text(TrackFormatters.shortDateTime(record.startDate))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text(TrackFormatters.distance(record.totalDistance))
                    .font(.title3.monospacedDigit().bold())
                    .foregroundStyle(.primary)
            }

            HStack(spacing: 14) {
                Label(TrackFormatters.duration(record.movingDuration), systemImage: "clock")
                Label(
                    TrackFormatters.speedOrPace(speedMps: record.averageSpeed, mode: record.activityMode),
                    systemImage: "speedometer"
                )
                Label("+\(Int(round(record.elevationGain)))m", systemImage: "arrow.up.right")
                Spacer()
                if record.isDemo {
                    Text("示例")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.blue.opacity(0.14), in: Capsule())
                        .foregroundStyle(.blue)
                }
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    // MARK: - Actions

    private func deleteTracks(at offsets: IndexSet) {
        for idx in offsets {
            let record = filteredTracks[idx]
            for wp in record.decodedWaypoints() {
                if let photo = wp.photoFileName {
                    WaypointPhotoStore.deleteImage(named: photo)
                }
            }
            modelContext.delete(record)
        }
        try? modelContext.save()
    }

    private func loadDemoTracks() {
        let demos = DemoTrackFactory.makeInitialDemoTracks()
        for demo in demos {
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
                    isDemo: false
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
