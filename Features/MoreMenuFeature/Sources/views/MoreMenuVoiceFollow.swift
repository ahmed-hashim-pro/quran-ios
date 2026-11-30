//
//  MoreMenuVoiceFollow.swift
//  QuranEngine
//

import Localization
import NoorUI
import SwiftUI

struct MoreMenuVoiceFollow: View {
    var body: some View {
        NoorListItem(
            title: .text(lAndroid("voice_follow_settings_menu"))
        )
        .padding()
    }
}
