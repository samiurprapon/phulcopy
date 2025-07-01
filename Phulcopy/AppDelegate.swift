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
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenuBar()
    }
    
private func setupMenuBar() {
    statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    
    if let statusButton = statusItem?.button {
        if let appIcon = NSImage(named: "Phulcopy") {
            appIcon.size = NSSize(width: 18, height: 18)
            
            // Create a new image with vertical offset if needed
            let adjustedIcon = appIcon.imageWithVerticalOffset(-1)
            
            statusButton.image = adjustedIcon
            statusButton.image?.isTemplate = false
        } else if let defaultIcon = NSApplication.shared.applicationIconImage.copy() as? NSImage {
            defaultIcon.size = NSSize(width: 18, height: 18)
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
        popover?.contentSize = NSSize(width: 400, height: 500)
        popover?.behavior = .transient
        popover?.contentViewController = NSHostingController(rootView: MainView().environmentObject(clipboardManager))
    }
    
    @objc func togglePopover() {
        if let popover = popover {
            if popover.isShown {
                popover.performClose(nil)
            } else {
                if let statusButton = statusItem?.button {
                    popover.show(relativeTo: statusButton.bounds, of: statusButton, preferredEdge: .minY)
                }
            }
        }
    }
}
