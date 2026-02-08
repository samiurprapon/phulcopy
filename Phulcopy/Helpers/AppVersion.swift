//
//  AppVersion.swift
//  Phulcopy
//
//  Created by Samiur Prapon on 2/6/25.
//

import Foundation

struct AppVersion {
    static var version: String {
        // populated from the MARKETING_VERSION build setting
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    static var versionString: String {
        "\(version)"
    }
}
