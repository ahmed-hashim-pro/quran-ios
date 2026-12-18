//
//  AudioBannerHostChrome.swift
//  QuranEngine
//

/// What the banner's play control shows, for a host that draws its own.
public enum AudioBannerHostAudio: Equatable, Sendable {
    case stopped
    case playing
    case paused
    case downloading
    case confirmingDownload
}

extension AudioBannerViewModel {
    /// The banner's own Play, so a lesson can take it and a page with several places to start asks where.
    public func playFromHost() {
        playFromBanner()
    }
}

extension PlaybackState {
    var hostAudio: AudioBannerHostAudio {
        switch self {
        case .playing: .playing
        case .paused: .paused
        case .stopped: .stopped
        case .downloading: .downloading
        case .confirmingDownload: .confirmingDownload
        }
    }
}
