import PhotosUI
import SwiftUI
import UIKit

// MARK: - Add Waypoint Sheet (途中打点)

struct AddWaypointSheet: View {
    @Environment(\.dismiss) private var dismiss

    let distanceOffset: Double
    let onSave: (String, String, Data?) -> Void

    @State private var title: String = ""
    @State private var note: String = ""
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var photoData: Data?

    private let quickPresets = ["休息补水", "绝美风景", "起点/路口", "补给点", "注意路况"]

    var body: some View {
        NavigationStack {
            Form {
                Section("标记名称") {
                    TextField("例如：观景台、加油站、休息处", text: $title)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(quickPresets, id: \.self) { preset in
                                Button(preset) {
                                    title = preset
                                }
                                .font(.caption)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.accentColor.opacity(0.12), in: Capsule())
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                Section("备注说明（可选）") {
                    TextField("记录路况、天气或心情...", text: $note, axis: .vertical)
                        .lineLimit(3...6)
                }

                Section("附带照片（可选）") {
                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                        Label(photoData == nil ? "从相册选择照片" : "更换照片", systemImage: "photo.badge.plus")
                    }
                    .onChange(of: selectedPhotoItem) { _, newItem in
                        Task {
                            if let data = try? await newItem?.loadTransferable(type: Data.self) {
                                await MainActor.run {
                                    self.photoData = data
                                }
                            }
                        }
                    }

                    if let photoData, let uiImg = UIImage(data: photoData) {
                        Image(uiImage: uiImg)
                            .resizable()
                            .scaledToFill()
                            .frame(maxHeight: 180)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                    }
                }

                Section {
                    HStack {
                        Text("当前里程位置")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(TrackFormatters.distance(distanceOffset))
                            .font(.body.monospacedDigit().bold())
                    }
                }
            }
            .navigationTitle("添加途中标记")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(title, note, photoData)
                        dismiss()
                    }
                    .bold()
                }
            }
        }
    }
}

// MARK: - Waypoint Detail Sheet

struct WaypointDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let waypoint: TrackWaypoint

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let fileName = waypoint.photoFileName,
                       let image = WaypointPhotoStore.loadImage(named: fileName) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity, maxHeight: 260)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text(waypoint.title)
                            .font(.title2.bold())

                        HStack(spacing: 16) {
                            Label(TrackFormatters.distance(waypoint.distanceOffset), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                            Label(TrackFormatters.timeOnly(waypoint.timestamp), systemImage: "clock")
                        }
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                    }

                    if !waypoint.note.isEmpty {
                        Text(waypoint.note)
                            .font(.body)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                    }

                    Text(String(format: "坐标：%.5f, %.5f", waypoint.latitude, waypoint.longitude))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                .padding()
            }
            .navigationTitle("途中标记详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

// MARK: - UIKit ShareSheet Wrapper

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
