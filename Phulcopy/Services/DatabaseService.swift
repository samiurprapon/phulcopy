//
//  DatabaseService.swift
//  Phulcopy
//
//  SQLite database operations for vault items using native SQLite3.
//  All methods are synchronous and expected to run on the main thread
//  alongside VaultManager — the single connection is never touched
//  concurrently.
//

import Foundation
import SQLite3

class DatabaseService {
	static let shared = DatabaseService()

	private var db: OpaquePointer?

	private init() {
		setupDatabase()
	}

	// MARK: - Database Setup

	private func setupDatabase() {
		do {
			// Get app support directory
			let fileManager = FileManager.default
			guard let appSupportURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
				assertionFailure("Vault database: unable to access App Support directory")
				return
			}

			// Create app directory if needed
			let appDirectory = appSupportURL.appendingPathComponent("Phulcopy")
			if !fileManager.fileExists(atPath: appDirectory.path) {
				try fileManager.createDirectory(at: appDirectory, withIntermediateDirectories: true)
			}

			// Create database file path
			let dbPath = appDirectory.appendingPathComponent("vault.db").path

			// Open database
			if sqlite3_open(dbPath, &db) != SQLITE_OK {
				assertionFailure("Vault database: unable to open database")
				return
			}

			// Create tables
			try createTables()
		} catch {
			assertionFailure("Vault database setup failed: \(error)")
		}
	}

	private func createTables() throws {
		// Create vault_items table
		let createVaultItemsTable = """
		CREATE TABLE IF NOT EXISTS vault_items (
			id TEXT PRIMARY KEY,
			content TEXT NOT NULL,
			createdAt REAL NOT NULL,
			updatedAt REAL NOT NULL,
			itemType TEXT NOT NULL,
			metadata TEXT,
			isEncrypted INTEGER NOT NULL DEFAULT 0
		);
		"""

		if sqlite3_exec(db, createVaultItemsTable, nil, nil, nil) != SQLITE_OK {
			let errmsg = String(cString: sqlite3_errmsg(db))
			throw DatabaseError.setupFailed("Failed to create vault_items table: \(errmsg)")
		}
	}

	// MARK: - Vault Item Operations

	func insertVaultItem(_ item: VaultItem) throws {
		let query = """
		INSERT INTO vault_items (id, content, createdAt, updatedAt, itemType, metadata, isEncrypted)
		VALUES (?, ?, ?, ?, ?, ?, ?);
		"""

		var statement: OpaquePointer?

		if sqlite3_prepare_v2(db, query, -1, &statement, nil) != SQLITE_OK {
			throw DatabaseError.insertFailed
		}

		defer { sqlite3_finalize(statement) }

		// Bind parameters
		let idString = item.id.uuidString
		sqlite3_bind_text(statement, 1, (idString as NSString).utf8String, -1, nil)
		sqlite3_bind_text(statement, 2, (item.content as NSString).utf8String, -1, nil)
		sqlite3_bind_double(statement, 3, item.createdAt.timeIntervalSince1970)
		sqlite3_bind_double(statement, 4, item.updatedAt.timeIntervalSince1970)
		sqlite3_bind_text(statement, 5, (item.itemType.rawValue as NSString).utf8String, -1, nil)
		bindMetadata(item.metadata, to: statement, column: 6)
		sqlite3_bind_int(statement, 7, item.isEncrypted ? 1 : 0)

		if sqlite3_step(statement) != SQLITE_DONE {
			throw DatabaseError.insertFailed
		}
	}

	func deleteVaultItem(_ itemId: UUID) {
		let query = "DELETE FROM vault_items WHERE id = ?;"

		var statement: OpaquePointer?

		if sqlite3_prepare_v2(db, query, -1, &statement, nil) != SQLITE_OK {
			return
		}

		defer { sqlite3_finalize(statement) }

		let idString = itemId.uuidString
		sqlite3_bind_text(statement, 1, (idString as NSString).utf8String, -1, nil)

		_ = sqlite3_step(statement)
	}

	func fetchAllVaultItems() -> [VaultItem] {
		let query = "SELECT * FROM vault_items ORDER BY createdAt DESC;"

		var statement: OpaquePointer?
		var items: [VaultItem] = []

		if sqlite3_prepare_v2(db, query, -1, &statement, nil) != SQLITE_OK {
			return []
		}

		defer { sqlite3_finalize(statement) }

		while sqlite3_step(statement) == SQLITE_ROW {
			if let item = parseVaultItem(from: statement) {
				items.append(item)
			}
		}

		return items
	}

	// MARK: - Helper Methods

	private func bindMetadata(_ metadata: VaultMetadata?, to statement: OpaquePointer?, column: Int32) {
		guard let metadata,
			let data = try? JSONEncoder().encode(metadata)
		else {
			sqlite3_bind_null(statement, column)
			return
		}
		let base64 = data.base64EncodedString()
		sqlite3_bind_text(statement, column, (base64 as NSString).utf8String, -1, nil)
	}

	/// NULL-safe text column read — a nil column maps to nil instead of
	/// crashing in `String(cString:)`.
	private func columnText(_ statement: OpaquePointer?, _ index: Int32) -> String? {
		guard let cString = sqlite3_column_text(statement, index) else { return nil }
		return String(cString: cString)
	}

	private func parseVaultItem(from statement: OpaquePointer?) -> VaultItem? {
		guard let statement,
			let idString = columnText(statement, 0),
			let content = columnText(statement, 1),
			let id = UUID(uuidString: idString),
			let itemTypeString = columnText(statement, 4),
			let itemType = VaultItemType(rawValue: itemTypeString)
		else { return nil }

		let createdAt = Date(timeIntervalSince1970: sqlite3_column_double(statement, 2))
		let updatedAt = Date(timeIntervalSince1970: sqlite3_column_double(statement, 3))

		// Parse metadata
		var metadata: VaultMetadata?
		if sqlite3_column_type(statement, 5) != SQLITE_NULL,
			let metadataBase64 = columnText(statement, 5),
			let metadataData = Data(base64Encoded: metadataBase64) {
			metadata = try? JSONDecoder().decode(VaultMetadata.self, from: metadataData)
		}

		let isEncrypted = sqlite3_column_int(statement, 6) == 1

		return VaultItem(
			id: id,
			content: content,
			createdAt: createdAt,
			updatedAt: updatedAt,
			itemType: itemType,
			metadata: metadata,
			isEncrypted: isEncrypted
		)
	}
}

// MARK: - Database Errors

enum DatabaseError: LocalizedError {
	case setupFailed(String)
	case insertFailed

	var errorDescription: String? {
		switch self {
		case .setupFailed(let message):
			return "Database setup failed: \(message)"
		case .insertFailed:
			return "Failed to insert item into database."
		}
	}
}
