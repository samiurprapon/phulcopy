//
//  VaultMetadata.swift
//  Phulcopy
//
//  Vault metadata structure for additional vault item info
//

import Foundation

struct VaultMetadata: Codable, Equatable {
    var source: String?        // Where it came from (clipboard, manual entry, etc.)
    var tags: [String]?        // User-defined tags
    var notes: String?         // User notes
    var customFields: [String: String]?  // Flexible custom data
}
