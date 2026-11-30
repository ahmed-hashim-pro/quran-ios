//
//  MoreMenuAutoTurn.swift
//  QuranEngine
//

import Localization
import NoorUI
import SwiftUI

struct MoreMenuAutoTurn: View {
    var body: some View {
        NoorListItem(
            title: .text(lAndroid("auto_turn_menu"))
        )
        .padding()
    }
}
