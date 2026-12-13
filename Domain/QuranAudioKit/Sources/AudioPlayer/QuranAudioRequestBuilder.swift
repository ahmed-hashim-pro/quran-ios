//
//  QuranAudioRequestBuilder.swift
//  Quran
//
//  Created by Afifi, Mohamed on 4/28/19.
//  Copyright © 2019 Quran.com. All rights reserved.
//

import QueuePlayer
import QuranAudio
import QuranKit

// TODO: Convert to struct.
protocol QuranAudioRequest: Sendable {
    func getRequest() -> AudioRequest
    func getAyahNumberFrom(fileIndex: Int, frameIndex: Int) -> AyahNumber
    func getPlayerInfo(for fileIndex: Int) -> PlayerItemInfo
    func withVerseDelay(_ delay: VerseDelay) -> any QuranAudioRequest
    func withRepetitionDelay(_ delay: RepetitionDelay) -> any QuranAudioRequest
}

protocol QuranAudioRequestBuilder {
    func buildRequest(
        with reciter: Reciter,
        from start: AyahNumber,
        to end: AyahNumber,
        frameRuns: Runs,
        requestRuns: Runs,
        streaming: Bool,
        teaching: Bool
    ) async throws -> QuranAudioRequest
}

extension QuranAudioRequestBuilder {
    func buildRequest(
        with reciter: Reciter,
        from start: AyahNumber,
        to end: AyahNumber,
        frameRuns: Runs,
        requestRuns: Runs,
        streaming: Bool
    ) async throws -> QuranAudioRequest {
        try await buildRequest(
            with: reciter, from: start, to: end, frameRuns: frameRuns, requestRuns: requestRuns,
            streaming: streaming, teaching: false
        )
    }
}
