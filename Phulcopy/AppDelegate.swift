//
//  AppDelegate.swift
//  Phulcopy
//
//  Created by Samiur Prapon on 31/5/25.
//
import SwiftUI

private extension NSImage {
    func imageWithVerticalOffset(_ offset: CGFloat) -> NSImage {
        let newImage = NSImage(size: self.size)
        newImage.lockFocus()
        let drawRect = NSRect(x: 0, y: offset, width: self.size.width, height: self.size.height)
        self.draw(in: drawRect)
        newImage.unlockFocus()
        return newImage
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem?
    var popover: NSPopover?
    var clipboardManager = ClipboardManager()
    var updateService = UpdateService()
    var vaultManager = VaultManager()
    var hostingController: NSHostingController<AnyView>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenuBar()
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let statusButton = statusItem?.button {
            if let appIcon = NSImage(named: "Phulcopy") {
                appIcon.size = NSSize(width: AppConstants.UI.menuBarIconSize, height: AppConstants.UI.menuBarIconSize)

                // Create a new image with vertical offset if needed
                let adjustedIcon = appIcon.imageWithVerticalOffset(AppConstants.UI.menuBarIconVerticalOffset)

                statusButton.image = adjustedIcon
                statusButton.image?.isTemplate = false
            } else if let defaultIcon = NSApplication.shared.applicationIconImage.copy() as? NSImage {
                defaultIcon.size = NSSize(width: AppConstants.UI.menuBarIconSize, height: AppConstants.UI.menuBarIconSize)
                statusButton.image = defaultIcon
                statusButton.image?.isTemplate = false
            }

            statusButton.action = #selector(togglePopover)
            statusButton.target = self
        }

        setupPopover()
    }

    private func setupPopover() {
        popover = NSPopover()
        popover?.contentSize = AppConstants.UI.popoverSize
        popover?.behavior = .transient
        popover?.animates = false
    }

    private func getHostingController() -> NSHostingController<AnyView> {
        if let existing = hostingController {
            return existing
        }

        let mainView = AnyView(
            MainView()
                .environmentObject(clipboardManager)
                .environmentObject(updateService)
                .environmentObject(vaultManager)
                .frame(width: AppConstants.UI.popoverSize.width, height: AppConstants.UI.popoverSize.height)
        )
        let controller = NSHostingController(rootView: mainView)
        controller.view.frame = NSRect(x: 0, y: 0, width: AppConstants.UI.popoverSize.width, height: AppConstants.UI.popoverSize.height)
        hostingController = controller
        return controller
    }

    @objc func togglePopover() {
        guard let popover = popover else { return }

        if popover.isShown {
            popover.performClose(nil)
        } else {
            if let statusButton = statusItem?.button {
                // Defer to next run loop to avoid layout recursion
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    popover.contentViewController = self.getHostingController()
                    popover.show(relativeTo: statusButton.bounds, of: statusButton, preferredEdge: .minY)
                }
            }
        }
    }
}
