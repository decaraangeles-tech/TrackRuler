import SwiftUI

struct ThemePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var theme: ThemeManager

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // 1. Day / Night / System Mode
                    sectionBox(title: "白天与黑夜模式", icon: "sun.max") {
                        Picker("外观", selection: $theme.appearanceMode) {
                            ForEach(AppAppearanceMode.allCases) { mode in
                                Label(mode.displayName, systemImage: mode.systemImage).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    // 2. 6 Pastel Color Themes
                    sectionBox(title: "页面色彩主题（6 套小清新配色）", icon: "paintpalette") {
                        LazyVGrid(
                            columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())],
                            spacing: 10
                        ) {
                            ForEach(AppColorTheme.allCases) { item in
                                let selected = theme.colorTheme == item
                                Button {
                                    withAnimation(.snappy) {
                                        theme.colorTheme = item
                                    }
                                } label: {
                                    VStack(spacing: 8) {
                                        ZStack {
                                            RoundedRectangle(cornerRadius: 12)
                                                .fill(item.heroGradient)
                                                .frame(height: 40)
                                            if selected {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .font(.title3)
                                                    .foregroundStyle(.white)
                                                    .shadow(radius: 2)
                                            }
                                        }
                                        Text(item.displayName)
                                            .font(.caption.weight(selected ? .bold : .medium))
                                            .foregroundStyle(selected ? item.accent : .primary)
                                    }
                                    .padding(8)
                                    .background(
                                        selected ? item.accent.opacity(0.10) : theme.subtleSurface,
                                        in: RoundedRectangle(cornerRadius: 16)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 16)
                                            .stroke(selected ? item.accent : Color.clear, lineWidth: 1.5)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // 3. Custom Route Polyline Color
                    sectionBox(title: "地图路线颜色", icon: "scribble.variable") {
                        LazyVGrid(
                            columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())],
                            spacing: 12
                        ) {
                            ForEach(RouteLineColor.allCases) { colorOption in
                                let selected = theme.routeLineColor == colorOption
                                Button {
                                    withAnimation(.snappy) {
                                        theme.routeLineColor = colorOption
                                    }
                                } label: {
                                    VStack(spacing: 6) {
                                        ZStack {
                                            Circle()
                                                .fill(colorOption.swatchColor(theme: theme.colorTheme))
                                                .frame(width: 34, height: 34)
                                                .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                                            if selected {
                                                Circle()
                                                    .stroke(Color.white, lineWidth: 2.5)
                                                    .frame(width: 26, height: 26)
                                                Image(systemName: "checkmark")
                                                    .font(.caption2.bold())
                                                    .foregroundStyle(.white)
                                            }
                                        }
                                        Text(colorOption.displayName)
                                            .font(.caption2.weight(selected ? .bold : .regular))
                                            .foregroundStyle(selected ? .primary : .secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // 4. Map Detailed POI Labels Toggle
                    sectionBox(title: "地图地名显示", icon: "map") {
                        Toggle(isOn: $theme.showMapPOIs) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("显示地图详细地名与商户 (POI)")
                                    .font(.subheadline.weight(.medium))
                                Text("关闭后隐藏商店、餐饮等密集标注，地图更清爽极简")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tint(theme.accent)
                    }
                }
                .padding(16)
            }
            .background(theme.pageBackground)
            .navigationTitle("外观与路线自定义")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .bold()
                }
            }
        }
    }

    private func sectionBox<Content: View>(
        title: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.accent)
            content()
        }
        .padding(16)
        .background(theme.cardBackground, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(theme.hairline, lineWidth: 1))
    }
}
