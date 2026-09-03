//
//  BiometricAuthService.swift
//  Phulcopy
//
//  Touch ID authentication service using LocalAuthentication
//

import LocalAuthentication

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

		switch context.biometryType {
		case .touchID:
			return "Touch ID"
		case .faceID:
			return "Face ID"
		default:
			return "Biometric Authentication"
		}
	}

	/// Get biometric icon name
	func getBiometricIconName() -> String {
		let context = LAContext()

		guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else {
			return "lock.shield"
		}

		switch context.biometryType {
		case .touchID:
			return "touchid"
		case .faceID:
			return "face.id"
		default:
			return "lock.shield"
		}
	}

	/// Presents the system authentication dialog. Uses `.deviceOwnerAuthentication`
	/// so the device password is offered as fallback when Touch ID is unavailable,
	/// unenrolled, or locked out.
	func authenticate(reason: String? = nil) async throws {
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
						continuation.resume(throwing: BiometricError.authenticationFailed(
							error?.localizedDescription ?? "Authentication failed"
						))
					}
				}
			}
		}
	}
}

// MARK: - Biometric Errors

enum BiometricError: LocalizedError {
	case authenticationFailed(String)

	var errorDescription: String? {
		switch self {
		case .authenticationFailed(let message):
			return "Authentication failed: \(message)"
		}
	}
}
