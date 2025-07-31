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

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                // Main clipboard view
                mainClipboardView
                    .frame(width: geometry.size.width)
                    .offset(x: showingSettings ? -geometry.size.width : 0)

                // Settings view
                SettingsView(showingSettings: $showingSettings)
                    .frame(width: geometry.size.width)
                    .offset(x: showingSettings ? -geometry.size.width : 0)
            }
            .animation(.smooth(duration: 0.3), value: showingSettings)
        }
        .frame(width: 400, height: 500)
        .clipped()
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

                // Settings button
                Button(action: {
                    withAnimation(.smooth(duration: 0.3)) {
                        showingSettings = true
                    }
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
                Text("Favorites").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            Divider()

            // Content based on selected tab
            if selectedTab == 0 {
                clipboardTab
            } else {
                favoritesTab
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
}

//#Preview {
//	MainView()
//		.environmentObject(ClipboardManager())  // inject your shared or mock ClipboardManager
//}
