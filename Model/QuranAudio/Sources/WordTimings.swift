//
//  WordTimings.swift
//  QuranEngine
//

import Foundation

/// The word timings of the gapless timing databases: a `words` column of `wordIndex:startMs:endMs,...` on the
/// sura's own clock, as the `time` column is. My Stream's Learn with the teacher stops an ayah at the end of
/// its last word, since with some reciters the next ayah starts before that word ends.
public enum WordTimings {
    /// The teacher is let finish: how long after the last word's end the audio stops.
    public static let tailMilliseconds = 150

    /// The end, in milliseconds, of the word that ends latest, or nil when there are none or none can be read.
    public static func lastWordEnd(_ words: String?) -> Int? {
        guard let words, !words.isEmpty else {
            return nil
        }
        var last: Int?
        for word in words.split(separator: ",") {
            let parts = word.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count >= 3,
                  let start = Int(parts[1].trimmingCharacters(in: .whitespaces)),
                  let end = Int(parts[2].trimmingCharacters(in: .whitespaces)),
                  end >= start, end > 0
            else {
                continue
            }
            last = max(last ?? end, end)
        }
        return last
    }

    /// Where a teaching play of an ayah stops: its last word's end plus the tail; nil for the ayah's ordinary end.
    public static func stop(_ words: String?) -> Int? {
        lastWordEnd(words).map { $0 + tailMilliseconds }
    }
}

/// The teacher's own time for a piece, as My Stream's Android works it out from the timing database.
public enum TeacherSpan {
    /// One reading of ayahs `from...to` in milliseconds. `starts` are the ayahs' start times by ayah (999 may hold the
    /// end of the sura), `stops` the teaching stops by ayah. Begin is the start of `from`; end is the stop of `to`,
    /// else the start of the next ayah, else the sura's end row. Zero when the timings do not cover the piece.
    public static func milliseconds(starts: [Int: Int], stops: [Int: Int], from: Int, to: Int) -> Int {
        guard let begin = starts[from], let end = stops[to] ?? starts[to + 1] ?? starts[999], end > begin else {
            return 0
        }
        return end - begin
    }
}
