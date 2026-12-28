import SwiftUI
import UIKit
import UserNotifications

enum OshiTab: String, CaseIterable, Identifiable, Hashable {
    case feed, schedule, search, saved, oshi, settings
    var id: String { rawValue }
}

struct ContentView: View {
    @StateObject private var db = LocalDB.shared
    @StateObject private var theme = ThemeManager.shared
    @StateObject private var i18n = I18nManager.shared
    @StateObject private var appearance = AppearanceManager.shared
    @StateObject private var notificationNavigation = NotificationNavigationManager.shared
    @StateObject private var notifications = NotificationManager.shared
    @StateObject private var intentNavigation = AppIntentNavigationManager.shared
    @StateObject private var refreshCoordinator = LocalRefreshCoordinator.shared
    @StateObject private var refresher = ForegroundRefresher.shared
    
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab: OshiTab = ProcessInfo.processInfo.arguments.contains("--uitesting-start-search") ? .search : .feed
    @State private var pendingShareFailure: CustomUrlAddResult?
    @State private var sidebarVisibility: NavigationSplitViewVisibility = .automatic
    /// iPad portrait or a split-screen window: the sidebar and the 380pt list
    /// together leave the reader a strip too narrow to use.
    private var isNarrowSplit: Bool { splitWidth < Self.minimumWidthForSidebar }
    @State private var splitWidth: CGFloat = .infinity
    /// The iPhone's tab bar holds five tabs, so Settings is a sheet there.
    @State private var isShowingSettings = false
    @State private var feedArticle = OpenArticle<FeedItem>()
    @State private var scheduleArticle = OpenArticle<FeedItem>()
    @State private var searchArticle = OpenArticle<FeedItem>()
    @State private var searchKeyword = ""
    @State private var searchGroup = ProcessInfo.processInfo.arguments.contains("--uitesting-search-social") ? "Social" : "News"
    @State private var savedArticle = OpenArticle<SavedPage>()
    private static let minimumWidthForSidebar: CGFloat = 1000
    
