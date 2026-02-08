//
//  BiometricPromptView.swift
//  Phulcopy
//
//  Biometric authentication UI
//

import SwiftUI

struct BiometricPromptView: View {
	@Binding var isPresented: Bool
	@EnvironmentObject var vaultManager: VaultManager
	@State private var isAuthenticating = false
	@State private var errorMessage: String?

	var body: some View {
		VStack(spacing: 24) {
			// Biometric icon
			Image(systemName: BiometricAuthService.shared.getBiometricIconName())
				.font(.system(size: 60))
				.foregroundColor(.accentColor)

			// Title
			Text("Unlock Vault")
				.font(.title2)
				.fontWeight(.semibold)

			// Description
			Text("Use \(BiometricAuthService.shared.getBiometricName()) to access your secure vault")
				.font(.body)
				.foregroundColor(.secondary)
				.multilineTextAlignment(.center)

			if let error = errorMessage {
				Text(error)
					.font(.caption)
					.foregroundColor(.red)
					.padding(.top, -8)
			}

			// Authenticate button
			Button(action: {
				Task {
					await authenticate()
				}
			}) {
				HStack {
					if isAuthenticating {
						ProgressView()
							.scaleEffect(0.8)
					} else {
						Image(systemName: BiometricAuthService.shared.getBiometricIconName())
							.font(.title3)
						Text("Authenticate")
							.fontWeight(.medium)
					}
				}
				.frame(maxWidth: .infinity)
			}
			.buttonStyle(.borderedProminent)
			.controlSize(.large)
			.disabled(isAuthenticating)

			// Cancel button
			Button("Cancel") {
				isPresented = false
				errorMessage = nil
			}
			.buttonStyle(.bordered)
		}
		.padding(24)
		.frame(width: 350)
	}

	private func authenticate() async {
		isAuthenticating = true
		errorMessage = nil

		do {
			print("Starting vault unlock...")
			try await vaultManager.unlockVault()
			print("Vault unlock successful")
			isPresented = false
		} catch {
			print("Vault unlock failed: \(error)")
			errorMessage = error.localizedDescription
		}

		isAuthenticating = false
	}
}
