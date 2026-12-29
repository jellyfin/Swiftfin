//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI
#if os(tvOS)
@_spi(Advanced) import SwiftUIIntrospect
#endif

extension FocusedValues {

    @Entry
    var formLearnMore: (section: String, content: AnyView)?

    #if os(tvOS)
    @Entry
    fileprivate var focusedForm: Namespace.ID?
    #endif
}

// MARK: - Form Overloads

@ContentBuilder
@MainActor
func Form(
    _ title: any Displayable? = nil,
    systemImage: String,
    @ContentBuilder content: () -> some View,
    @ContentBuilder toolbar: () -> some View = { EmptyView() }
) -> some View {
    PlatformForm(title: title?.displayText, content: content(), toolbar: toolbar()) {
        Image(systemName: systemImage).formIcon
    }
}

@ContentBuilder
@MainActor
func Form(
    _ title: any Displayable? = nil,
    image: ImageResource,
    @ContentBuilder content: () -> some View
) -> some View {
    PlatformForm(title: title?.displayText, content: content(), toolbar: EmptyView()) {
        Image(image).formIcon
    }
}

private extension Image {

    @ContentBuilder
    var formIcon: some View {
        resizable()
            .aspectRatio(contentMode: .fit)
            .frame(maxWidth: 400)
    }
}

enum FormImageStyle {

    case icon
    case preview
}

@ContentBuilder
@MainActor
func Form(
    _ title: any Displayable? = nil,
    imageStyle: FormImageStyle = .icon,
    @ContentBuilder content: () -> some View,
    @ContentBuilder image: @escaping @MainActor () -> some View
) -> some View {
    PlatformForm(
        title: title?.displayText,
        content: content(),
        toolbar: EmptyView(),
        imageStyle: imageStyle,
        image: image
    )
}

private struct PrimaryToggleStyle: ToggleStyle {

    @ContentBuilder
    func makeBody(configuration: Configuration) -> some View {
        Toggle(isOn: configuration.$isOn) {
            configuration.label
                .foregroundStyle(Color.primary)
        }
    }
}

// MARK: - Platform Form

private struct PlatformForm<Content: View, Toolbar: View, Image: View>: PresentationView {

    #if os(tvOS)
    @Environment(\.inlineFormTransitioning)
    private var isTransitioning
    @Environment(\.inlineFormPosition)
    private var position
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    @Namespace
    private var formID
    #endif

    let title: Text?
    let content: Content
    let toolbar: Toolbar
    var imageStyle: FormImageStyle = .icon
    let image: @MainActor () -> Image

    @ContentBuilder
    var standardView: some View {
        standalone {
            Form {
                content
            }
            .toolbarTitleDisplayMode(.inline)
        }
    }

    @ContentBuilder
    private func standalone(@ContentBuilder _ form: () -> some View) -> some View {
        form()
            .ifLet(title) { $0.navigationTitle($1) }
            .if(Toolbar.self != EmptyView.self) { view in
                view.topBarTrailing { toolbar }
            }
    }

    @ContentBuilder
    var largeView: some View {
        #if os(tvOS)
        if let position, let title {
            let duration = InlineFormPosition.duration(reduceMotion: reduceMotion)
            let visible = position == .current

            HStack(spacing: 0) {
                descriptionView(title)
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .isVisible(visible)
                    .animation(visible ? .easeIn(duration: duration) : .easeOut(duration: duration * 0.75), value: position)

                form
                    .introspect(.form, on: .tvOS(.v26...)) { table in
                        table.remembersLastFocusedIndexPath = true
                        table.accessibilityElementsHidden = !visible
                    }
                    .safeAreaInset(edge: .top, alignment: .trailing, spacing: 0) {
                        if Toolbar.self != EmptyView.self {
                            toolbar
                                .disabled(isTransitioning)
                                .padding(.bottom, 20)
                        }
                    }
                    .focusedValue(\.focusedForm, formID)
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .offset(x: reduceMotion ? 0 : position.rawValue * 200)
                    .animation(.timingCurve(0.25, 0.5, 0.45, 1, duration: duration), value: position)
                    .mask { leadingEdgeMask }
                    .opacity(visible ? 1 : 0)
                    .animation(.easeOut(duration: visible || reduceMotion ? duration : duration * 0.5), value: position)
            }
        } else {
            standalone {
                HStack {
                    descriptionView(nil)
                        .frame(maxWidth: .infinity)

                    form
                }
            }
        }
        #else
        standardView
        #endif
    }

    #if os(tvOS)
    @ContentBuilder
    private var leadingEdgeMask: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .white], startPoint: .leading, endPoint: .trailing)
                .frame(width: 100)

            Color.white
        }
        .padding(.horizontal, -100)
        .padding(.vertical, -20)
    }

    @ContentBuilder
    private var form: some View {
        Form {
            content
        }
        .scrollClipDisabled()
        .toggleStyle(PrimaryToggleStyle())
        .mask {
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [.clear, .white],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 20)

                Color.white

                LinearGradient(
                    colors: [.white, .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 20)
            }
            .padding(.horizontal, -100)
            .padding(.vertical, -20)
        }
    }

    @ContentBuilder
    private func descriptionView(_ title: Text?) -> some View {
        FormDescription(
            formID: position == nil ? nil : formID,
            isPresented: position == nil || position == .current || isTransitioning
        ) {
            if let title {
                VStack(spacing: 32) {
                    switch imageStyle {
                    case .icon:
                        image()
                            .frame(width: 256, height: 256)
                            .accessibilityHidden(true)

                    case .preview:
                        image()
                    }

                    title
                        .font(.largeTitle.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .accessibilityAddTraits(.isHeader)
                }
                .padding(60)
                .allowsHitTesting(false)
            } else {
                image()
            }
        }
    }
    #endif
}

#if os(tvOS)
private struct FormDescription<Content: View>: View {

    private struct Focus: Equatable {

        let form: Namespace.ID?
        let section: String?
    }

    @FocusedValue(\.focusedForm)
    private var focusedForm
    @FocusedValue(\.formLearnMore)
    private var focusedLearnMore

    @State
    private var lastHint: AnyView?

    let formID: Namespace.ID?
    let isPresented: Bool
    @ContentBuilder
    let content: Content

    @ContentBuilder
    var body: some View {
        let focus = Focus(form: focusedForm, section: focusedLearnMore?.section)
        let hint = focusedForm == formID ? focusedLearnMore?.content : lastHint

        ZStack {
            content
                .opacity(hint == nil ? 1 : 0.15)
                .accessibilityHidden(hint != nil)

            if let hint, isPresented {
                learnMoreModal(hint)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: hint == nil)
        .onChange(of: focus, initial: true) {
            guard let formID, focusedForm == formID else { return }

            lastHint = focusedLearnMore?.content
        }
    }

    @ContentBuilder
    private func learnMoreModal(_ content: AnyView) -> some View {
        Marquee(axis: .vertical, resetType: .bounce, speed: 30, fade: 20) {
            VStack(alignment: .leading, spacing: 16) {
                content
                    .labeledContentStyle(LearnMoreLabeledContentStyle())
                    .foregroundStyle(Color.primary, Color.secondary)
            }
            .edgePadding()
        }
        .background {
            ContainerRelativeShape()
                .fill(Material.thick)
        }
        .overlay(
            ContainerRelativeShape()
                .stroke(
                    .white.opacity(0.1),
                    lineWidth: 1
                )
        )
        .containerShape(RoundedRectangle(cornerRadius: 20))
        .padding()
    }
}
#endif
