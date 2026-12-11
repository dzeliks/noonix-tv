#if os(iOS)
import MediaPlayer
import UIKit

/// what plays, for the system: control centre, the lock screen, the dynamic island, airplay from
/// there. its buttons come back to the player. the system runs the clock on its own from the
/// position, the rate and when they were said: told again only on a change (play, pause, a jump)
@MainActor
final class NowPlaying {
    static let shared = NowPlaying()
    private weak var player: MPVPlayer?
    private var wired = false
    private var artURL: String?
    private var artwork: MPMediaItemArtwork?
    private var artTask: Task<Void, Never>?

    func sync(_ p: MPVPlayer) {
        guard p.state == .playing || p.state == .opening else { clear(); return }
        player = p
        wire()
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: p.subtitle.flatMap(Self.episodeTitle) ?? p.title,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: p.exactPosition,
            MPNowPlayingInfoPropertyPlaybackRate: p.paused || p.state != .playing ? 0.0 : 1.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
        ]
        // an episode: the show above its name, like the tv app
        if p.subtitle != nil { info[MPMediaItemPropertyArtist] = p.title }
        if let s = p.subtitle { info[MPMediaItemPropertyAlbumTitle] = s.components(separatedBy: "  ").first ?? s }
        if p.duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = p.duration }
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        let c = MPNowPlayingInfoCenter.default()
        c.nowPlayingInfo = info
        c.playbackState = p.paused ? .paused : .playing
        loadArt(p.art)
    }

    func clear() {
        guard player != nil else { return }
        player = nil
        artTask?.cancel()
        artURL = nil
        artwork = nil
        let c = MPNowPlayingInfoCenter.default()
        c.nowPlayingInfo = nil
        c.playbackState = .stopped
    }

    /// "S1 · E2  Pilot" -> "Pilot"
    private static func episodeTitle(_ s: String) -> String? {
        let parts = s.components(separatedBy: "  ")
        return parts.count > 1 ? parts.dropFirst().joined(separator: "  ") : nil
    }

    private func loadArt(_ url: String?) {
        guard url != artURL else { return }
        artURL = url
        artwork = nil
        artTask?.cancel()
        guard let url, let u = URL(string: url) else { return }
        artTask = Task { [weak self] in
            guard let (data, _) = try? await URLSession.shared.data(from: u), !Task.isCancelled,
                  let img = UIImage(data: data) else { return }
            let art = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
            guard let self, self.artURL == url, let p = self.player else { return }
            self.artwork = art
            self.sync(p)
        }
    }

    /// the system's buttons: play, pause, 10 s jumps (like the player's own), the scrubber
    private func wire() {
        guard !wired else { return }
        wired = true
        let r = MPRemoteCommandCenter.shared()
        on(r.playCommand) { p, _ in p.setPaused(false) }
        on(r.pauseCommand) { p, _ in p.setPaused(true) }
        on(r.togglePlayPauseCommand) { p, _ in p.togglePause() }
        r.skipBackwardCommand.preferredIntervals = [10]
        r.skipForwardCommand.preferredIntervals = [10]
        on(r.skipBackwardCommand) { p, _ in p.seek(by: -10) }
        on(r.skipForwardCommand) { p, _ in p.seek(by: 10) }
        on(r.changePlaybackPositionCommand) { p, e in
            if let e = e as? MPChangePlaybackPositionCommandEvent { p.seek(to: e.positionTime) }
        }
        // no next / previous track: an episode's next comes through the player's own prompt
        r.nextTrackCommand.isEnabled = false
        r.previousTrackCommand.isEnabled = false
    }

    /// the system calls these on the main thread
    private func on(_ c: MPRemoteCommand, _ f: @escaping @MainActor (MPVPlayer, MPRemoteCommandEvent) -> Void) {
        c.addTarget { e in
            MainActor.assumeIsolated {
                guard let p = NowPlaying.shared.player else { return MPRemoteCommandHandlerStatus.noActionableNowPlayingItem }
                f(p, e)
                NowPlaying.shared.sync(p)
                return .success
            }
        }
    }
}
#endif
