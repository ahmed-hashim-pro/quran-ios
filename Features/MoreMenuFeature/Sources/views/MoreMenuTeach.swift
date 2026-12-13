//
//  MoreMenuTeach.swift
//  QuranEngine
//

import Localization
import NoorUI
import SwiftUI

struct MoreMenuTeach: View {
    var body: some View {
        NoorListItem(
            title: .text(lAndroid("teach_menu"))
        )
        .padding()
    }
}
