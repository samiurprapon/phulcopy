//
//  VaultItemType.swift
//  Phulcopy
//
//  Vault item type enumeration
//

import Foundation

enum VaultItemType: String, Codable, CaseIterable {
    case general = "General"
    case apiKey = "API Key"
    case sshKey = "SSH Key"
    case usernamePassword = "Username & Password"
    case emailPassword = "Email & Password"
    case creditCard = "Credit Card"
    case note = "Secure Note"
    case other = "Other"

    var icon: String {
        switch self {
        case .general: return "doc.text"
        case .apiKey: return "key.fill"
        case .sshKey: return "terminal.fill"
        case .usernamePassword: return "person.fill"
        case .emailPassword: return "envelope.fill"
        case .creditCard: return "creditcard.fill"
        case .note: return "note.text"
        case .other: return "folder.fill"
        }
    }

    var description: String {
        return rawValue
    }
}
