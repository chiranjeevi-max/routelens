import RouteLensCore
import RouteLensPresentation
import SwiftUI

struct NeighborInspector: View {
    let neighbor: NeighborEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            StatusBadge(
                text: neighbor.state.rawValue,
                tone: NeighborSurface.stateTone(neighbor.state)
            )

            InspectorSection("Neighbor") {
                DetailGrid(items: [
                    .init("Address", neighbor.address.description, mono: true),
                    .init("Link Address", neighbor.linkLayerText, mono: true),
                    .init("Interface", neighbor.interfaceText, mono: false),
                    .init("Expires", Format.expiry(neighbor.expireAt), mono: false),
                    .init("Router", neighbor.isRouter ? "Yes" : "No", mono: false)
                ])
            }

            InspectorSection("Flags") {
                FlagChips(names: neighbor.flags.decodedNames, rawValue: neighbor.flags.rawValue)
            }

            InspectorCopyActions()
        }
    }
}
