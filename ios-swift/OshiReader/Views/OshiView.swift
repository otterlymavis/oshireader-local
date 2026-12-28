import SwiftUI
import UIKit

struct OshiView: View {
    @StateObject private var db = LocalDB.shared
    @StateObject private var theme = ThemeManager.shared
    @StateObject private var i18n = I18nManager.shared
    
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var mode: OshiMode = .oshi
    @State private var sheet: OshiSheet?
    @State private var activePage = 0
    @State private var showEditorKeyword: String? = nil
    @State private var cachedSortedTerms: [WatchTerm]
    @State private var cachedFeedCountsByKeyword: [String: Int]

    init() {
        let db = LocalDB.shared
        _cachedSortedTerms = State(initialValue: Self.sortedTerms(from: db.terms))
        _cachedFeedCountsByKeyword = State(initialValue: Self.feedCountsByKeyword(from: db.feedItems))
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                theme.colors.bg.ignoresSafeArea()
                
                VStack(spacing: 0) {
                Picker(i18n.t("oshiListTitle"), selection: $mode) {
                    Text(i18n.t("oshiModeOshi")).tag(OshiMode.oshi)
                    Text(i18n.t("oshiModeLog")).tag(OshiMode.log)
                    Text(i18n.t("oshiModeEvents")).tag(OshiMode.events)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(theme.colors.card)
                .accessibilityIdentifier("oshi.modePicker")

                if mode == .log {
                    OshiLogView(db: db, theme: theme, i18n: i18n, sheet: $sheet)
                } else if mode == .events {
                    OshiEventsView(db: db, theme: theme, i18n: i18n, sheet: $sheet)
                } else if cachedSortedTerms.isEmpty {
                    Spacer()
                    VStack(spacing: 12) {
                        Text("(ﾉ◕ヮ◕)ﾉ*:･ﾟ✧")
                            .font(.title)
                            .accessibilityHidden(true)
                        Text(i18n.t("oshiEmpty"))
                            .font(.headline)
                            .foregroundColor(theme.colors.primary)
                        Text(i18n.t("oshiEmptyBody"))
                            .font(.subheadline)
                            .foregroundColor(theme.colors.textMuted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 48)
                    }
                    Spacer()
                } else {
                    VStack(spacing: 0) {
                        // Static Header
                        HStack {
                            Spacer()
                            Text(i18n.tFormat("oshiTrackingCount", cachedSortedTerms.count))
                                .font(.caption)
                                .foregroundColor(theme.colors.textMuted)
                        }
                        .padding(.horizontal, 18)
                        .padding(.top, 14)
                        .padding(.bottom, 10)
                        .background(theme.colors.card)
                        .overlay(
                            Rectangle()
                                .frame(height: 0.5)
                                .foregroundColor(theme.colors.divider),
                            alignment: .bottom
                        )
                        
                        // TabView Pager for horizontal paging
                        TabView(selection: $activePage) {
                            ForEach(cachedSortedTerms.indices, id: \.self) { idx in
                                let term = cachedSortedTerms[idx]
                                let count = cachedFeedCountsByKeyword[term.keyword, default: 0]
                                let layers = db.compositions[term.keyword] ?? []
                                
                                OshiPage(term: term, count: count, layers: layers, theme: theme, i18n: i18n, mode: $mode, sheet: $sheet) {
                                    showEditorKeyword = term.keyword
                                }
                                .tag(idx)
                            }
                        }
                        .tabViewStyle(.page(indexDisplayMode: .never))
                        
                        // Custom Page Dots
                        if cachedSortedTerms.count > 1 {
                            HStack(spacing: 7) {
                                ForEach(cachedSortedTerms.indices, id: \.self) { idx in
                                    Circle()
                                        .frame(width: idx == activePage ? 14 : 6, height: 6)
                                        .foregroundColor(idx == activePage ? theme.colors.primary : theme.colors.border)
                                        .animation(reduceMotion ? nil : .spring(), value: activePage)
                                }
                            }
                            .padding(.vertical, 12)
                            .accessibilityHidden(true)
                        }
                    }
                }
                }
            }
            .navigationTitle(i18n.t("oshiListTitle"))
            .settingsToolbarButton()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { sheet = .expense(OshiExpense(keyword: currentKeyword, amount: 0, day: OshiDay(Date())), isNew: true) } label: {
                            Label(i18n.t("oshiAddExpense"), systemImage: "yensign.circle")
                        }
                        Button { sheet = .event(ScheduleEventEditor.blank(keyword: currentKeyword), isNew: true) } label: {
                            Label(i18n.t("scheduleAdd"), systemImage: "calendar.badge.plus")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(i18n.t("add"))
                    .accessibilityIdentifier("oshi.addButton")
                }
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .expense(let expense, let isNew):
                    OshiExpenseEditor(expense: expense, isNew: isNew, terms: cachedSortedTerms, i18n: i18n) { db.saveExpense($0) }
                case .event(let event, let isNew):
                    ScheduleEventEditor(event: event, isNew: isNew, terms: db.terms, i18n: i18n) { db.saveScheduleEvent($0) }
                case .dates(let keyword):
                    OshiDatesEditor(
                        keyword: keyword, dates: db.oshiLog.dates[keyword] ?? OshiDates(),
                        remindsBirthday: EventReminderSettings.current() != EventReminderSettings.off
                            && db.term(matchingKeyword: keyword)?.notify_on_new == true,
                        i18n: i18n
                    ) {
                        db.setOshiDates($0, keyword: keyword)
                    }
                case .post(let item):
                    NavigationStack { ReaderView(feedItem: item) }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $showEditorKeyword) { keyword in
                AvatarEditorView(keyword: keyword)
            }
            .accessibilityIdentifier("oshi.screen")
            .onAppear {
                rebuildOshiCache()
            }
            .onChange(of: db.terms) {
                rebuildOshiCache()
            }
            .onChange(of: db.feedItems) {
                rebuildOshiCache()
            }
        }
    }

    /// New entries start filed under the oshi on screen.
    private var currentKeyword: String {
        cachedSortedTerms.indices.contains(activePage) ? cachedSortedTerms[activePage].keyword : ""
    }

    private static func sortedTerms(from terms: [WatchTerm]) -> [WatchTerm] {
        terms.sorted(by: { $0.created_at < $1.created_at })
    }

    private static func feedCountsByKeyword(from feedItems: [FeedItem]) -> [String: Int] {
        feedItems.reduce(into: [:]) { counts, item in
            counts[item.watch_term_keyword, default: 0] += 1
        }
    }

    private func rebuildOshiCache() {
        let sortedTerms = Self.sortedTerms(from: db.terms)
        if cachedSortedTerms != sortedTerms {
            cachedSortedTerms = sortedTerms
        }

        let feedCounts = Self.feedCountsByKeyword(from: db.feedItems)
        if cachedFeedCountsByKeyword != feedCounts {
            cachedFeedCountsByKeyword = feedCounts
        }

        if activePage >= sortedTerms.count {
            activePage = max(sortedTerms.count - 1, 0)
        }
    }
}

