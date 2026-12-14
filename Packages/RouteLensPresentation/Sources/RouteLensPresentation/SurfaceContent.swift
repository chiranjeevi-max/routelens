import RouteLensCore

/// One selected row, identified without a table type.
public enum SurfaceSelection: Hashable, Sendable {
    case route(RouteEntry.ID)
    case interface(InterfaceSnapshot.ID)
    case neighbor(NeighborEntry.ID)
    case socket(SocketEntry.ID)
    case event(RouteEvent.ID)

    public var surface: Surface {
        switch self {
        case .route(let id): id.family == .v4 ? .routesV4 : .routesV6
        case .interface: .interfaces
        case .neighbor: .neighbors
        case .socket: .sockets
        case .event: .events
        }
    }

    public var routeID: RouteEntry.ID? {
        if case .route(let id) = self { return id }
        return nil
    }

    public var interfaceID: InterfaceSnapshot.ID? {
        if case .interface(let id) = self { return id }
        return nil
    }

    public var neighborID: NeighborEntry.ID? {
        if case .neighbor(let id) = self { return id }
        return nil
    }

    public var socketID: SocketEntry.ID? {
        if case .socket(let id) = self { return id }
        return nil
    }

    public var eventID: RouteEvent.ID? {
        if case .event(let id) = self { return id }
        return nil
    }
}

public enum SurfaceContent: Sendable {
    case routes(RouteSurface, [RouteEntry])
    case interfaces(InterfaceSurface, [InterfaceSnapshot])
    case neighbors(NeighborSurface, [NeighborEntry])
    case sockets(SocketSurface, [SocketEntry])
    case events(EventSurface, [RouteEvent])

    public static func make(
        surface: Surface,
        snapshot: TelemetrySnapshot,
        events: [RouteEvent],
        query: SurfaceQuery,
        sort: (Surface) -> TableSort
    ) -> SurfaceContent {
        switch surface {
        case .routesV4:
            let definition = RouteSurface(family: .v4)
            return .routes(
                definition,
                definition.preparedRows(from: snapshot, events: events, query: query, sort: sort(.routesV4))
            )
        case .routesV6:
            let definition = RouteSurface(family: .v6)
            return .routes(
                definition,
                definition.preparedRows(from: snapshot, events: events, query: query, sort: sort(.routesV6))
            )
        case .interfaces:
            let definition = InterfaceSurface()
            return .interfaces(
                definition,
                definition.preparedRows(from: snapshot, events: events, query: query, sort: sort(.interfaces))
            )
        case .neighbors:
            let definition = NeighborSurface()
            return .neighbors(
                definition,
                definition.preparedRows(from: snapshot, events: events, query: query, sort: sort(.neighbors))
            )
        case .sockets:
            let definition = SocketSurface(snapshot: snapshot)
            return .sockets(
                definition,
                definition.preparedRows(from: snapshot, events: events, query: query, sort: sort(.sockets))
            )
        case .events:
            let definition = EventSurface()
            return .events(
                definition,
                definition.preparedRows(from: snapshot, events: events, query: query, sort: sort(.events))
            )
        }
    }

    public var copyActions: [TableContextAction] {
        switch self {
        case .routes(let definition, _): definition.copyActions
        case .interfaces(let definition, _): definition.copyActions
        case .neighbors(let definition, _): definition.copyActions
        case .sockets(let definition, _): definition.copyActions
        case .events(let definition, _): definition.copyActions
        }
    }

    public func contains(_ selection: SurfaceSelection) -> Bool {
        selectedRow(for: selection) != nil
    }

    public func reconciledSelection(_ selection: SurfaceSelection, in snapshot: TelemetrySnapshot) -> SurfaceSelection? {
        if contains(selection) { return selection }
        guard case .route(let id) = selection,
              case .routes(let definition, let rows) = self,
              definition.family == id.family else { return nil }

        // A filter can hide the original route or a second flag variant.
        // Only the full snapshot can establish a unique replacement.
        var replacement: RouteEntry.ID?
        for route in snapshot.routes where route.hasStableIdentity(id) {
            guard route.id != id, replacement == nil else { return nil }
            replacement = route.id
        }
        guard let replacement, rows.contains(where: { $0.id == replacement }) else { return nil }
        return .route(replacement)
    }

    public func selectedRow(for selection: SurfaceSelection) -> SelectedRow? {
        switch (self, selection) {
        case let (.routes(definition, rows), .route(id)):
            return rows.first { $0.id == id }.map { .route(definition, $0) }
        case let (.interfaces(definition, rows), .interface(id)):
            return rows.first { $0.id == id }.map { .interface(definition, $0) }
        case let (.neighbors(definition, rows), .neighbor(id)):
            return rows.first { $0.id == id }.map { .neighbor(definition, $0) }
        case let (.sockets(definition, rows), .socket(id)):
            return rows.first { $0.id == id }.map { .socket(definition, $0) }
        case let (.events(definition, rows), .event(id)):
            return rows.first { $0.id == id }.map { .event(definition, $0) }
        default:
            return nil
        }
    }
}

public enum SelectedRow: Sendable {
    case route(RouteSurface, RouteEntry)
    case interface(InterfaceSurface, InterfaceSnapshot)
    case neighbor(NeighborSurface, NeighborEntry)
    case socket(SocketSurface, SocketEntry)
    case event(EventSurface, RouteEvent)

    public var copyActions: [TableContextAction] {
        switch self {
        case .route(let definition, let row): definition.copyActions(for: row)
        case .interface(let definition, let row): definition.copyActions(for: row)
        case .neighbor(let definition, let row): definition.copyActions(for: row)
        case .socket(let definition, let row): definition.copyActions(for: row)
        case .event(let definition, let row): definition.copyActions(for: row)
        }
    }

    public func resolve(_ action: TableContextAction) -> RowAction? {
        switch self {
        case .route(let definition, let row): definition.resolve(action, for: row)
        case .interface(let definition, let row): definition.resolve(action, for: row)
        case .neighbor(let definition, let row): definition.resolve(action, for: row)
        case .socket(let definition, let row): definition.resolve(action, for: row)
        case .event(let definition, let row): definition.resolve(action, for: row)
        }
    }

    public var summary: String {
        switch self {
        case .route(_, let route):
            route.destinationText
        case .interface(_, let interface):
            interface.name
        case .neighbor(_, let neighbor):
            neighbor.address.description
        case .socket(_, let socket):
            "\(socket.process.name) · \(socket.local.description)"
        case .event(_, let event):
            event.summary
        }
    }

    public func copyTSV() -> String {
        switch self {
        case .route(let definition, let route): definition.copyTSV(route)
        case .interface(let definition, let interface): definition.copyTSV(interface)
        case .neighbor(let definition, let neighbor): definition.copyTSV(neighbor)
        case .socket(let definition, let socket): definition.copyTSV(socket)
        case .event(let definition, let event): definition.copyTSV(event)
        }
    }

    public func copyCIDR() -> String? {
        guard case .copy(let text) = resolve(.copyCIDR) else { return nil }
        return text
    }

    public func json() -> [String: Any] {
        switch self {
        case .route(let definition, let route): definition.json(for: route)
        case .interface(let definition, let interface): definition.json(for: interface)
        case .neighbor(let definition, let neighbor): definition.json(for: neighbor)
        case .socket(let definition, let socket): definition.json(for: socket)
        case .event(let definition, let event): definition.json(for: event)
        }
    }
}
