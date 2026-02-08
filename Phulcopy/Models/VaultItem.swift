//
//  VaultItem.swift
//  Phulcopy
//
//  Vault data model
//

import Foundation
import SwiftUI

struct VaultItem: Identifiable, Codable, Equatable {
    let id: UUID
    var content: String
    let createdAt: Date
    var updatedAt: Date
    var itemType: VaultItemType
    var metadata: VaultMetadata?
    var isEncrypted: Bool  // Reserved for future encryption support

    init(
        id: UUID = UUID(),
        content: String,
        createdAt: Date = Date(),
        itemType: VaultItemType = .general,
        metadata: VaultMetadata? = nil,
        isEncrypted: Bool = false
    ) {
        self.id = id
        self.content = content
        self.createdAt = createdAt
        self.updatedAt = createdAt
        self.itemType = itemType
        self.metadata = metadata
        self.isEncrypted = isEncrypted
    }

    // MARK: - Equatable

    static func == (lhs: VaultItem, rhs: VaultItem) -> Bool {
        lhs.id == rhs.id &&
        lhs.content == rhs.content &&
        lhs.createdAt == rhs.createdAt &&
        lhs.updatedAt == rhs.updatedAt &&
        lhs.itemType == rhs.itemType &&
        lhs.metadata == rhs.metadata &&
        lhs.isEncrypted == rhs.isEncrypted
    }

    // Display properties (similar to ClipboardItem)
    var displayContent: String {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count > AppConstants.Vault.maxDisplayLength {
            return String(trimmed.prefix(AppConstants.Vault.maxDisplayLength)) + "..."
        }
        return trimmed
    }

    var timeAgo: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: createdAt, relativeTo: Date())
    }

    var addedToVaultTimeAgo: String {
        "Added to vault " + timeAgo
    }
}
