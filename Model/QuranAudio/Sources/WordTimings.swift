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
        let last = starts.filter { $0.key < 999 }.max { $0.key < $1.key }
        let suraEnd = starts[999].flatMap { $0 > (last?.value ?? 0) ? $0 : nil }
        guard let begin = starts[from], let end = stops[to] ?? JoinedAyahs.nextStart(after: to, starts: starts) ?? suraEnd,
              end > begin
        else {
            return 0
        }
        return end - begin
    }
}

/// Ayahs with equal starts in a timing database (`starts`, by ayah) are read together: they last until the next later
/// start.
public enum JoinedAyahs {
    /// The ayahs that start together with the one after them.
    public static func all(starts: [Int: Int]) -> Set<Int> {
        Set(starts.keys.filter { $0 >= 1 && $0 < 998 && starts[$0 + 1] == starts[$0] })
    }

    /// The last of the ayahs read together with `ayah`: itself when it is read alone.
    public static func last(with ayah: Int, starts: [Int: Int]) -> Int {
        var last = ayah
        while last < 998, let next = starts[last + 1], next == starts[last] {
            last += 1
        }
        return last
    }

    /// The start of the first ayah after `ayah` that begins later than it.
    public static func nextStart(after ayah: Int, starts: [Int: Int]) -> Int? {
        let own = starts[ayah] ?? 0
        return starts.filter { $0.key > ayah && $0.key < 999 && $0.value > own }.min { $0.key < $1.key }?.value
    }
}