    init() {
        // Initial appearance before the theme preference is read from disk.
        // The correct colors are applied in .onAppear via updateTabBarAppearance.
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        UITabBar.appearance().scrollEdgeAppearance = appearance
        UITabBar.appearance().standardAppearance = appearance
    }
    
    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                padLayout
            } else {
                phoneLayout
            }
        }
        .font(appearance.appFont)
        .ifLet(appearance.dynamicTypeSizeOverride) { view, size in
            view.environment(\.dynamicTypeSize, size)
        }
        .safeAreaInset(edge: .top) {
            if notifications.catchUpItemCount > 0 {
                HStack(spacing: 12) {
                    Button {
                        selectedTab = .feed
                        notifications.revealCatchUp()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "tray.full")
                            Text(i18n.tFormat("catchUpSummaryFmt", notifications.catchUpItemCount))
                            Spacer(minLength: 4)
                            Text(i18n.t("viewFeed"))
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        // Without this only the icon and text are hit-testable;
                        // a tap on the spacer between them is ignored.
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("feed.catchUpSummary")

                    Button {
                        notifications.dismissCatchUp()
                    } label: {
                        Image(systemName: "xmark")
                            .frame(minWidth: 30, minHeight: 30)
                    }
                    .accessibilityLabel(i18n.t("close"))
                    .accessibilityIdentifier("feed.dismissCatchUp")
                }
                .font(.subheadline)
                .foregroundColor(theme.colors.text)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(theme.colors.card)
            }
        }
        .onAppear {
            updateTabBarAppearance(for: theme.mode)
            handlePendingShareDrain(db.processPendingShares())
            if ProcessInfo.processInfo.arguments.contains("--uitesting-catch-up") {
                notifications.seedCatchUpForUITesting(count: 3)
            }
        }
        .modifier(ForegroundAutoRefresh(
            lastRefreshStartedAt: refresher.lastStartedAt,
            isRefreshing: refreshCoordinator.isRefreshing,
            performRefresh: { await refresher.refresh() }
        ))
        .onChange(of: horizontalSizeClass) { _, sizeClass in
            if sizeClass == .regular, isShowingSettings {
                isShowingSettings = false
                selectedTab = .settings
            } else if sizeClass != .regular, selectedTab == .settings {
                selectedTab = .feed
                isShowingSettings = true
            }
            feedArticle.syncPath()
            scheduleArticle.syncPath()
            searchArticle.syncPath()
            savedArticle.syncPath()
        }
        .onChange(of: db.activeProfile.id) { _, _ in
            // These belong to the profile that was just left.
            feedArticle.open(nil)
            scheduleArticle.open(nil)
            searchArticle.open(nil)
            savedArticle.open(nil)
            searchKeyword = ""
        }
        .onChange(of: theme.mode) { _, newMode in
            updateTabBarAppearance(for: newMode)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                UNUserNotificationCenter.current().setBadgeCount(0)
                handlePendingShareDrain(db.processPendingShares())
                Task { await CloudSyncManager.shared.syncNow() }
            }
        }
        .modifier(ShareFailureAlert(failure: $pendingShareFailure, isActive: !isShowingSettings))
        .onOpenURL { url in
            if url.scheme == "oshireader", url.host == "schedule" {
                intentNavigation.pendingSchedule = true
                return
            }
            guard url.scheme == "oshireader", url.host == "article",
                  let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
            var userInfo: [String: String] = [:]
            for item in components.queryItems ?? [] {
                if let value = item.value { userInfo[item.name] = value }
            }
            notificationNavigation.open(userInfo: userInfo)
        }
        .onReceive(notificationNavigation.$selectedItem) { item in
            if item != nil {
                isShowingSettings = false
                selectedTab = .feed
            }
        }
        .onReceive(intentNavigation.$pendingSearchQuery) { query in
            if query != nil {
                isShowingSettings = false
                selectedTab = .search
            }
        }
        .onReceive(intentNavigation.$pendingSchedule) { isPending in
            guard isPending else { return }
            isShowingSettings = false
            if horizontalSizeClass != .regular { scheduleArticle.open(nil) }
            selectedTab = .schedule
            // Not inside this publish: the store would overwrite it.
            DispatchQueue.main.async { intentNavigation.pendingSchedule = false }
        }
        .sheet(item: $notificationNavigation.selectedItem) { item in
            NavigationStack {
                ReaderView(feedItem: item)
            }
            .preferredColorScheme(theme.mode == .dark ? .dark : .light)
        }
    }

    private var padLayout: some View {
        NavigationSplitView(columnVisibility: $sidebarVisibility) {
            List {
                ForEach(OshiTab.allCases) { tab in
                    Button(action: { selectFromSidebar(tab) }) {
                        sidebarRowContent(for: tab)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(title(for: tab))
                    .accessibilityAddTraits(selectedTab == tab ? .isSelected : [])
                    .accessibilityIdentifier("tab.\(tab.rawValue)")
                    .accessibilityAction { selectFromSidebar(tab) }
                    .listRowInsets(EdgeInsets(top: 2, leading: 6, bottom: 2, trailing: 6))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }
            .navigationTitle(i18n.t("appTitle"))
            .listStyle(.sidebar)
        } detail: {
            Group {
                switch selectedTab {
                case .feed:
                    FeedView(article: $feedArticle)
                case .schedule:
                    ScheduleTabView(article: $scheduleArticle)
                case .search:
                    SearchView(keyword: $searchKeyword, selectedGroup: $searchGroup, article: $searchArticle)
                case .saved:
                    SavedView(article: $savedArticle)
                case .oshi:
                    OshiView()
                case .settings:
                    SettingsView()
                }
            }
            // In a narrow window an opened sidebar covers the list
            // instead of squeezing the reader.
            .frame(width: isNarrowSplit ? splitWidth : nil)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { splitWidth = $0 }
        // Decided only once the width is known: asking for the sidebar first
        // and hiding it in the same layout pass leaves it open at launch.
        .onGeometryChange(for: Bool.self) { $0.size.width < Self.minimumWidthForSidebar } action: { isNarrow in
            sidebarVisibility = isNarrow ? .detailOnly : .all
        }
        .tint(theme.colors.primary)
        .preferredColorScheme(theme.mode == .dark ? .dark : .light)
    }

    private var phoneLayout: some View {
        TabView(selection: $selectedTab) {
            FeedView(article: $feedArticle)
                .tabItem {
                    Label(i18n.t("tabFeed"), systemImage: "house")
                        .accessibilityIdentifier("tab.feed")
                }
                .tag(OshiTab.feed)

            ScheduleTabView(article: $scheduleArticle)
                .tabItem {
                    Label(i18n.t("tabSchedule"), systemImage: "calendar")
                        .accessibilityIdentifier("tab.schedule")
                }
                .tag(OshiTab.schedule)

            SearchView(keyword: $searchKeyword, selectedGroup: $searchGroup, article: $searchArticle)
                .tabItem {
                    Label(i18n.t("tabSearch"), systemImage: "magnifyingglass")
                        .accessibilityIdentifier("tab.search")
                }
                .tag(OshiTab.search)

            SavedView(article: $savedArticle)
                .tabItem {
                    Label(i18n.t("tabSaved"), systemImage: "bookmark")
                        .accessibilityIdentifier("tab.saved")
                }
                .tag(OshiTab.saved)

            OshiView()
                .tabItem {
                    Label(i18n.t("tabOshi"), systemImage: "star")
                        .accessibilityIdentifier("tab.oshi")
                }
                .tag(OshiTab.oshi)
        }
        .tint(theme.colors.primary)
        // Ensure standard backgrounds
        .background(theme.colors.bg.ignoresSafeArea())
        .preferredColorScheme(theme.mode == .dark ? .dark : .light)
        .environment(\.showSettings) { isShowingSettings = true }
        .sheet(isPresented: $isShowingSettings, onDismiss: fillEmptySearch) {
            SettingsView(onClose: { isShowingSettings = false })
                .tint(theme.colors.primary)
                .preferredColorScheme(theme.mode == .dark ? .dark : .light)
                .modifier(ShareFailureAlert(failure: $pendingShareFailure, isActive: isShowingSettings))
        }
    }

    /// Search fills in the first keyword when it appears, but closing the
    /// Settings sheet over it is no reappearance.
    private func fillEmptySearch() {
        if searchKeyword.isEmpty { searchKeyword = db.terms.first(where: \.is_active)?.keyword ?? "" }
    }

    /// Surfaces the first failure from a Share Extension drain — mirrors
    /// FeedView's in-app "Add custom feed" failure alert so a share that
    /// silently didn't make it in (duplicate, invalid, or over the custom
    /// URL limit) doesn't just vanish with no explanation.
    private func handlePendingShareDrain(_ summary: PendingShareDrainSummary) {
        // Only surface a new failure — never clear one. `.onAppear` and the
        // `scenePhase == .active` change both call this on a cold launch; the
        // second call drains an already-empty queue, and blindly assigning
        // `summary.failures.first` (nil) would dismiss the alert the first
        // drain just raised before the user ever sees it.
        guard let failure = summary.failures.first else { return }
        pendingShareFailure = failure
    }

    /// Applies a theme-aware `UITabBarAppearance` so the tab bar background
    /// stays in sync when the user switches between light / dark / sepia modes.
    private func updateTabBarAppearance(for mode: AppThemeMode) {
        let colors = AppColors(mode: mode)
        let tbAppearance = UITabBarAppearance()
        tbAppearance.configureWithOpaqueBackground()
        tbAppearance.backgroundColor = UIColor(colors.card)
        UITabBar.appearance().scrollEdgeAppearance = tbAppearance
        UITabBar.appearance().standardAppearance = tbAppearance
    }

    private func selectFromSidebar(_ tab: OshiTab) {
        selectedTab = tab
        if isNarrowSplit { sidebarVisibility = .detailOnly }
    }

    private func sidebarRowContent(for tab: OshiTab) -> some View {
        let isSelected = selectedTab == tab

        return HStack {
            Image(systemName: icon(for: tab))
                .font(.title3)
                .frame(width: 28)
            Text(title(for: tab))
                .font(.body)
                .fontWeight(isSelected ? .bold : .medium)
            Spacer()
        }
        .foregroundColor(isSelected ? .white : theme.colors.text)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isSelected ? theme.colors.primary : Color.clear)
        .cornerRadius(10)
        .contentShape(Rectangle())
    }
    
    private func title(for tab: OshiTab) -> String {
        switch tab {
        case .feed: return i18n.t("tabFeed")
        case .schedule: return i18n.t("tabSchedule")
        case .saved: return i18n.t("tabSaved")
        case .oshi: return i18n.t("tabOshi")
        case .search: return i18n.t("tabSearch")
        case .settings: return i18n.t("tabSettings")
        }
    }
    
    private func icon(for tab: OshiTab) -> String {
        switch tab {
        case .feed: return "house"
        case .schedule: return "calendar"
        case .saved: return "bookmark"
        case .oshi: return "star"
        case .search: return "magnifyingglass"
        case .settings: return "gearshape"
        }
    }
}

/// Attached to both the app and the Settings sheet, since an alert only shows
/// on whichever is in front.
private struct ShareFailureAlert: ViewModifier {
    @Binding var failure: CustomUrlAddResult?
    let isActive: Bool
    @StateObject private var i18n = I18nManager.shared

    func body(content: Content) -> some View {
        content.alert(
            i18n.t("shareAddFailedTitle"),
            isPresented: Binding(
                get: { isActive && failure != nil },
                set: { if !$0, isActive { failure = nil } }
            )
        ) {
            Button(i18n.t("ok"), role: .cancel) {}
        } message: {
            Text(message)
        }
    }

    private var message: String {
        switch failure {
        case .limitReached: return i18n.t("customUrlLimitReached")
        case .duplicate: return i18n.t("customUrlDuplicate")
        case .invalidURL, .added, nil: return i18n.t("invalidUrl")
        }
    }
}

private extension View {
    @ViewBuilder
    func ifLet<T>(_ value: T?, transform: (Self, T) -> some View) -> some View {
        if let value {
            transform(self, value)
        } else {
            self
        }
    }
}

#Preview {
    ContentView()
}
