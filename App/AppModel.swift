import AppKit
import Foundation
import Observation
import RouteLensCore
import RouteLensPresentation
import SwiftUI

@MainActor
@Observable
final class AppModel {
    var surface: Surface = .routesV4 {
        didSet {
            guard oldValue != surface else { return }
            filterScope = surface.normalizedFilterScope(filterScope)
            applyEngineOptions()
            recomputeRows()
        }
    }

    var cadence: Cadence = .oneSecond {
        didSet {
            guard oldValue != cadence else { return }
            applyEngineOptions()
        }
    }

    var filterText = "" {
        didSet {
            guard oldValue != filterText else { return }
            recomputeRows()
        }
    }

    var filterScope: FilterScope = .all {
        didSet {
            guard oldValue != filterScope else { return }
            recomputeRows()
        }
    }

    var columnVisibility: NavigationSplitViewVisibility = .all
    var isInspectorPresented = true

    var selection: SurfaceSelection?

    private(set) var snapshot: TelemetrySnapshot = .empty
    private(set) var events: [RouteEvent] = []
    private(set) var localIssues: [CaptureIssue] = []
    private(set) var isRunning = false
    private(set) var content: SurfaceContent = .routes(RouteSurface(family: .v4), [])

    private(set) var filterFocusRequest = 0

    @ObservationIgnored private let engine = TelemetryEngine()
    @ObservationIgnored private let eventMonitor = RouteEventMonitor()
    @ObservationIgnored private var eventFlushTask: Task<Void, Never>?
    private var sortState: [Surface: TableSort] = [:]
    @ObservationIgnored private var lastActiveCadence: Cadence = .oneSecond
    @ObservationIgnored private var menuBarController: MenuBarController?

    private static let eventCapacity = 2_000

    init() {
        for surface in Surface.allCases {
            sortState[surface] = surface.defaultSort
        }
    }

    // MARK: - Lifecycle

    func installMenuBarIfNeeded() {
        guard menuBarController == nil else { return }
        menuBarController = MenuBarController(model: self)
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true

        eventMonitor.setHandler { [weak self] event in
            Task { @MainActor [weak self] in
                self?.append(event)
            }
        }
        eventMonitor.setErrorHandler { [weak self] error in
            Task { @MainActor [weak self] in
                self?.recordLocalIssue(
                    source: .events,
                    message: error.errorDescription ?? "Route event stream failed"
                )
            }
        }
        do {
            try eventMonitor.start()
        } catch {
            recordLocalIssue(
                source: .events,
                message: (error as? RouteLensError)?.errorDescription ?? error.localizedDescription
            )
        }

        let options = engineOptions()
        let engine = self.engine
        Task { [weak self] in
            await engine.start { [weak self] snapshot in
                self?.apply(snapshot)
            }
            await engine.update(options: options)
        }
    }

    func stop() {
        eventMonitor.stop()
        eventFlushTask?.cancel()
        eventFlushTask = nil
        let engine = self.engine
        Task { await engine.stop() }
        isRunning = false
    }

    // MARK: - Live state

    private func apply(_ snapshot: TelemetrySnapshot) {
        self.snapshot = snapshot
        pruneSelection()
        recomputeRows()
    }

    private func pruneSelection() {
        guard let selection else { return }
        switch selection {
        case .route(let id):
            if snapshot.routes.contains(where: { $0.id == id }) { return }
            let candidates = snapshot.routes.filter { $0.hasStableIdentity(id) }
            if candidates.count == 1 {
                self.selection = .route(candidates[0].id)
            } else {
                self.selection = nil
            }
        case .interface(let id):
            if !snapshot.interfaces.contains(where: { $0.id == id }) {
                self.selection = nil
            }
        case .neighbor(let id):
            if !snapshot.neighbors.contains(where: { $0.id == id }) {
                self.selection = nil
            }
        case .socket(let id):
            if !snapshot.sockets.sockets.contains(where: { $0.id == id }) {
                self.selection = nil
            }
        case .event(let id):
            if !events.contains(where: { $0.id == id }) {
                self.selection = nil
            }
        }
    }

    private func append(_ event: RouteEvent) {
        // Main-actor tasks can run out of creation order; the event sequence
        // keeps the table ordered even when a batch arrives out of order.
        let index = events.firstIndex { $0.id.sequence < event.id.sequence } ?? events.endIndex
        events.insert(event, at: index)
        if events.count > Self.eventCapacity {
            events.removeLast(events.count - Self.eventCapacity)
        }
        scheduleEventFlush()
    }

