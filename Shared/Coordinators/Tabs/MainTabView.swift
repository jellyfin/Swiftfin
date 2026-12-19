//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import FactoryKit
import JellyfinAPI
import SwiftUI
@_spi(Advanced) import SwiftUIIntrospect

// TODO: fix weird tvOS icon rendering
struct MainTabView: View {

    #if os(tvOS)
    @Default(.Customization.tabBarPlacement)
    private var tabBarPlacement
    #endif

    @InjectedObject(\.userSessionManager)
    private var userSessionManager

    @StateObject
    private var tabCoordinator: TabCoordinator

    init() {
        _tabCoordinator = StateObject(wrappedValue: Self.defaultTabCoordinator)
    }

    private static var defaultTabCoordinator: TabCoordinator {
        #if os(iOS)
        TabCoordinator {
            TabItem.contentGroup(provider: DefaultContentGroupProvider())
            TabItem.search
            TabItem.media
        }
        #else
        TabCoordinator {
            TabItem.contentGroup(provider: DefaultContentGroupProvider())

            TabItem.library(
                title: L10n.tvShowsCapitalized,
                systemName: "tv",
                filters: .init(itemTypes: [.series])
            )

            TabItem.library(
                title: L10n.movies,
                systemName: "film",
                filters: .init(itemTypes: [.movie])
            )

            TabItem.search
            TabItem.media
            TabItem.settings
        }
        #endif
    }

    private func routePendingDeepLink(_ deepLink: DeepLink?) {
        guard let deepLink else { return }

        Task { @MainActor in
            let route = deepLink.route()
            await tabCoordinator.route(to: route)
        }
    }

    @ContentBuilder
    private func tabRoot(_ tab: TabCoordinator.TabData) -> some View {
        NavigationInjectionView(coordinator: tab.coordinator) {
            tab.item
                .content
                .withViewContext(.isTabRoot)
                #if os(iOS)
                .if(tabCoordinator.tabs.first?.item.id == tab.item.id) { view in
                    if #available(iOS 27, *) {
                        view.toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                FirstTabSettingsBarButton()
                            }
                            .contentMarginsRemoved()
                        }
                    } else {
                        view.topBarTrailing {
                            FirstTabSettingsBarButton()
                        }
                    }
                }
                #endif
        }
        .environmentObject(tabCoordinator)
        .environment(\.tabItemSelected, tab.publisher)
    }

    @ContentBuilder
    private func tabView(usesFoldNavigation: Bool = false) -> some View {
        TabView(selection: $tabCoordinator.selectedTabID) {
            ForEach(tabCoordinator.tabs, id: \.item.id) { tab in
                Tab(value: tab.item.id) {
                    #if os(tvOS)
                    GeometryReader { _ in
                        tabRoot(tab)
                    }
                    .trackingFrame(for: .tabView)
                    #else
                    tabRoot(tab)
                        .toolbarVisibility(usesFoldNavigation ? .hidden : .automatic, for: .tabBar)
                    #endif
                } label: {
                    Label(
                        tab.item,
                        systemImage: tab.item.systemImage
                    )
                    .symbolRenderingMode(.monochrome)
                }
            }
        }
    }

    @ContentBuilder
    private func tabContent() -> some View {
        #if os(tvOS)
        switch tabBarPlacement {
        case .sidebar:
            tabView()
                .tabViewStyle(.sidebarAdaptable)

        case .tabBar:
            tabView()
                .tabViewStyle(.tabBarOnly)
        }
        #else
        GeometryReader { proxy in
            let panes = BrowseFoldPanes.reading(proxy, direction: layoutDirection)

            BrowseFoldLayout(panes: panes) {
                tabView(usesFoldNavigation: panes?.navigation != nil)
                    .tabViewStyle(.sidebarAdaptable)
                    .environment(\.browseFoldContentSize, panes?.content.size)
                    .environment(\.layoutDirection, layoutDirection)

                if let panes, panes.navigation != nil {
                    foldNavigation(isBook: panes.isBook)
                        .environment(\.layoutDirection, layoutDirection)
                }
            }
            // Reserved regions use physical coordinates. Mirror the contents,
            // not the coordinates we use to place the two panes.
            .environment(\.layoutDirection, .leftToRight)
        }
        #endif
    }

    #if os(iOS)
    @Environment(\.layoutDirection)
    private var layoutDirection

    @ContentBuilder
    private func foldNavigation(isBook: Bool) -> some View {
        ScrollView {
            let layout = isBook
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 8))

            layout {
                ForEach(tabCoordinator.tabs, id: \.item.id) { tab in
                    foldNavigationButton(for: tab.item, isBook: isBook)
                }
            }
            .padding(12)
        }
        .defaultScrollAnchor(isBook ? .top : .center, for: .alignment)
        .background(.regularMaterial)
    }

    private func foldNavigationButton(for tab: TabItem, isBook: Bool) -> some View {
        let isSelected = tabCoordinator.selectedTabID == tab.id

        return Button {
            tabCoordinator.selectedTabID = tab.id
        } label: {
            foldNavigationLabel(for: tab, isBook: isBook, isSelected: isSelected)
        }
        .buttonStyle(.plain)
        .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ContentBuilder
    private func foldNavigationLabel(for tab: TabItem, isBook: Bool, isSelected: Bool) -> some View {
        Label {
            tab.displayText
        } icon: {
            Image(systemName: tab.systemImage)
        }
        .labelStyle(FoldNavigationLabelStyle(isBook: isBook))
        .font(isBook ? .body : .subheadline)
        .fontWeight(isSelected ? .semibold : .regular)
        .multilineTextAlignment(isBook ? .leading : .center)
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: isBook ? .leading : .center)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.accentColor.opacity(0.14))
            }
        }
        .contentShape(Rectangle())
    }
    #endif

    @ContentBuilder
    var body: some View {
        tabContent()
            .onChange(of: userSessionManager.pendingDeepLink) {
                routePendingDeepLink(userSessionManager.consumePendingDeepLink())
            }
            .onReceive(userSessionManager.routePublisher) { route in
                Task { @MainActor in
                    await tabCoordinator.route(to: route)
                }
            }
            #if os(tvOS)
            .background(alignment: .top) {
                FocusedPosterCinematicBackgroundView()
            }
            #endif
    }
}

