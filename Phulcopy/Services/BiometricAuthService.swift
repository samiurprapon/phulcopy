//
//  BiometricAuthService.swift
//  Phulcopy
//
//  Touch ID/Face ID authentication service using LocalAuthentication framework
//

import LocalAuthentication
import Foundation

class BiometricAuthService {
	static let shared = BiometricAuthService()

	private init() {}

	// MARK: - Public Methods

	/// Check if biometric authentication is available
	func isBiometricAvailable() -> Bool {
		return LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
	}

	/// Get localized biometric name
	func getBiometricName() -> String {
		let context = LAContext()

		guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else {
			return "Biometric Authentication"
		}

		// Check biometry type - on macOS this is typically touchID
		if #available(macOS 10.15.1, *) {
			switch context.biometryType {
			case .touchID:
				return "Touch ID"
			case .faceID:
				return "Face ID"
			default:
				return "Biometric Authentication"
			}
		}

		return "Touch ID"  // Default for older macOS
	}

	/// Get biometric icon name
	func getBiometricIconName() -> String {
		let context = LAContext()

		guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else {
			return "lock.shield"
		}

		if #available(macOS 10.15.1, *) {
			switch context.biometryType {
			case .touchID:
				return "touchid"
			case .faceID:
				return "face.id"
			default:
				return "lock.shield"
			}
		}

		return "touchid"  // Default for older macOS
	}

	/// Authenticate user with biometrics
	func authenticate(reason: String? = nil) async throws {
		let localizedReason = reason ?? "Authenticate to access your secure vault"

		print("Starting biometric authentication...")

		// Ensure we're on main thread for LAContext
		try await withCheckedThrowingContinuation { continuation in
			DispatchQueue.main.async {
				let context = LAContext()
				context.localizedCancelTitle = "Cancel"
				context.localizedFallbackTitle = "Use Passcode"

				print("Evaluating biometric policy...")
				context.evaluatePolicy(
					.deviceOwnerAuthenticationWithBiometrics,
					localizedReason: localizedReason
				) { success, error in
					print("Biometric result: success=\(success), error=\(error?.localizedDescription ?? "none")")
					if success {
						continuation.resume()
					} else {
						let errorDescription = error?.localizedDescription ?? "Authentication failed"
						continuation.resume(throwing: BiometricError.authenticationFailed(errorDescription))
					}
				}
			}
		}

		print("Biometric authentication completed successfully")
	}

	/// Authenticate with fallback to device passcode
	func authenticateWithFallback(reason: String? = nil) async throws {
		let localizedReason = reason ?? "Authenticate to access your secure vault"

		try await withCheckedThrowingContinuation { continuation in
			DispatchQueue.main.async {
				let context = LAContext()
				context.localizedCancelTitle = "Cancel"

				context.evaluatePolicy(
					.deviceOwnerAuthentication,
					localizedReason: localizedReason
				) { success, error in
					if success {
						continuation.resume()
					} else {
						let errorDescription = error?.localizedDescription ?? "Authentication failed"
						continuation.resume(throwing: BiometricError.authenticationFailed(errorDescription))
					}
				}
			}
		}
	}
}

// MARK: - Biometric Errors

enum BiometricError: LocalizedError {
	case notAvailable
	case notEnrolled
	case authenticationFailed(String)
	case userCancel
	case systemCancel
	case userFallback
	case biometryLockout

	var errorDescription: String? {
		switch self {
		case .notAvailable:
			return "Biometric authentication is not available on this device."
		case .notEnrolled:
			return "No biometric identity enrolled. Please set up Touch ID in System Settings."
		case .authenticationFailed(let message):
			return "Authentication failed: \(message)"
		case .userCancel:
			return "Authentication was cancelled."
		case .systemCancel:
			return "Authentication was cancelled by the system."
		case .userFallback:
			return "User chose to use fallback authentication."
		case .biometryLockout:
			return "Too many failed attempts. Biometric authentication is locked. Please use your passcode."
		}
	}

	init?(from laError: LAError) {
		switch laError.code {
		case .biometryNotAvailable:
			self = .notAvailable
		case .biometryNotEnrolled:
			self = .notEnrolled
		case .authenticationFailed:
			self = .authenticationFailed("Authentication failed.")
		case .userCancel:
			self = .userCancel
		case .systemCancel:
			self = .systemCancel
		case .userFallback:
			self = .userFallback
		case .biometryLockout:
			self = .biometryLockout
		default:
			return nil
		}
	}
}