    private func scheduleEventFlush() {
        guard surface == .events else { return }
        guard eventFlushTask == nil else { return }
        // Coalesce kernel-event bursts so one route flap does not sort the
        // entire event table per message. Events still update immediately for
        // the sidebar count and inspector.
        eventFlushTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(80))
            } catch {
                return
            }
            guard let self else { return }
            self.eventFlushTask = nil
            self.recomputeRows()
        }
    }

    func clearEvents() {
        eventFlushTask?.cancel()
        eventFlushTask = nil
        events.removeAll(keepingCapacity: true)
        if surface == .events {
            recomputeRows()
        }
        if case .event = selection {
            selection = nil
        }
    }

    func refreshNow() {
        let engine = self.engine
        Task { await engine.refreshNow() }
    }

    // MARK: - Controls

    func togglePause() {
        if cadence == .paused {
            cadence = lastActiveCadence
        } else {
            lastActiveCadence = cadence
            cadence = .paused
        }
    }

    func setCadence(_ value: Cadence) {
        if value == .paused {
            lastActiveCadence = cadence
        } else {
            lastActiveCadence = value
        }
        cadence = value
    }

    var isPaused: Bool { cadence == .paused }

    var canCopyRow: Bool { isEditingText || hasSelection }

    func focusFilter() {
        filterFocusRequest &+= 1
    }

    func toggleInspector() {
        isInspectorPresented.toggle()
    }

    private func applyEngineOptions() {
        let options = engineOptions()
        let engine = self.engine
        Task {
            await engine.update(options: options)
        }
    }

    private func engineOptions() -> TelemetryOptions {
        TelemetryOptions(
            tickInterval: cadence.interval,
            scanSocketsEveryTick: surface == .sockets,
            socketScanEveryNTicks: 5,
            isPaused: cadence == .paused
        )
    }

    private func recordLocalIssue(source: CaptureIssue.Source, message: String) {
        if !localIssues.contains(where: { $0.source == source && $0.message == message }) {
            localIssues.append(CaptureIssue(source: source, message: message))
        }
    }

    // MARK: - Rows

    private func recomputeRows() {
        content = SurfaceContent.make(
            surface: surface,
            snapshot: snapshot,
            events: events,
            query: filterQuery,
            sort: { self.sort(for: $0) }
        )
        if let selection, !content.contains(selection) {
            self.selection = nil
        }
    }

    func sort(for surface: Surface) -> TableSort {
        sortState[surface] ?? surface.defaultSort
    }

    func sortBinding(for surface: Surface) -> Binding<TableSort?> {
        Binding(
            get: { [weak self] in self?.sort(for: surface) },
            set: { [weak self] value in self?.setSort(value, for: surface) }
        )
    }

    func setSort(_ value: TableSort?, for surface: Surface) {
        sortState[surface] = value ?? surface.defaultSort
        guard surface == self.surface else { return }
        recomputeRows()
    }

    // MARK: - Counts and status

    func count(for surface: Surface) -> Int {
        surface.count(in: snapshot, events: events)
    }

    var issues: [CaptureIssue] { snapshot.issues + localIssues }

    var socketRestrictionText: String? {
        let stats = snapshot.sockets.stats
        guard stats.processesDenied > 0 else { return nil }
        return "\(stats.processesDenied) processes not readable; only your user's sockets are shown"
    }

    var statusLine: String {
        guard isRunning else { return "Starting kernel capture…" }
        let prefix = isPaused ? "Paused" : "Live"
        let updated = snapshot.capturedAt > .distantPast ? Format.timestamp(snapshot.capturedAt) : "waiting"
        return "\(prefix) · \(updated) · \(Format.count(snapshot.routes.count)) routes · \(Format.count(snapshot.sockets.sockets.count)) sockets · \(Format.duration(snapshot.captureDuration))"
    }

    var socketStatsLine: String {
        let stats = snapshot.sockets.stats
        guard stats.processesTotal > 0 else { return "" }
        let restricted = stats.processesDenied > 0 ? " · \(stats.processesDenied) restricted" : ""
        return "Socket scan \(Format.duration(stats.duration)) · \(Format.count(stats.processesReadable))/\(Format.count(stats.processesTotal)) processes\(restricted)"
    }

    var restrictedProcessSample: String? {
        let stats = snapshot.sockets.stats
        guard stats.processesDenied > 0, !snapshot.sockets.restrictedProcesses.isEmpty else { return nil }
        let sample = snapshot.sockets.restrictedProcesses.prefix(6).map { process in
            if let name = process.name, !name.isEmpty {
                return "pid \(process.pid) \(name)"
            }
            return "pid \(process.pid)"
        }.joined(separator: ", ")
        return "\(stats.processesDenied) processes are not readable: \(sample). Only processes owned by the current user are shown."
    }

    var restrictedProcessTooltip: String {
        snapshot.sockets.restrictedProcesses.map { process in
            if let name = process.name, !name.isEmpty {
                return "\(process.pid) \(name)"
            }
            return "\(process.pid)"
        }.joined(separator: "\n")
    }

    var sidebarProcessLine: String {
        let stats = snapshot.sockets.stats
        guard stats.processesTotal > 0 else { return "" }
        let restricted = stats.processesDenied > 0 ? " · \(stats.processesDenied) restricted" : ""
        return "\(Format.count(stats.processesReadable))/\(Format.count(stats.processesTotal)) procs · \(Format.duration(stats.duration))\(restricted)"
    }

    var menuBarRates: String {
        guard let interface = snapshot.activeInterface else { return "No interface" }
        return "↓ \(Format.rate(interface.rates.receiveBytesPerSecond))  ↑ \(Format.rate(interface.rates.transmitBytesPerSecond))"
    }

    var menuBarInterfaceName: String {
        snapshot.activeInterface?.name ?? "offline"
    }

    var defaultRouteHealth: TelemetrySnapshot.DefaultRouteHealth {
        snapshot.defaultRouteHealth
    }

    var filterPlaceholder: String {
        surface.filterPlaceholder
    }

    var filterQuery: SurfaceQuery {
        SurfaceQuery(text: filterText, scope: filterScope)
    }

    var availableFilterScopes: [FilterScope] {
        FilterScope.allCases.filter { surface.supportedFilterScopes.contains($0) }
    }

    var copyActions: [TableContextAction] {
        content.copyActions
    }

    // MARK: - Selection

    var selectedRow: SelectedRow? {
        guard let selection else { return nil }
        return content.selectedRow(for: selection)
    }

    var hasSelection: Bool {
        selectedRow != nil
    }

    var selectionSummary: String {
        selectedRow?.summary ?? surface.emptySelectionText
    }

    func selectionBinding<ID: Hashable>(
        get: @escaping (SurfaceSelection) -> ID?,
        set: @escaping (ID) -> SurfaceSelection
    ) -> Binding<ID?> {
        Binding(
            get: { [weak self] in self?.selection.flatMap(get) },
            set: { [weak self] value in self?.selection = value.map(set) }
        )
    }

    // MARK: - Copy

    private var isEditingText: Bool {
        // The window's field editor is an NSTextView even when the focused
        // control is a SwiftUI TextField.
        NSApp.keyWindow?.firstResponder is NSTextView
    }

    func copy(_ action: TableContextAction) {
        guard let selectedRow else { return }
        switch action {
        case .copyTSV:
            copyToPasteboard(selectedRow.copyTSV())
        case .copyCIDR:
            if let text = selectedRow.copyCIDR() {
                copyToPasteboard(text)
            }
        case .copyJSON:
            if let text = jsonText(selectedRow.json()) {
                copyToPasteboard(text)
            }
        case .revealProcess, .filterInterface, .filterProcess:
            break
        }
    }

    func copySelectedRow() {
        if isEditingText {
            NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
            return
        }
        copy(.copyTSV)
    }

    func copySelectedCIDR() {
        if isEditingText {
            NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
            return
        }
        copy(.copyCIDR)
    }

    func copySelectedJSON() {
        if isEditingText {
            NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
            return
        }
        copy(.copyJSON)
    }

    func copyToPasteboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private func jsonText(_ object: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(
            withJSONObject: object,
            options: [.prettyPrinted, .sortedKeys]
        ) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - Context actions

    func handleContext<S: SurfaceDefinition>(
        _ action: TableContextAction,
        row: S.Row,
        surface definition: S
    ) {
        switch action {
        case .copyTSV:
            copyToPasteboard(definition.copyTSV(row))
        case .copyCIDR:
            if let text = definition.copyCIDR(row) {
                copyToPasteboard(text)
            }
        case .copyJSON:
            if let text = jsonText(definition.json(for: row)) {
                copyToPasteboard(text)
            }
        case .revealProcess:
            if let url = definition.revealURL(for: action, row: row) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        case .filterInterface, .filterProcess:
            if let value = definition.filterValue(for: action, row: row) {
                filterScope = surface.normalizedFilterScope(value.scope)
                filterText = value.text
            }
        }
    }
}
