import AVFoundation
import KSPlayer
import SwiftUI

/// Source resolver remains outside this view; changing episodes creates a new lease/controller.
struct FilmPlayerView: View {
    let session: YingxiaCatVodPlaybackSession
    let onClose: () -> Void
    @EnvironmentObject private var store: BookStore
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let controller = session.controller {
                VideoPlayerView(content: .session(controller), onClose: onClose)
                    .id(ObjectIdentifier(controller))
                    .environmentObject(store)
                Menu {
                    ForEach(session.detail.routes) { route in
                        Menu(route.name) {
                            ForEach(route.episodes) { episode in
                                Button(episode.title) { session.play(routeID: route.id, episodeID: episode.id) }
                            }
                        }
                    }
                    if controller.usesKSPlayer {
                        Menu("音轨") {
                            ForEach(controller.ksKernel.embeddedTrackSnapshots(kind: .audio)) { track in
                                Button(track.title) { controller.ksKernel.selectEmbeddedTrack(kind: .audio, id: track.id) }
                            }
                        }
                        Menu("字幕") {
                            Button("关闭字幕") { controller.ksKernel.selectExternalSubtitle(id: nil) }
                            ForEach(controller.ksKernel.embeddedTrackSnapshots(kind: .subtitle)) { track in
                                Button(track.title) { controller.ksKernel.selectEmbeddedTrack(kind: .subtitle, id: track.id) }
                            }
                            ForEach(session.subtitles) { subtitle in
                                Button(subtitle.name) { session.selectExternal(subtitle) }
                            }
                        }
                    }
                    Button("重新解析本集") { session.play(routeID: session.routeID, episodeID: session.episodeID) }
                } label: {
                    Label("选集与轨道", systemImage: "list.bullet.rectangle")
                        .padding(12).background(.ultraThinMaterial, in: Capsule())
                }
                .foregroundStyle(.white).padding(.top, 70).padding(.trailing)
            } else if let failure = session.failure {
                VStack(spacing: 20) {
                    Text(failure).foregroundStyle(.white)
                    Button("重试") { session.start() }
                    Button("关闭", action: onClose)
                }.padding()
            } else { ProgressView().tint(.white) }
            if let failure = session.subtitleFailure {
                Text(failure).font(.caption).padding(12).foregroundStyle(.white)
                    .background(.black.opacity(0.8)).frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .task { session.start() }
        .onChange(of: session.controller?.phase) { _, phase in
            if phase == .ended { session.advanceToNextEpisode() }
        }
        .onDisappear { session.close() }
    }
}

struct FilmSubtitleOverlay: View {
    let parts: [SubtitlePart]
    var body: some View {
        VStack {
            Spacer()
            ForEach(parts) { part in
                if let image = part.image {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 180)
                }
                if let text = part.text?.string, !text.isEmpty {
                    Text(text).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                        .foregroundStyle(.white).padding(6).background(.black.opacity(0.7))
                }
            }
        }.padding(.horizontal, 28).padding(.bottom, 88)
    }
}
