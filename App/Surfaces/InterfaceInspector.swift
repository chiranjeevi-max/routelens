import AppKit
import RouteLensCore
import RouteLensPresentation
import SwiftUI

struct InterfaceInspector: View {
    let interface: InterfaceSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                StatusBadge(text: interface.statusText, tone: InterfaceSurface.statusTone(interface))
                Text(interface.kind.name)
                    .font(.callout)
                Spacer()
                Text("#\(interface.index)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            InspectorSection("Link") {
                DetailGrid(items: [
                    .init("Interface", interface.name, mono: true),
                    .init("MAC", interface.macAddress ?? "—", mono: true),
                    .init("MTU", "\(interface.mtu)", mono: true),
                    .init("Line Rate", interface.baudRate > 0 ? "\(Format.count(Int(clamping: interface.baudRate))) bps" : "—", mono: true),
                    .init("Last Change", interface.lastChange.map { Format.timestamp($0) } ?? "—", mono: true)
                ])
            }

            InspectorSection("Addresses") {
                if interface.addresses.isEmpty {
                    Text("No addresses assigned")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(interface.addresses) { address in
                            HStack(spacing: 8) {
                                Text(address.cidrText)
                                    .font(.callout.monospaced())
                                    .textSelection(.enabled)
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }
            }

            InspectorSection("Throughput") {
                VStack(alignment: .leading, spacing: 8) {
                    InterfaceSparkline(
                        receive: interface.history.receiveBytes,
                        transmit: interface.history.transmitBytes,
                        receiveRate: interface.rates.receiveBytesPerSecond,
                        transmitRate: interface.rates.transmitBytesPerSecond
                    )
                    DetailGrid(items: [
                        .init("Received", Format.bytes(interface.counters.receivedBytes), mono: true),
                        .init("Sent", Format.bytes(interface.counters.sentBytes), mono: true),
                        .init("Packets", Format.count(Int(clamping: interface.counters.totalPackets)), mono: true),
                        .init("Errors", Format.count(Int(clamping: interface.counters.totalErrors)), mono: true),
                        .init("Input Drops", Format.count(Int(clamping: interface.counters.inputDrops)), mono: true),
                        .init("Collisions", Format.count(Int(clamping: interface.counters.collisions)), mono: true)
                    ])
                }
            }

            InspectorSection("Flags") {
                FlagChips(names: interface.flags.decodedNames, rawValue: interface.flags.rawValue)
            }

            InspectorCopyActions()
        }
    }
}

struct InterfaceSparkline: View {
    let receive: ThroughputRingBuffer
    let transmit: ThroughputRingBuffer
    let receiveRate: UInt64
    let transmitRate: UInt64

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Canvas { context, size in
                let maximum = max(receive.maximum, transmit.maximum, 1)
                draw(ring: receive, color: .blue, maximum: maximum, in: &context, size: size, dashed: false)
                draw(ring: transmit, color: .green, maximum: maximum, in: &context, size: size, dashed: true)
            }
            .frame(height: 66)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor))
            }
            .accessibilityHidden(true)

            HStack(spacing: 14) {
                legend(color: .blue, label: "RX", value: receiveRate)
                legend(color: .green, label: "TX", value: transmitRate)
                Spacer()
                Text("60 samples")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func draw(
        ring: ThroughputRingBuffer,
        color: Color,
        maximum: UInt64,
        in context: inout GraphicsContext,
        size: CGSize,
        dashed: Bool
    ) {
        let count = ring.count
        guard count > 1, size.width > 0, size.height > 0 else { return }
        var path = Path()
        let denominator = Double(max(count - 1, 1))
        for age in stride(from: count - 1, through: 0, by: -1) {
            let x = size.width * (denominator - Double(age)) / denominator
            let value = Double(ring.value(atAge: age) ?? 0)
            let y = size.height - (size.height * value / Double(maximum))
            if age == count - 1 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        context.stroke(
            path,
            with: .color(color),
            style: StrokeStyle(lineWidth: 1.5, dash: dashed ? [4, 3] : [])
        )
    }

    private func legend(color: Color, label: String, value: UInt64) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 1)
                .fill(color)
                .frame(width: 8, height: 2)
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
            Text(Format.rate(value))
                .font(.caption2.monospacedDigit())
        }
    }
}
