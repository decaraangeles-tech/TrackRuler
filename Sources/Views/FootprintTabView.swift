import SwiftData
import SwiftUI

struct FootprintTabView: View {
    @Query(sort: \TrackRecord.startDate, order: .reverse) private var tracks: [TrackRecord]

    @State private var mapStyle: MapStyleOption = .standard
    @State private var selectedTrackID: UUID?
    @State private var fitAllTrigger: Int = 0
    @State private var detailTrack: TrackRecord?

    private var entries: [FootprintTrackEntry] {
        tracks.compactMap { record in
            let pts = record.decodedPoints()
            guard pts.count >= 2 else { return nil }
            return FootprintTrackEntry(
                id: record.id,
                title: record.title,
                mode: record.activityMode,
                points: pts
            )
        }
    }

    private var selectedTrack: TrackRecord? {
        guard let id = selectedTrackID else { return nil }
        return tracks.first(where: { $0.id == id })
    }

    private var totalDistance: Double {
        tracks.reduce(0) { $0 + $1.totalDistance }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                if entries.isEmpty {
                    ContentUnavailableView(
                        "足迹地图尚为空白",
                        systemImage: "map",
                        description: Text("记录或导入轨迹后，你的所有出行路线都会汇聚在这张地图上。")
                    )
                } else {
                    FootprintMapView(
                        entries: entries,
                        selectedTrackID: selectedTrackID,
                        mapStyle: mapStyle,
                        fitAllTrigger: fitAllTrigger,
                        onSelectTrackID: { hitID in
                            withAnimation(.snappy) {
                                selectedTrackID = hitID
                            }
                        }
                    )
                    .ignoresSafeArea(edges: .top)
                }

                VStack {
                    topBar
                    Spacer()
                    if let selected = selectedTrack {
                        selectedPreviewCard(selected)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 14)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $detailTrack) { record in
                TrackDetailView(record: record)
            }
        }
    }

    private var topBar: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("一生足迹总览")
                    .font(.headline)
                Text("共 \(tracks.count) 条轨迹 · 累计 \(TrackFormatters.distance(totalDistance))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.14), radius: 8, y: 2)

            Spacer()

            VStack(spacing: 8) {
                Menu {
                    Picker("地图样式", selection: $mapStyle) {
                        ForEach(MapStyleOption.allCases) { style in
                            Label(style.displayName, systemImage: style.systemImage).tag(style)
                        }
                    }
                } label: {
                    Image(systemName: "map.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 40, height: 40)
                        .background(.ultraThinMaterial, in: Circle())
                        .shadow(color: .black.opacity(0.14), radius: 5, y: 2)
                }

                Button {
                    selectedTrackID = nil
                    fitAllTrigger += 1
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 40, height: 40)
                        .background(.ultraThinMaterial, in: Circle())
                        .shadow(color: .black.opacity(0.14), radius: 5, y: 2)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func selectedPreviewCard(_ record: TrackRecord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(record.activityMode.displayName, systemImage: record.activityMode.systemImage)
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(record.activityMode.tintColor, in: Capsule())

                Text(TrackFormatters.shortDateTime(record.startDate))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    withAnimation { selectedTrackID = nil }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
            }

            HStack(alignment: .firstTextBaseline) {
                Text(record.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Text(TrackFormatters.distance(record.totalDistance))
                    .font(.title3.monospacedDigit().bold())
            }

            HStack {
                Text("时长 \(TrackFormatters.duration(record.movingDuration)) · \(TrackFormatters.speedOrPace(speedMps: record.averageSpeed, mode: record.activityMode))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    detailTrack = record
                } label: {
                    HStack(spacing: 4) {
                        Text("详情与测距")
                        Image(systemName: "chevron.right")
                    }
                    .font(.caption.bold())
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
    }
}
