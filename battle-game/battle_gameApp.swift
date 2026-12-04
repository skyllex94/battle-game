//
//  battle_gameApp.swift
//  battle-game
//
//  Created by Kamen Kanchev on 9/13/26.
//

import SwiftUI

@main
struct battle_gameApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
                .task {
                    // Best practice: start the transaction listener once at
                    // launch so interrupted / Ask-to-Buy purchases complete.
                    StoreService.shared.start()
                }
        }
    }
}
