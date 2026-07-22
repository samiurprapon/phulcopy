//
//  MainView.swift
//  Phulcopy
//
//  Created by Samiur Prapon on 31/5/25.
//

import AppKit
import Foundation
import SwiftUI

struct MainView: View {
    @EnvironmentObject var clipboardManager: ClipboardManager
    @State private var selectedTab = 0
    @State private var showingSettings = false
    @AppStorage("displayClippings") private var displayClippings: Int = 50
    @AppStorage(AppConstants.UserDefaultsKeys.privateMode) private var privateMode: Bool = false
    @AppStorage(AppConstants.UserDefaultsKeys.copiedMessageDuration) private var copiedMessageDuration: Double = AppConstants.Password.defaultCopiedMessageDuration
    @AppStorage(AppConstants.UserDefaultsKeys.closePopoverAfterCopy) private var closePopoverAfterCopy: Bool = false
    @State private var showCopiedMessage: Bool = false

    var body: some View {
        ZStack {
            // Main clipboard view
            if !showingSettings {
                mainClipboardView
            }

            // Settings view
            if showingSettings {
                SettingsView(showingSettings: $showingSettings)
            }

            // Full-screen "Password Copied" confirmation
            if showCopiedMessage {
                copiedOverlay
                    .transition(.opacity)
            }
        }
    }

    private var mainClipboardView: some View {
        VStack(spacing: 0) {
            // Header with app icon and title
            HStack {
                Image("Phulcopy")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    // set background color to dark
                    .background(Color(NSColor.controlBackgroundColor))
                    .frame(width: 24, height: 24)
                    .font(.title2)

                Text("Phulcopy")
                    .font(.headline)
                    .fontWeight(.semibold)

                Spacer()

                // Private Mode quick toggle
                Button {
                    privateMode.toggle()
                } label: {
                    Image(systemName: privateMode ? "eye.slash" : "eye")
                        .font(.title3)
                        .foregroundColor(privateMode ? .orange : .secondary)
                }
                .buttonStyle(.borderless)
                .help(privateMode ? "Private Mode is ON — copies are not being captured" : "Private Mode is OFF")

                // Settings button
                Button(action: {
                    showingSettings = true
                }) {
                    Image(systemName: "gear")
                        .font(.title3)
                }
                .buttonStyle(.borderless)
                .help("Preferences")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color(NSColor.controlBackgroundColor))

            // Tab Picker
            Picker("", selection: $selectedTab) {
                Text("Clipboard").tag(0)
                Text("Generate").tag(1)
                Text("Favorites").tag(2)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            Divider()

            // Content based on selected tab
            switch selectedTab {
            case 0:
                clipboardTab
            case 1:
                passwordGeneratorTab
            case 2:
                favoritesTab
            default:
                EmptyView()
            }

            Divider()

            // Bottom controls
            HStack(spacing: 12) {
                Button("Clear") {
                    clipboardManager.clearClipboard()
                }
                .buttonStyle(.bordered)
                .help("Clear clipboard history (favorites will be preserved)")

                Spacer()

                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.bordered)
                .help("Quit Phulcopy")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color(NSColor.controlBackgroundColor))
        }
    }

    private var clipboardTab: some View {
        ScrollView {
            LazyVStack(spacing: 4) {
                if clipboardManager.clipboardItems.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "clipboard")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text("No clipboard items yet")
                            .font(.headline)
                            .foregroundColor(.secondary)
                        Text("Copy something to get started")
                            .font(.subheadline)
                            .foregroundColor(.primary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(40)
                } else {
                    ForEach(
                        Array(
                            clipboardManager.clipboardItems.prefix(
                                displayClippings
                            ).enumerated()
                        ),
                        id: \.element.id
                    ) { index, item in
                        ClipboardItemRow(
                            item: item,
                            index: index,
                            isActive: clipboardManager.activeItemId == item.id,
                            onCopy: { clipboardManager.copyToClipboard(item) },
                            onToggleFavorite: {
                                clipboardManager.toggleFavorite(item)
                            },
                            onDelete: { clipboardManager.deleteItem(item) }
                        )
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
        }
    }

    private var favoritesTab: some View {
        ScrollView {
            LazyVStack(spacing: 4) {
                if clipboardManager.favoriteItems.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "star")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text("No favorites yet")
                            .font(.headline)
                            .foregroundColor(.secondary)
                        Text("Star items from clipboard to add them here")
                            .font(.subheadline)
                            .foregroundColor(.primary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(40)
                } else {
                    ForEach(
                        Array(clipboardManager.favoriteItems.enumerated()),
                        id: \.element.id
                    ) {
                        index,
                        item in
                        ClipboardItemRow(
                            item: item,
                            index: index,
                            isActive: clipboardManager.activeItemId == item.id,
                            onCopy: { clipboardManager.copyToClipboard(item) },
                            onToggleFavorite: {
                                clipboardManager.toggleFavorite(item)
                            },
                            onDelete: { clipboardManager.deleteItem(item) }
                        )
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
        }
    }

    private var passwordGeneratorTab: some View {
        PasswordGeneratorView(onCopied: handleCopied)
    }

    private var copiedOverlay: some View {
        ZStack {
            Color.black.opacity(0.45)
            VStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 48))
                    .foregroundColor(.green)
                Text("Password Copied")
                    .font(.headline)
                    .foregroundColor(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    private func handleCopied() {
        let duration = copiedMessageDuration
        withAnimation { showCopiedMessage = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [closePopoverAfterCopy] in
            withAnimation { showCopiedMessage = false }
            if closePopoverAfterCopy {
                NotificationCenter.default.post(name: AppConstants.Notifications.dismissPopover, object: nil)
            }
        }
    }
}

//#Preview {
//	MainView()
//		.environmentObject(ClipboardManager())  // inject your shared or mock ClipboardManager
//}
