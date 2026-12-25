//
//  PhulcopyApp.swift
//  Phulcopy
//
//  Created by Samiur Prapon on 31/5/25.
//

import SwiftUI

@main
struct PhulcopyApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

  var body: some Scene {
    Settings {
      EmptyView()
    }
  }
}
