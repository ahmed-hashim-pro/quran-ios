//
//  RangeTiming.swift
//
//
//  Created by Mohamed Afifi on 2023-06-10.
//

import QuranKit

public struct RangeTiming {
    // MARK: Lifecycle

    public init(timings: [Sura: SuraTiming], endTime: Timing?, teachingStop: Timing? = nil) {
        self.timings = timings
        self.endTime = endTime
        self.teachingStop = teachingStop
    }

    // MARK: Public

    public let timings: [Sura: SuraTiming]
    public let endTime: Timing?
    /// Where a lesson's teacher stops the range's last ayah, at the end of its last word, when asked for and known.
    public let teachingStop: Timing?
}
