import CoreLocation
import SwiftUI

enum PlaceSearchTarget: String, Identifiable {
    case destination
    case origin

    var id: String { rawValue }
}

struct PlaceSearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeManager.self) private var theme
    @Bindable var searchService: RouteSearchService

    let target: PlaceSearchTarget
    let userWGS84: CLLocationCoordinate2D?
    var onSelectedPlace: (PlannedPlace) -> Void

    @FocusState private var isFieldFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                // Jelly Glass Search Input Bar
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(theme.accent)
                    TextField(
                        target == .destination ? "搜索目的地（地名、地址、商场…）" : "搜索出发起点（留空默认当前位置）",
                        text: $searchService.queryText
                    )
                    .focused($isFieldFocused)
                    .submitLabel(.search)
                    .onSubmit {
                        searchService.performKeywordSearch(biasWGS84: userWGS84)
                    }

                    if !searchService.queryText.isEmpty {
                        Button {
                            searchService.queryText = ""
                            searchService.searchResults = []
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .jellyGlass(theme: theme, cornerRadius: 18)
                .padding(.horizontal, 16)
                .padding(.top, 8)

                if target == .origin {
                    Button {
                        searchService.originPlace = nil
                        if searchService.destinationPlace != nil {
                            searchService.calculateRoutes(userWGS84: userWGS84)
                        }
                        dismiss()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "location.fill")
                                .foregroundStyle(theme.accent)
                            Text("使用「我的当前位置」作为起点")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                            Spacer()
                        }
                        .padding(14)
                        .jellyGlass(theme: theme, cornerRadius: 16)
                    }
                    .buttonStyle(JellyPressStyle())
                    .padding(.horizontal, 16)
                }

                if searchService.isSearchingPlaces {
                    ProgressView("正在搜索地名…")
                        .padding(.top, 24)
                    Spacer()
                } else if !searchService.searchResults.isEmpty {
                    List {
                        ForEach(searchService.searchResults) { place in
                            Button {
                                applySelection(place)
                            } label: {
                                placeRow(title: place.name, subtitle: place.subtitle, icon: "mappin.circle.fill")
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.clear)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                } else if !searchService.suggestions.isEmpty {
                    List {
                        ForEach(Array(searchService.suggestions.enumerated()), id: \.element.id) { index, item in
                            Button {
                                searchService.resolveSuggestion(at: index, biasWGS84: userWGS84) { resolved in
                                    if let resolved {
                                        applySelection(resolved)
                                    }
                                }
                            } label: {
                                placeRow(title: item.title, subtitle: item.subtitle, icon: "magnifyingglass.circle.fill")
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.clear)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "map.circle")
                            .font(.system(size: 40))
                            .foregroundStyle(theme.accent.opacity(0.6))
                        Text(target == .destination ? "输入地名即可定位并规划多条路线与距离" : "输入出发地点可测任意两地路线距离")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 52)
                    Spacer()
                }
            }
            .background(theme.pageBackground.ignoresSafeArea())
            .navigationTitle(target == .destination ? "搜索地名与路线" : "选择出发起点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .onAppear {
                searchService.updateSearchBiasRegion(around: userWGS84)
                searchService.queryText = ""
                searchService.searchResults = []
                isFieldFocused = true
            }
        }
    }

    private func placeRow(title: String, subtitle: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(theme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            Image(systemName: "arrow.up.left")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 6)
    }

    private func applySelection(_ place: PlannedPlace) {
        onSelectedPlace(place)
        dismiss()
    }
}
