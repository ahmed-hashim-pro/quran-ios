//
//  ReciterTimingRetriever.swift
//  Quran
//
//  Created by Mohamed Afifi on 5/20/16.
//

import AudioTimingPersistence
import Foundation
import QuranAudio
import QuranKit
import Utilities
import VLogging

public struct ReciterTimingRetriever {
    // MARK: Lifecycle

    public init() {
    }

    // MARK: Public

    /// With `teaching`, the range also carries where the last ayah stops: the end of its last word, when the
    /// timing database has word timings.
    public func timing(
        for reciter: Reciter,
        from start: AyahNumber,
        to end: AyahNumber,
        teaching: Bool = false
    ) async throws -> RangeTiming {
        let suras = start.sura.array(to: end.sura)
        let timings = try await retrieveTiming(for: reciter, suras: suras)

        // determine end time
        let endTime = getEndTime(timings: timings, from: start, to: end)

        // filter out uneeded timings
        let filteredTimings = filteredTimings(timings: timings, from: start, to: end)

        let teachingStop = teaching ? try await teachingStop(for: reciter, at: end) : nil
        return RangeTiming(timings: filteredTimings, endTime: endTime, teachingStop: teachingStop)
    }

    /// One reading of `from...to` of `sura` in milliseconds from the reciter's downloaded timing database; zero
    /// when there is none or it does not cover the piece.
    public func teacherSpanMilliseconds(for reciter: Reciter, sura: Int, from: Int, to: Int) async -> Int {
        guard let filePath = reciter.localDatabasePath, filePath.isReachable else {
            return 0
        }
        do {
            let timings = try await persistenceFactory(filePath.url).getTeachingTimings(sura: sura)
            return TeacherSpan.milliseconds(starts: timings.starts, stops: timings.stops, from: from, to: to)
        } catch {
            logger.error("Cannot read the teacher's timings. Error: \(error)")
            return 0
        }
    }

    /// The ayahs of `sura` that the reciter reads together with the next one, from the downloaded timing database; none
    /// when there is none.
    public func joinedAyahs(for reciter: Reciter, sura: Int) async -> Set<Int> {
        guard let filePath = reciter.localDatabasePath, filePath.isReachable else {
            return []
        }
        do {
            return JoinedAyahs.all(starts: try await persistenceFactory(filePath.url).getTeachingTimings(sura: sura).starts)
        } catch {
            logger.error("Cannot read the ayahs read together. Error: \(error)")
            return []
        }
    }

    // MARK: Internal

    let persistenceFactory: (URL) -> AyahTimingPersistence = GRDBAyahTimingPersistence.init

    // MARK: Private

    private func retrieveTiming(for reciter: Reciter, suras: [Sura]) async throws -> [Sura: SuraTiming] {
        guard let filePath = reciter.localDatabasePath else {
            fatalError("Gapped reciters are not supported.")
        }
        let persistence = persistenceFactory(filePath.url)

        var result: [Sura: SuraTiming] = [:]
        for sura in suras {
            let timings = try await persistence.getOrderedTimingForSura(startAyah: sura.firstVerse)
            result[sura] = timings.endingAfterItsLastAyah
        }
        return result
    }

    private func teachingStop(for reciter: Reciter, at ayah: AyahNumber) async throws -> Timing? {
        guard let filePath = reciter.localDatabasePath else {
            return nil
        }
        let timings = try await persistenceFactory(filePath.url).getTeachingTimings(sura: ayah.sura.suraNumber)
        return timings.stops[JoinedAyahs.last(with: ayah.ayah, starts: timings.starts)].map { Timing(time: $0) }
    }

    private func getEndTime(timings: [Sura: SuraTiming], from start: AyahNumber, to end: AyahNumber) -> Timing? {
        let lastSuraTimings = timings[end.sura]!
        if let endIndex = lastSuraTimings.verses.firstIndex(where: { $0.ayah == end }) {
            let start = lastSuraTimings.verses[endIndex].time.seconds
            let next = lastSuraTimings.verses[(endIndex + 1)...].first { $0.time.seconds > start }
            return next?.time ?? lastSuraTimings.endTime
        }
        logger.error("lastSuraTimings doesn't have the end verse")
        return nil
    }

    private func filteredTimings(
        timings: [Sura: SuraTiming],
        from start: AyahNumber,
        to end: AyahNumber
    ) -> [Sura: SuraTiming] {
        // filter out uneeded timings
        var mutableTimings: [Sura: SuraTiming] = [:]
        let ayahSet = Set(start.array(to: end))
        for (sura, suraTimings) in timings {
            var endTime: Timing?
            if let suraEndTime = suraTimings.endTime {
                if ayahSet.contains(suraTimings.verses.last!.ayah) {
                    endTime = suraEndTime
                }
            }
            mutableTimings[sura] = SuraTiming(verses: suraTimings.verses.filter { ayahSet.contains($0.ayah) }, endTime: endTime)
        }
        return mutableTimings
    }
}

private extension SuraTiming {
    /// Some timing databases put the sura's end before its last ayah: then it is not known, and the file's end stands.
    var endingAfterItsLastAyah: SuraTiming {
        guard let endTime, let last = verses.last, endTime.seconds <= last.time.seconds else {
            return self
        }
        return SuraTiming(verses: verses, endTime: nil)
    }
}
