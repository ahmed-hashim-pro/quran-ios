//
//  QuranHostTap.swift
//  QuranEngine
//

import QuranKit

/// What a tap on the page does to the host's selection.
enum QuranHostTap: Equatable {
    case select(AyahNumber)
    case clear
    /// The tap is the reader's own.
    case unused

    static func on(_ verse: AyahNumber?, selected: AyahNumber?) -> QuranHostTap {
        guard let verse else {
            return selected == nil ? .unused : .clear
        }
        return verse == selected ? .clear : .select(verse)
    }
}
