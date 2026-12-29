//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import SwiftUI

// TODO: scroll if description too long

@MainActor
struct MediaInfoSupplement {

    @SharedBaseItem
    var item: BaseItemDto

    nonisolated let id: String

    init(item: BaseItemDto) {
        self.item = item
        self.id = "MediaInfo-\(item.id ?? "any")"
    }
}

extension MediaInfoSupplement: VideoPlayerSupplement {

    nonisolated var displayText: Text {
        L10n.info
    }

    @ContentBuilder
    var body: some View {
        InfoOverlay(item: item)
    }

    private struct InfoOverlay: PresentationView {

        @AdaptiveLayout
        private var viewLayout

        @Environment(VideoPlayer.ViewState.self)
        private var viewState
        @Environment(MediaSession.self)
        private var mediaSession

        @SharedBaseItem
        private var item: BaseItemDto

        @State
        private var recordingViewModel: RecordingTimerViewModel
        @State
        private var endsAtLabel: String?

        init(item: BaseItemDto) {
            self.item = item
            self.recordingViewModel = RecordingTimerViewModel(item: item)
        }

        private var overview: String? {
            ($item.overview ?? $item.currentProgramOverview)?.plainText
        }

        private var textSpacing: CGFloat {
            viewLayout.supplementCardInset / 3
        }

        @ContentBuilder
        private var accessoryView: some View {
            DotHStack {
                if item.type == .episode {
                    if let premiereDateLabel = item.premiereDateLabel {
                        Text(premiereDateLabel)
                    }

                    if let locator = item.seasonEpisodeLocator {
                        locator.displayText
                    }
                } else if let premiereYear = item.premiereDateYear {
                    Text(premiereYear)
                }

                if let runtime = item.runtime {
                    Text(runtime, format: .hourMinuteNarrow)
                }

                if let officialRating = item.officialRating {
                    Text(officialRating)
                }

                if let endsAtLabel {
                    Text(endsAtLabel)
                }

                if (mediaSession.playbackItem?.mediaSource.videoType ?? item.videoType)?.isDisc == true {
                    Label(L10n.discPlaybackWarning, systemImage: "exclamationmark.triangle.fill")
                        .labelStyle(.sectionFooterWithImage(imageStyle: .orange))
                        .lineLimit(1)
                }
            }
            .onChange(of: mediaSession.seconds, initial: true) { _, seconds in
                let newLabel = makeEndsAtLabel(seconds: seconds)

                if newLabel != endsAtLabel {
                    endsAtLabel = newLabel
                }
            }
        }

        @ContentBuilder
        private var recordButtons: some View {
            VStack(spacing: viewLayout.supplementCardInset) {
                Button(role: recordingViewModel.recordingTimer != nil ? .destructive : nil) {
                    recordingViewModel.toggleRecording()
                } label: {
                    Group {
                        if let recordingTimer = recordingViewModel.recordingTimer {
                            Label(
                                recordingTimer.status == .inProgress ? L10n.stopRecording : L10n.cancelRecording,
                                systemImage: "record.circle.fill"
                            )
                        } else {
                            Label(L10n.record, systemImage: "record.circle")
                        }
                    }
                    .font(.subheadline)
                    .fontWeight(.semibold)
                }
                .frame(height: viewLayout.supplementLogoHeight)

                if recordingViewModel.program?.isSeries == true {
                    Button(role: recordingViewModel.seriesRecordingTimer != nil ? .destructive : nil) {
                        recordingViewModel.toggleSeriesRecording()
                    } label: {
                        Group {
                            if recordingViewModel.seriesRecordingTimer != nil {
                                Label(L10n.cancelSeriesRecording, systemImage: "smallcircle.filled.circle.fill")
                            } else {
                                Label(L10n.recordSeries, systemImage: "smallcircle.filled.circle")
                            }
                        }
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    }
                    .frame(height: viewLayout.supplementLogoHeight)
                }
            }
            .buttonStyle(.supplementAction)
            .enabled(recordingViewModel.canManageRecordings)
            #if os(tvOS)
            .focusSection()
            #endif
            .onAppear {
                recordingViewModel.refresh()
            }
            .onReceive(Notifications[.recordingTimersDidChange].publisher) {
                recordingViewModel.refresh()
            }
            .errorAlert(recordingViewModel.events)
        }

