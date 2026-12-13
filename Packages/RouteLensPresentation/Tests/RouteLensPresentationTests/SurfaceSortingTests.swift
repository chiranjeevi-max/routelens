import Foundation
@testable import RouteLensPresentation
import RouteLensCore
import Testing

/// Pins the precompute contract of column ordering: one key per row, and
/// the tie-break only when keys are equal. Timing benches are the wrong
/// guard here; counting invocations is exact and never flaky.
@Suite
struct SurfaceSortingTests {
    private final class Probe {
        var keyCalls = 0
        var tieBreakCalls = 0
    }

    private struct ProbeRow: Identifiable, Hashable {
        let id: Int
        let name: String
    }

    private struct ProbeSurface: SurfaceDefinition {
        static let supportedFilterScopes: Set<FilterScope> = [.all]

        let probe: Probe
        let tieBreak: (ProbeRow, ProbeRow) -> ComparisonResult

        init(
            probe: Probe,
            tieBreak: @escaping (ProbeRow, ProbeRow) -> ComparisonResult = { order($0.id, $1.id) }
        ) {
            self.probe = probe
            self.tieBreak = tieBreak
        }

        var surface: Surface { .routesV4 }

        var columns: [Column<ProbeRow>] {
            let builder = ColumnBuilder<ProbeRow> { lhs, rhs in
                probe.tieBreakCalls += 1
                return tieBreak(lhs, rhs)
            }
            return [
                builder.column(
                    id: "name",
                    title: "Name",
                    width: 100,
                    key: { row -> String in
                        probe.keyCalls += 1
                        return row.name
                    },
                    cell: { .text($0.name) }
                )
            ]
        }

        func rows(from snapshot: TelemetrySnapshot, events: [RouteEvent]) -> [ProbeRow] { [] }

        func filterFields(for row: ProbeRow) -> FilterFields { FilterFields(all: [row.name]) }

        func copyTSV(_ row: ProbeRow) -> String { row.name }

        func copyCIDR(_ row: ProbeRow) -> String? { nil }

        func json(for row: ProbeRow) -> [String: Any] { [:] }

        func emptyState(for query: SurfaceQuery) -> SurfaceEmptyState {
            SurfaceEmptyState(symbol: "", title: "", message: "")
        }
    }

    @Test func sortingEvaluatesEachKeyOncePerRow() {
        let probe = Probe()
        let definition = ProbeSurface(probe: probe)
        let rows = (0..<200).map { ProbeRow(id: $0, name: "name-\($0 % 20)") }

        let sorted = definition.sortedRows(rows.reversed(), by: TableSort(columnID: "name"))

        #expect(sorted.count == rows.count)
        #expect(probe.keyCalls == rows.count)
    }

    @Test func sortingAppliesTieBreakOnlyToEqualKeys() {
        let distinctProbe = Probe()
        let distinct = (0..<100).map { ProbeRow(id: $0, name: "name-\($0)") }
        _ = ProbeSurface(probe: distinctProbe)
            .sortedRows(distinct.reversed(), by: TableSort(columnID: "name"))
        #expect(distinctProbe.tieBreakCalls == 0)

        let tiedProbe = Probe()
        let tied = (0..<100).map { ProbeRow(id: $0, name: "same") }
        _ = ProbeSurface(probe: tiedProbe)
            .sortedRows(tied.reversed(), by: TableSort(columnID: "name"))
        #expect(tiedProbe.tieBreakCalls > 0)
    }

    @Test func sortingPreservesInputOrderForFullyEqualRows() {
        let rows = (0..<64).map { ProbeRow(id: $0, name: "same") }
        let reversed = Array(rows.reversed())
        let tiesEqual = ProbeSurface(probe: Probe(), tieBreak: { _, _ in .orderedSame })

        let ascending = tiesEqual.sortedRows(reversed, by: TableSort(columnID: "name"))
        #expect(ascending.map(\.id) == reversed.map(\.id))

        let descending = tiesEqual.sortedRows(reversed, by: TableSort(columnID: "name", ascending: false))
        #expect(descending.map(\.id) == reversed.map(\.id))
    }
}