#if os(iOS)
private struct FoldNavigationLabelStyle: LabelStyle {

    let isBook: Bool

    @ContentBuilder
    func makeBody(configuration: Configuration) -> some View {
        let layout = isBook ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 4))
        layout {
            configuration.icon
                .frame(minWidth: 24)
                .accessibilityHidden(true)
            configuration.title
        }
    }
}

struct BrowseFoldPanes: Equatable {

    let content: CGRect
    let navigation: CGRect?
    let isBook: Bool

    static func resolve(size: CGSize, region: CGRect, isRightToLeft: Bool) -> Self? {
        let bounds = CGRect(origin: .zero, size: size)
        guard !region.isEmpty, bounds.intersects(region), region.width != region.height else { return nil }

        // Use the original region to classify the axis: keyboard occlusion can
        // shorten the intersection without changing the posture of the hinge.
        let crease = region.intersection(bounds)
        let isBook = region.height > region.width
        let first: CGRect
        let second: CGRect
        if isBook {
            first = CGRect(x: 0, y: 0, width: crease.minX, height: size.height)
            second = CGRect(x: crease.maxX, y: 0, width: size.width - crease.maxX, height: size.height)
        } else {
            first = CGRect(x: 0, y: 0, width: size.width, height: crease.minY)
            second = CGRect(x: 0, y: crease.maxY, width: size.width, height: size.height - crease.maxY)
        }

        let navigation = isBook && !isRightToLeft ? first : second
        let content = isBook && !isRightToLeft ? second : first
        let fits = isBook
            ? navigation.width >= 160 && content.width >= 300
            : navigation.height >= 68 && content.height >= 180
        if fits {
            return Self(content: content, navigation: navigation, isBook: isBook)
        }

        // If a keyboard or a window edge takes a pane away, keep the native
        // tabs on the larger pane rather than putting controls over the crease.
        let larger = (isBook ? first.width >= second.width : first.height >= second.height) ? first : second
        guard !larger.isEmpty else { return nil }

        return Self(content: larger, navigation: nil, isBook: isBook)
    }

    @MainActor
    static func reading(_ proxy: GeometryProxy, direction: LayoutDirection) -> Self? {
        if #available(iOS 27.1, *) {
            let regions = proxy.reservedRegions(kind: .division, options: .includeInactive)
            for region in regions where region.isActive {
                if let panes = resolve(size: proxy.size, region: region.frame, isRightToLeft: direction == .rightToLeft) {
                    return panes
                }
            }
        }
        return nil
    }
}

private struct BrowseFoldLayout: Layout {

    let panes: BrowseFoldPanes?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        // The TabView is always the first child. Only its proposal changes;
        // folding must not tear down navigation stacks or replace their paths.
        guard let content = subviews.first else { return }

        place(content, in: panes?.content ?? CGRect(origin: .zero, size: bounds.size), relativeTo: bounds)
        if let navigation = panes?.navigation, subviews.count > 1 {
            place(subviews[subviews.index(after: subviews.startIndex)], in: navigation, relativeTo: bounds)
        }
    }

    private func place(_ subview: LayoutSubview, in frame: CGRect, relativeTo bounds: CGRect) {
        subview.place(
            at: CGPoint(x: bounds.minX + frame.midX, y: bounds.minY + frame.midY),
            anchor: .center,
            proposal: ProposedViewSize(width: frame.width, height: frame.height)
        )
    }
}

private struct BrowseFoldContentSizeKey: EnvironmentKey {

    static let defaultValue: CGSize? = nil
}

extension EnvironmentValues {

    var browseFoldContentSize: CGSize? {
        get { self[BrowseFoldContentSizeKey.self] }
        set { self[BrowseFoldContentSizeKey.self] = newValue }
    }
}

private struct FirstTabSettingsBarButton: View {

    @Injected(\.currentUserSession)
    private var userSession

    @Router
    private var router

    @ContentBuilder
    var body: some View {
        if router.isRootOfPath,
           let userSession {
            SettingsBarButton(userSession: userSession) {
                router.route(to: .settings)
            }
        }
    }
}
#endif
