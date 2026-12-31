//
//  AppStatusItem.swift
//  Tamio (macOS)
//
//  Persistent menu bar icon so Tamio can stay running in the background
//  without a Dock icon when all windows are closed, and be reopened or quit
//  at any time.
//

import AppKit
import TamioDesign
import TamioModule

@MainActor
final class AppStatusItem: NSObject, NSMenuDelegate {
    static let shared = AppStatusItem()

    private var statusItem: NSStatusItem?
    private let menu = NSMenu()

    var isInstalled: Bool { statusItem != nil }

    override private init() {
        super.init()
        menu.delegate = self
    }

    func start() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let symbol = NSImage(systemSymbolName: "folder", accessibilityDescription: "Tamio")
                ?? NSImage(systemSymbolName: "externaldrive", accessibilityDescription: "Tamio")
            let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
            let image = symbol?.withSymbolConfiguration(config)
            image?.isTemplate = true
            button.image = image
            button.toolTip = "Tamio"
        }
        item.menu = menu
        statusItem = item
    }

    func stop() {
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
        statusItem = nil
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        menu.addItem(RXMenuItem(title: String(localized: "Open Tamio")) {
            MainWindow.show()
        })

        let machines = TamioStore.shared.machineGroup.machines.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        if !machines.isEmpty {
            menu.addItem(.separator())
            let serversItem = NSMenuItem(title: String(localized: "Servers"), action: nil, keyEquivalent: "")
            let serversMenu = NSMenu(title: String(localized: "Servers"))
            for machine in machines {
                let id = machine.id
                let label = machine.countryFlag.map { "\($0) \(machine.name)" } ?? machine.name
                serversMenu.addItem(RXMenuItem(title: label) {
                    MainWindow.show()
                    AppRouter.shared.openFileTransfer(machine: id)
                })
            }
            serversItem.submenu = serversMenu
            menu.addItem(serversItem)
        }

        menu.addItem(.separator())
        menu.addItem(RXMenuItem(title: String(localized: "Settings…"), keyEquivalent: ",", modifiers: .command) {
            MainWindow.show()
            AppRouter.shared.openSettings()
        })

        menu.addItem(.separator())
        menu.addItem(RXMenuItem(title: String(localized: "Quit Tamio"), keyEquivalent: "q", modifiers: .command) {
            NSApp.activate(ignoringOtherApps: true)
            NSApp.terminate(nil)
        })
    }
}
