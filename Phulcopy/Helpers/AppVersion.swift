//
//  AppVersion.swift
//  Phulcopy
//
//  Created by Samiur Prapon on 2/6/25.
//

import Foundation

struct AppVersion {
    static var version: String {
        Bundle.main.infoDictionary?["VersionString"] as? String ?? "0.0.0"
    }

    static var versionString: String {
        "\(version)"
    }
}