        @ContentBuilder
        private var fromBeginningButton: some View {
            Button {
                guard mediaSession.seek(to: .zero) else { return }

                mediaSession.setPlaybackRequestStatus(status: .playing)
                viewState.selectedSupplementID = nil
            } label: {
                Label(L10n.fromBeginning, systemImage: "play.fill")
                    .font(.subheadline)
                    .fontWeight(.semibold)
            }
            .buttonStyle(.supplementAction)
            .frame(height: viewLayout.supplementLogoHeight)
        }

        // TODO: may need to be a layout for correct overview frame
        //       with scrolling if too long
        @ContentBuilder
        var standardView: some View {
            CompactOrRegularView(
                isCompact: viewState.isCompact
            ) {
                compactView
            } regularView: {
                regularContent
            }
            .padding(viewLayout.supplementContentInsets(safeArea: viewState.supplementInsets))
            .task(id: item.currentProgram?.id) {
                await recordingViewModel.refresh()
            }
        }

        @ContentBuilder
        private var compactView: some View {
            VStack(alignment: .leading, spacing: textSpacing) {
                item.displayText
                    .fontWeight(.semibold)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if let currentProgram = item.currentProgram {
                    currentProgram.displayText
                        .fontWeight(.semibold)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(.secondary)
                }

                if let overview {
                    Text(overview)
                        .font(.subheadline)
                        .fontWeight(.regular)
                }

                accessoryView
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if mediaSession.can(.seek) {
                    fromBeginningButton
                        .frame(maxWidth: .infinity)
                        .padding(.top, viewLayout.supplementCardInset)
                } else if item.isLiveStream, item.canBeRecorded {
                    recordButtons
                        .frame(maxWidth: .infinity)
                        .padding(.top, viewLayout.supplementCardInset)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }

        @ContentBuilder
        private var regularContent: some View {
            HStack(alignment: .bottom, spacing: viewLayout.supplementCardInset) {
                // TODO: determine what to do with non-portrait (channel, home video) images
                //       - use aspect ratio?
                PosterImage(
                    item: item,
                    type: item.preferredPosterDisplayType,
                    contentMode: .fit
                )
                #if os(tvOS)
                .clipShape(RoundedRectangle(cornerRadius: viewLayout.supplementCardContentCornerRadius))
                #else
                    .posterCornerRadius(item.preferredPosterDisplayType)
                #endif
                .withViewContext(.isOverComplexContent)

                VStack(alignment: .leading, spacing: textSpacing) {
                    item.displayText
                        .font(.callout)
                        .fontWeight(.semibold)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if let currentProgram = item.currentProgram {
                        currentProgram.displayText
                            .font(.callout)
                            .fontWeight(.semibold)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .foregroundStyle(.secondary)
                    }

                    if let overview {
                        Text(overview)
                            .font(.subheadline)
                            .fontWeight(.regular)
                            .lineLimit(4)
                    }

                    accessoryView
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if mediaSession.can(.seek) {
                    AlternateLayoutView {
                        Label(L10n.fromBeginning, systemImage: "play.fill")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .padding(.horizontal, viewLayout.supplementCardInset)
                            .frame(height: viewLayout.supplementLogoHeight)
                    } content: {
                        fromBeginningButton
                    }
                } else if item.isLiveStream, item.canBeRecorded {
                    recordButtons
                }
            }
        }

        @ContentBuilder
        var largeView: some View {
            let cardShape = RoundedRectangle(cornerRadius: viewLayout.supplementCardCornerRadius)

            regularContent
                .padding(viewLayout.supplementCardInset)
                .background(.thinMaterial, in: cardShape)
                .clipShape(cardShape)
                .padding(viewLayout.supplementContentInsets(safeArea: viewState.supplementInsets))
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .focusable(
                    !mediaSession.can(.seek)
                        && (!item.isLiveStream || !item.canBeRecorded || !recordingViewModel.canManageRecordings)
                )
                .focusSection()
                .task(id: item.currentProgram?.id) {
                    await recordingViewModel.refresh()
                }
        }

        private func makeEndsAtLabel(seconds: Duration) -> String? {
            guard !item.isLiveStream,
                  item.type != .recording,
                  let runtime = item.runtime,
                  runtime > .zero,
                  mediaSession.rate > 0
            else { return nil }

            let remaining = max(runtime - seconds, .zero)
            let endDate = Date.now.addingTimeInterval(remaining.seconds / mediaSession.rate)

            return L10n.endsAt(endDate.formatted(date: .omitted, time: .shortened))
        }
    }
}
