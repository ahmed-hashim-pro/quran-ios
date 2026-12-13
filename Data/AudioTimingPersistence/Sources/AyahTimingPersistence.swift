//
//  AyahTimingPersistence.swift
//  Quran
//
//  Created by Mohamed Afifi on 5/20/16.
//
//  Quran for iOS is a Quran reading application for iOS.
//  Copyright (C) 2017  Quran.com
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//

import QuranAudio
import QuranKit

/// A sura's ayah start times and teaching stops, in milliseconds on the sura's clock, by ayah. Ayah 0 holds the
/// basmalah's start and 999 the end of the sura. The stops are empty for a database with no word timings.
public struct TeachingTimings: Equatable, Sendable {
    public init(starts: [Int: Int], stops: [Int: Int]) {
        self.starts = starts
        self.stops = stops
    }

    public let starts: [Int: Int]
    public let stops: [Int: Int]
}

public protocol AyahTimingPersistence {
    func getVersion() async throws -> Int
    func getOrderedTimingForSura(startAyah: AyahNumber) async throws -> SuraTiming
    func getTeachingTimings(sura: Int) async throws -> TeachingTimings
}
