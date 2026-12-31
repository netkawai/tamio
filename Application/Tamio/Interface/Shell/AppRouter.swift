//
//  AppRouter.swift
//  Tamio (macOS)
//
//  The main window's navigation state and the actions that open sessions.
//

import Combine
import Foundation
import MachineStatusView
import TamioModule

enum Route: Hashable {
    case home
    case servers
    case identities
    case snippets
    case portForward
    case settings
    case monitor(UUID)
    case transfer(UUID)
}

/// Which Settings section is shown. The app holds one so any page can open
/// Settings at a section.
@MainActor
final class SettingsNavigation: ObservableObject {
    @Published var selection: String

    init(_ selection: String) {
        self.selection = selection
    }

    func go(_ id: String) {
        guard id != selection else { return }
        selection = id
    }
}

/// The router and everything it publishes are main-thread state, like the
/// interface it drives.
@MainActor
final class AppRouter: ObservableObject {
    static let shared = AppRouter()

    @Published var route: Route = .home {
        didSet {
            if !route.isSession {
                lastPlace = route
            } else if let owner = owner(of: route) {
                lastRoute[owner] = route
            }
        }
    }
    /// The page each server showed last, so its sidebar row returns to the same tool.
    private var lastRoute: [SessionOwner: Route] = [:]
    /// The last page that is not a session; closing a session returns here.
    private(set) var lastPlace: Route = .home
    /// The sidebar is shown. Changed through `toggleSidebar()`, which moves
    /// the content over it.
    @Published private(set) var sidebarOpen = true

    /// Shows or hides the sidebar: the content's leading edge slides across
    /// to fill the window, or back to show the sidebar where it stands.
    func toggleSidebar() {
        SidebarSlide.shared.begin()
        sidebarOpen.toggle()
    }
    /// The server editor panel at the trailing edge of the window: a new
    /// server, or one being edited. Nil when the panel is closed.
    @Published var serverEditor: ServerEditorTarget?
    /// Opens the panel for a new server from anywhere (menu, Home, Servers).
    var presentNewServer: Bool {
        get { serverEditor == .new }
        set { serverEditor = newValue ? .new : nil }
    }
    /// Settings section to show when Settings opens.
    /// Settings follows this itself, so a change of section does not go
    /// through every view that watches the router.
    let settingsNavigation = SettingsNavigation(SettingsCategory.general)
    var settingsSelection: String {
        get { settingsNavigation.selection }
        set { settingsNavigation.go(newValue) }
    }

    private var cancellables = Set<AnyCancellable>()

    private init() {
        // When a session closes, leave its page.
        leaveWhenSessionEnds(MonitorCenter.shared.$sessions) {
            if case let .monitor(id) = $0 { return id }
            return nil
        }
        leaveWhenSessionEnds(FileTransferManager.shared.$transfers) {
            if case let .transfer(id) = $0 { return id }
            return nil
        }
    }

    /// Returns to the last non-session place once the open session page's id
    /// leaves the published list, meaning its session has closed.
    private func leaveWhenSessionEnds<Element: Identifiable>(
        _ publisher: Published<[Element]>.Publisher,
        id routeID: @escaping (Route) -> UUID?
    ) where Element.ID == UUID {
        publisher
            .sink { [weak self] sessions in
                guard let self, let id = routeID(self.route) else { return }
                if !sessions.contains(where: { $0.id == id }) { self.route = self.lastPlace }
            }
            .store(in: &cancellables)
    }

    // MARK: - Session actions

    func openMonitor(machine: RDMachine.ID) {
        do {
            let session = try MonitorCenter.shared.begin(for: machine)
            route = .monitor(session.id)
        } catch {
            Dialogs.presentError(with: error.localizedDescription)
        }
    }

    func openFileTransfer(machine: RDMachine.ID) {
        let manager = FileTransferManager.shared
        if let existing = manager.transfers.first(where: { $0.machine.id == machine }) {
            route = .transfer(existing.id)
            return
        }
        manager.begin(for: machine)
        // Like Monitor, Files opens its page right away and connects in place.
        if let started = manager.transfers.last(where: { $0.machine.id == machine }) {
            route = .transfer(started.id)
        }
    }

    @MainActor
    func showInMenuBar(machine: RDMachine.ID) {
        MenubarTool.shared.createRuncat(for: machine)
    }

    // MARK: - Sessions by server

    /// Who a session page belongs to.
    func owner(of route: Route) -> SessionOwner? {
        switch route {
        case let .transfer(id):
            return FileTransferManager.shared.transfers.first { $0.id == id }.map { .server($0.machine.id) }
        case let .monitor(id):
            return MonitorCenter.shared.session(withID: id).map { .server($0.machine.id) }
        default:
            return nil
        }
    }

    /// Every open session page: files and monitors.
    var sessionRoutes: [Route] {
        FileTransferManager.shared.transfers.map { .transfer($0.id) }
            + MonitorCenter.shared.sessions.map { .monitor($0.id) }
    }

    /// Servers with something open, in the order their first session opened.
    var openOwners: [SessionOwner] {
        var seen = Set<SessionOwner>()
        return sessionRoutes.compactMap(owner(of:)).filter { seen.insert($0).inserted }
    }

    func routes(of owner: SessionOwner) -> [Route] {
        sessionRoutes.filter { self.owner(of: $0) == owner }
    }

    /// Shows a server's sessions: the tool it showed last, else the first open one.
    func show(_ owner: SessionOwner) {
        let open = routes(of: owner)
        if let last = lastRoute[owner], open.contains(last) {
            route = last
        } else if let first = open.first {
            route = first
        }
    }

    /// Closes every session of a server.
    @MainActor
    func closeAll(_ owner: SessionOwner) {
        for route in routes(of: owner) {
            switch route {
            case let .transfer(id):
                FileTransferManager.shared.end(for: id)
            case let .monitor(id):
                MonitorCenter.shared.end(id)
            default:
                break
            }
        }
    }

    func openSettings(_ category: String = SettingsCategory.general) {
        settingsSelection = category
        route = .settings
    }
}

enum ServerEditorTarget: Hashable {
    case new
    case edit(RDMachine.ID)

    var machine: RDMachine.ID? {
        if case let .edit(id) = self { return id }
        return nil
    }
}

/// What owns a group of session pages: a saved server.
enum SessionOwner: Hashable {
    case server(RDMachine.ID)
}

extension Route {
    var isSession: Bool {
        switch self {
        case .monitor, .transfer: return true
        default: return false
        }
    }
}

enum SettingsCategory {
    static let general = "general"
    static let about = "about"
}