struct OshiPage: View {
    let term: WatchTerm
    let count: Int
    let layers: [AvatarLayer]
    let theme: ThemeManager
    let i18n: I18nManager
    @Binding var mode: OshiMode
    @Binding var sheet: OshiSheet?
    let onEdit: () -> Void

    @StateObject private var db = LocalDB.shared
    @State private var settingWallpaper = false
    
    var body: some View {
        GeometryReader { geometry in
            let W = geometry.size.width
            let H = W // Square avatar canvas
            let scaleFactor = W / 300.0 // 300 is our base canvas coordinate system
            
            ScrollView {
            VStack(spacing: 0) {
                // Composed Avatar Canvas
                Button(action: onEdit) {
                    ZStack {
                        // Canvas Background
                        Rectangle()
                            .fill(theme.mode == .dark ? Color(white: 0.1) : Color(white: 0.94))
                            .frame(width: W, height: H)
                        
                        if layers.isEmpty {
                            VStack(spacing: 8) {
                                Text("🎨")
                                    .font(.system(size: 56))
                            }
                        } else {
                            // Stack layers by zIndex
                            let sortedLayers = layers.sorted(by: { $0.zIndex < $1.zIndex })
                            ForEach(sortedLayers) { layer in
                                let size = 90.0 * layer.scale * scaleFactor
                                let cropX = (layer.cropX ?? 0.0) * scaleFactor
                                let cropY = (layer.cropY ?? 0.0) * scaleFactor
                                let cropScale = layer.cropScale ?? 1.0
                                
                                if let url = URL(string: layer.imageUrl) {
                                    OshiLayerImageView(
                                        url: url,
                                        size: size,
                                        cropScale: cropScale,
                                        cropX: cropX,
                                        cropY: cropY,
                                        rotation: layer.rotation ?? 0.0
                                    )
                                    .position(x: (layer.x + 45.0 * layer.scale) * scaleFactor,
                                              y: (layer.y + 45.0 * layer.scale) * scaleFactor)
                                }
                            }
                        }
                    }
                }
                .buttonStyle(PlainButtonStyle())
                .accessibilityLabel(i18n.t("editAvatarFor").replacingOccurrences(of: "%@", with: term.keyword))
                .accessibilityHint(i18n.t("openAvatarEditorHint"))
                .accessibilityIdentifier("oshi.avatarCanvas.\(term.keyword)")
                .frame(width: W, height: H)
                
                // Info Panel
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(term.keyword)
                            .font(.title3)
                            .bold()
                            .foregroundColor(theme.colors.text)
                            .lineLimit(1)
                        
                        HStack(spacing: 6) {
                            Text("📰 \(count)")
                                .font(.system(size: 12, weight: .bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(theme.colors.primaryBg)
                                .foregroundColor(theme.colors.primary)
                                .cornerRadius(99)
                            
                            Text(term.collection_mode == "media_only" ? "📹 " + i18n.t("mediaOnly") : "📄 " + i18n.t("allInfo"))
                                .font(.system(size: 12, weight: .medium))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(theme.colors.divider)
                                .foregroundColor(theme.colors.textMuted)
                                .cornerRadius(99)
                            
                            Circle()
                                .frame(width: 8, height: 8)
                                .foregroundColor(term.is_active ? theme.colors.accentGreen : theme.colors.border)
                        }
                    }
                    
                    Spacer()
                    
                    VStack(alignment: .trailing, spacing: 8) {
                        Button(action: onEdit) {
                            HStack(spacing: 4) {
                                Text("✏️")
                                Text(i18n.t("edit"))
                            }
                            .font(.system(size: 13, weight: .bold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(theme.colors.primaryBg)
                            .foregroundColor(theme.colors.primary)
                            .cornerRadius(12)
                        }
                        .accessibilityIdentifier("oshi.editButton.\(term.keyword)")

                        Button {
                            Task { await setCurrentAvatarAsWallpaper() }
                        } label: {
                            Text(settingWallpaper ? "..." : i18n.t("setAsWallpaper"))
                                .font(.system(size: 12, weight: .bold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(theme.colors.primary)
                                .foregroundColor(.white)
                                .cornerRadius(12)
                        }
                        .disabled(layers.isEmpty || settingWallpaper)
                        .opacity(layers.isEmpty ? 0.45 : 1.0)
                        .accessibilityIdentifier("oshi.setWallpaperButton.\(term.keyword)")
                    }
                }
                .padding(18)
                .background(theme.colors.card)

                OshiPageSummary(keyword: term.keyword, db: db, theme: theme, i18n: i18n, mode: $mode, sheet: $sheet)
                    .padding(14)
                    // The pager runs under the floating tab bar without
                    // passing on its safe area.
                    .padding(.bottom, 90)
            }
            }
        }
    }

    private func setCurrentAvatarAsWallpaper() async {
        guard !layers.isEmpty, !settingWallpaper else { return }
        settingWallpaper = true
        defer { settingWallpaper = false }

        if let fileName = await WallpaperRenderer.render(layers: layers) {
            db.setWallpaper(url: fileName)
        } else if let topLayer = layers.sorted(by: { $0.zIndex < $1.zIndex }).last {
            db.setWallpaper(url: topLayer.imageUrl)
        }
    }
}

// MARK: - Cached Avatar Layer Image

/// Replaces `AsyncImage` for avatar layer stickers, using the shared
/// `FeedThumbnailLoader.avatar` actor so images are cached across page swipes.
private struct OshiLayerImageView: View {
    let url: URL
    let size: CGFloat
    let cropScale: CGFloat
    let cropX: CGFloat
    let cropY: CGFloat
    let rotation: CGFloat

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .scaleEffect(cropScale)
                    .offset(x: cropX, y: cropY)
                    .frame(width: size, height: size)
                    .clipped()
                    .rotationEffect(Angle(degrees: rotation))
            } else {
                ProgressView()
                    .frame(width: size, height: size)
            }
        }
        .task(id: url) {
            image = nil
            let loaded = await FeedThumbnailLoader.avatar.image(for: url)
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }
}
