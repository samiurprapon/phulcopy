//
//  DatabaseService.swift
//  Phulcopy
//
//  SQLite database operations for vault items using native SQLite3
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
				print("Database setup failed: Unable to access App Support directory")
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
				print("Database setup failed: Unable to open database")
				return
			}

			// Create tables
			try createTables()

//			print("Database initialized at: \(dbPath)")
		} catch {
			print("Database setup failed: \(error)")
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

		// Create vault_settings table
		let createVaultSettingsTable = """
		CREATE TABLE IF NOT EXISTS vault_settings (
			key TEXT PRIMARY KEY,
			value TEXT NOT NULL
		);
		"""

		if sqlite3_exec(db, createVaultSettingsTable, nil, nil, nil) != SQLITE_OK {
			let errmsg = String(cString: sqlite3_errmsg(db))
			throw DatabaseError.setupFailed("Failed to create vault_settings table: \(errmsg)")
		}
	}

	// MARK: - Vault Item Operations

	func insertVaultItem(_ item: VaultItem) async throws {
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

		// Encode metadata
		let metadataString: String?
		if let metadata = item.metadata {
			let metadataData = try JSONEncoder().encode(metadata)
			metadataString = metadataData.base64EncodedString()
		} else {
			metadataString = nil
		}
		if let metadata = metadataString {
			sqlite3_bind_text(statement, 6, (metadata as NSString).utf8String, -1, nil)
		} else {
			sqlite3_bind_null(statement, 6)
		}

		sqlite3_bind_int(statement, 7, item.isEncrypted ? 1 : 0)

		if sqlite3_step(statement) != SQLITE_DONE {
			throw DatabaseError.insertFailed
		}
	}

	func updateVaultItem(_ item: VaultItem) async throws {
		let query = """
		UPDATE vault_items
		SET content = ?, updatedAt = ?, itemType = ?, metadata = ?, isEncrypted = ?
		WHERE id = ?;
		"""

		var statement: OpaquePointer?

		if sqlite3_prepare_v2(db, query, -1, &statement, nil) != SQLITE_OK {
			throw DatabaseError.updateFailed
		}

		defer { sqlite3_finalize(statement) }

		// Bind parameters
		sqlite3_bind_text(statement, 1, (item.content as NSString).utf8String, -1, nil)
		sqlite3_bind_double(statement, 2, item.updatedAt.timeIntervalSince1970)
		sqlite3_bind_text(statement, 3, (item.itemType.rawValue as NSString).utf8String, -1, nil)

		// Encode metadata
		let metadataString: String?
		if let metadata = item.metadata {
			let metadataData = try JSONEncoder().encode(metadata)
			metadataString = metadataData.base64EncodedString()
		} else {
			metadataString = nil
		}
		if let metadata = metadataString {
			sqlite3_bind_text(statement, 4, (metadata as NSString).utf8String, -1, nil)
		} else {
			sqlite3_bind_null(statement, 4)
		}

		sqlite3_bind_int(statement, 5, item.isEncrypted ? 1 : 0)
		let idString = item.id.uuidString
		sqlite3_bind_text(statement, 6, (idString as NSString).utf8String, -1, nil)

		if sqlite3_step(statement) != SQLITE_DONE {
			throw DatabaseError.updateFailed
		}
	}

	func deleteVaultItem(_ itemId: UUID) async throws {
		let query = "DELETE FROM vault_items WHERE id = ?;"

		var statement: OpaquePointer?

		if sqlite3_prepare_v2(db, query, -1, &statement, nil) != SQLITE_OK {
			throw DatabaseError.deleteFailed
		}

		defer { sqlite3_finalize(statement) }

		let idString = itemId.uuidString
		sqlite3_bind_text(statement, 1, (idString as NSString).utf8String, -1, nil)

		if sqlite3_step(statement) != SQLITE_DONE {
			throw DatabaseError.deleteFailed
		}
	}

	func deleteAllVaultItems() async throws {
		let query = "DELETE FROM vault_items;"

		if sqlite3_exec(db, query, nil, nil, nil) != SQLITE_OK {
			throw DatabaseError.deleteFailed
		}
	}

	func fetchAllVaultItems() async -> [VaultItem] {
		let query = "SELECT * FROM vault_items ORDER BY createdAt DESC;"

		var statement: OpaquePointer?
		var items: [VaultItem] = []

		print("Fetching vault items from database...")

		if sqlite3_prepare_v2(db, query, -1, &statement, nil) != SQLITE_OK {
			print("Failed to fetch vault items")
			return []
		}

		defer { sqlite3_finalize(statement) }

		var rowCount = 0
		while sqlite3_step(statement) == SQLITE_ROW {
			rowCount += 1
			if let item = parseVaultItem(from: statement) {
				items.append(item)
			} else {
				print("Failed to parse vault item at row \(rowCount)")
			}
		}

		print("Fetched \(rowCount) rows, parsed \(items.count) vault items")
		return items
	}

	func fetchVaultItem(byId itemId: UUID) async throws -> VaultItem? {
		let query = "SELECT * FROM vault_items WHERE id = ?;"

		var statement: OpaquePointer?

		if sqlite3_prepare_v2(db, query, -1, &statement, nil) != SQLITE_OK {
			throw DatabaseError.fetchFailed
		}

		defer { sqlite3_finalize(statement) }

		let idString = itemId.uuidString
		sqlite3_bind_text(statement, 1, (idString as NSString).utf8String, -1, nil)

		if sqlite3_step(statement) == SQLITE_ROW {
			return parseVaultItem(from: statement)
		}

		return nil
	}

	// MARK: - Settings Operations

	func setSetting(key: String, value: String) async throws {
		let query = "INSERT OR REPLACE INTO vault_settings (key, value) VALUES (?, ?);"

		var statement: OpaquePointer?

		if sqlite3_prepare_v2(db, query, -1, &statement, nil) != SQLITE_OK {
			throw DatabaseError.connectionFailed
		}

		defer { sqlite3_finalize(statement) }

		sqlite3_bind_text(statement, 1, (key as NSString).utf8String, -1, nil)
		sqlite3_bind_text(statement, 2, (value as NSString).utf8String, -1, nil)

		if sqlite3_step(statement) != SQLITE_DONE {
			throw DatabaseError.connectionFailed
		}
	}

	func getSetting(key: String) async throws -> String? {
		let query = "SELECT value FROM vault_settings WHERE key = ?;"

		var statement: OpaquePointer?

		if sqlite3_prepare_v2(db, query, -1, &statement, nil) != SQLITE_OK {
			throw DatabaseError.connectionFailed
		}

		defer { sqlite3_finalize(statement) }

		sqlite3_bind_text(statement, 1, (key as NSString).utf8String, -1, nil)

		if sqlite3_step(statement) == SQLITE_ROW {
			let value = String(cString: sqlite3_column_text(statement, 0))
			return value
		}

		return nil
	}

	// MARK: - Helper Methods

	private func parseVaultItem(from statement: OpaquePointer?) -> VaultItem? {
		guard let statement = statement else { return nil }

		let idString = String(cString: sqlite3_column_text(statement, 0))
		let content = String(cString: sqlite3_column_text(statement, 1))
		let createdAtInterval = sqlite3_column_double(statement, 2)
		let updatedAtInterval = sqlite3_column_double(statement, 3)
		let itemTypeString = String(cString: sqlite3_column_text(statement, 4))

		print("Parsing item: id=\(idString), type=\(itemTypeString)")

		guard let id = UUID(uuidString: idString) else {
			print("Failed to parse UUID from: \(idString)")
			return nil
		}

		guard let itemType = VaultItemType(rawValue: itemTypeString) else {
			print("Failed to parse VaultItemType from: \(itemTypeString)")
			return nil
		}

		let createdAt = Date(timeIntervalSince1970: createdAtInterval)
		let updatedAt = Date(timeIntervalSince1970: updatedAtInterval)

		// Parse metadata
		var metadata: VaultMetadata?
		if sqlite3_column_type(statement, 5) != SQLITE_NULL {
			let metadataBase64 = String(cString: sqlite3_column_text(statement, 5))
			if let metadataData = Data(base64Encoded: metadataBase64) {
				metadata = try? JSONDecoder().decode(VaultMetadata.self, from: metadataData)
			}
		}

		let isEncrypted = sqlite3_column_int(statement, 6) == 1

		let vaultItem = VaultItem(
			id: id,
			content: content,
			createdAt: createdAt,
			itemType: itemType,
			metadata: metadata,
			isEncrypted: isEncrypted
		)

		// Update the updatedAt separately since it's a var
		var mutableItem = vaultItem
		mutableItem.updatedAt = updatedAt

		print("Successfully parsed vault item")
		return mutableItem
	}
}

// MARK: - Database Errors

enum DatabaseError: LocalizedError {
	case connectionFailed
	case setupFailed(String)
	case insertFailed
	case updateFailed
	case deleteFailed
	case fetchFailed

	var errorDescription: String? {
		switch self {
		case .connectionFailed:
			return "Failed to connect to database."
		case .setupFailed(let message):
			return "Database setup failed: \(message)"
		case .insertFailed:
			return "Failed to insert item into database."
		case .updateFailed:
			return "Failed to update item in database."
		case .deleteFailed:
			return "Failed to delete item from database."
		case .fetchFailed:
			return "Failed to fetch items from database."
		}
	}
}
