import SwiftUI

/// A tactile digital passport stamp representing a recorded travel memory.
public struct PassportStamp: Identifiable, Hashable, Sendable {
    public let id: String
    public let emblemSymbol: String
    public let city: String
    public let cityCode: String
    public let countryCode: String
    public let stampedDate: String
    public let entryLabel: String
    public let journalNote: String
    public let coordinates: String
    public let storyCue: String
    public let inkHex: UInt32

    public init(
        id: String,
        emblemSymbol: String,
        city: String,
        cityCode: String,
        countryCode: String,
        stampedDate: String,
        entryLabel: String = "ENTRY",
        journalNote: String,
        coordinates: String,
        storyCue: String,
        inkHex: UInt32 = 0x0F6B6B
    ) {
        self.id = id
        self.emblemSymbol = emblemSymbol
        self.city = city
        self.cityCode = cityCode
        self.countryCode = countryCode
        self.stampedDate = stampedDate
        self.entryLabel = entryLabel
        self.journalNote = journalNote
        self.coordinates = coordinates
        self.storyCue = storyCue
        self.inkHex = inkHex
    }

    public var routeCode: String { "\(cityCode) · \(countryCode)" }

    public var inkColor: Color {
        Color(.sRGB, red: Double((inkHex >> 16) & 0xFF) / 255,
              green: Double((inkHex >> 8) & 0xFF) / 255, blue: Double(inkHex & 0xFF) / 255)
    }

    public static let sampleStamps: [PassportStamp] = [
        PassportStamp(
            id: "tyo-2026",
            emblemSymbol: "torii",
            city: "Tokyo",
            cityCode: "TYO",
            countryCode: "JP",
            stampedDate: "14 OCT 2026",
            entryLabel: "HANEDA ENTRY",
            journalNote: "Late-night ramen counter in Shimokitazawa after the rain cleared.",
            coordinates: "35.6762° N, 139.6503° E",
            storyCue: "Rainy Tokyo evening that opened a 4-day Kyoto rail loop.",
            inkHex: 0x0F6B6B
        ),
        PassportStamp(
            id: "lis-2026",
            emblemSymbol: "tram.fill",
            city: "Lisbon",
            cityCode: "LIS",
            countryCode: "PT",
            stampedDate: "03 JUN 2026",
            entryLabel: "SCHENGEN ENTRY",
            journalNote: "Morning espresso by Alfama overlook while Tram 28 rattled uphill.",
            coordinates: "38.7223° N, 9.1393° W",
            storyCue: "Golden-hour Atlantic cliffs paired with 19 film-roll frames.",
            inkHex: 0x9C4221
        ),
        PassportStamp(
            id: "rey-2026",
            emblemSymbol: "mountain.2.fill",
            city: "Reykjavik",
            cityCode: "KEF",
            countryCode: "IS",
            stampedDate: "22 FEB 2026",
            entryLabel: "ARCTIC ENTRY",
            journalNote: "Watched faint green aurora ribbons drift over Hallgrímskirkja.",
            coordinates: "64.1466° N, 21.9426° W",
            storyCue: "Sub-zero midnight walk logged as your clearest winter sky.",
            inkHex: 0x2B4C7E
        ),
    ]
}

/// Manages the stamp collection and 3D flip state for Pastport 2.0 passport stamp cards.
@MainActor
@Observable
public final class PastportStampFlipViewModel {
    public var stamps: [PassportStamp]
    public private(set) var flippedStampIDs: Set<String> = []

    public init(stamps: [PassportStamp] = PassportStamp.sampleStamps) {
        self.stamps = stamps
    }

    public func isFlipped(_ stamp: PassportStamp) -> Bool { flippedStampIDs.contains(stamp.id) }

    public func toggleFlip(for stamp: PassportStamp) {
        if flippedStampIDs.contains(stamp.id) {
            flippedStampIDs.remove(stamp.id)
        } else {
            flippedStampIDs.insert(stamp.id)
        }
    }

    public func resetFlips() { flippedStampIDs.removeAll() }
}

/// A single tactile 3D Liquid Glass passport stamp card that flips between emblem and travel memory.
public struct PastportStampFlipCardView: View {
    public let stamp: PassportStamp
    public let isFlipped: Bool
    public let onToggleFlip: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .title) private var ringSize: CGFloat = 104
    @ScaledMetric(relativeTo: .body) private var cardMinHeight: CGFloat = 236

    public init(stamp: PassportStamp, isFlipped: Bool, onToggleFlip: @escaping () -> Void) {
        self.stamp = stamp
        self.isFlipped = isFlipped
        self.onToggleFlip = onToggleFlip
    }

    private var accentInk: Color {
        colorScheme == .dark ? stamp.inkColor.opacity(0.95) : stamp.inkColor
    }

    public var body: some View {
        Button(action: onToggleFlip) {
            ZStack {
                frontFace
                    .opacity(isFlipped ? 0 : 1)
                    .accessibilityHidden(isFlipped)

                backFace
                    .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
                    .opacity(isFlipped ? 1 : 0)
                    .accessibilityHidden(!isFlipped)
            }
            .frame(maxWidth: .infinity, minHeight: cardMinHeight)
            .padding(20)
            .modifier(StampLiquidGlassSurface(cornerRadius: 24, tintColor: accentInk))
            .rotation3DEffect(.degrees(isFlipped ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.65)
            .animation(
                reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.55, dampingFraction: 0.78),
                value: isFlipped
            )
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
        .accessibilityHint(
            isFlipped
                ? "Double tap to flip back to the passport stamp front."
                : "Double tap to flip card and read travel memory note and coordinates."
        )
        .accessibilityAddTraits(.isButton)
    }

    private var accessibilitySummary: String {
        if isFlipped {
            return "\(stamp.city) travel memory. \(stamp.journalNote). Coordinates \(stamp.coordinates). "
                + "Apple Intelligence story cue: \(stamp.storyCue)."
        }
        return "Passport stamp for \(stamp.city), \(stamp.routeCode), dated \(stamp.stampedDate)."
    }

    // MARK: - Front Face

    private var frontFace: some View {
        VStack(spacing: 14) {
            HStack(alignment: .center, spacing: 8) {
                Text(stamp.entryLabel)
                    .font(.caption2.monospaced().weight(.semibold))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)

                Spacer(minLength: 8)

                Text(stamp.stampedDate)
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(accentInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(accentInk.opacity(0.14), in: Capsule())
            }

            stampEmblemRing

            VStack(spacing: 4) {
                Text(stamp.routeCode)
                    .font(.title2.monospaced().weight(.bold))
                    .foregroundStyle(Palette.ink)
                    .tracking(1.5)

                Text(stamp.city)
                    .font(.system(.subheadline, design: .serif).weight(.medium))
                    .foregroundStyle(Palette.muted)
            }

            HStack(spacing: 4) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.caption2)
                    .accessibilityHidden(true)
                Text("Tap to flip")
                    .font(.caption2.weight(.medium))
            }
            .foregroundStyle(Palette.muted)
        }
    }

    private var stampEmblemRing: some View {
        ZStack {
            Circle()
                .strokeBorder(
                    accentInk.opacity(0.75),
                    style: StrokeStyle(lineWidth: 2.5, dash: [6, 4])
                )
                .frame(width: ringSize, height: ringSize)

            Circle()
                .strokeBorder(accentInk.opacity(0.32), lineWidth: 1)
                .frame(width: ringSize - 14, height: ringSize - 14)

            Image(systemName: stamp.emblemSymbol)
                .font(.system(.title, design: .rounded).weight(.semibold))
                .foregroundStyle(accentInk)
                .symbolRenderingMode(.hierarchical)
                .accessibilityHidden(true)
        }
        .rotationEffect(.degrees(-6))
    }

    // MARK: - Back Face

    private var backFace: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(stamp.city) · \(stamp.cityCode)")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(Palette.ink)

                Spacer(minLength: 8)

                Image(systemName: "mappin.and.ellipse")
                    .font(.caption)
                    .foregroundStyle(accentInk)
                    .accessibilityHidden(true)
            }

            Text(stamp.journalNote)
                .font(.system(.body, design: .serif))
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            VStack(alignment: .leading, spacing: 8) {
                Label(stamp.coordinates, systemImage: "location.north.line")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accentInk)
                        .accessibilityHidden(true)
                    Text(stamp.storyCue)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(accentInk.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }
}

/// Interactive gallery deck wrapping passport stamp flip cards inside a Liquid Glass container.
public struct PastportStampFlipDeckView: View {
    @Bindable var viewModel: PastportStampFlipViewModel

    public init(viewModel: PastportStampFlipViewModel) { self.viewModel = viewModel }

    public var body: some View {
        ScrollView {
            StampGlassContainer {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 260, maximum: 360), spacing: 16)],
                    spacing: 16
                ) {
                    ForEach(viewModel.stamps) { stamp in
                        PastportStampFlipCardView(
                            stamp: stamp,
                            isFlipped: viewModel.isFlipped(stamp),
                            onToggleFlip: { viewModel.toggleFlip(for: stamp) }
                        )
                    }
                }
                .padding(16)
            }
        }
        .background(Palette.background)
    }
}

// MARK: - Liquid Glass Helpers & Fallbacks

private struct StampGlassContainer<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        #if os(visionOS)
        content()
        #else
        if #available(iOS 26.0, macOS 26.0, *) {
            GlassEffectContainer(spacing: 20) {
                content()
            }
        } else {
            content()
        }
        #endif
    }
}

private struct StampLiquidGlassSurface: ViewModifier {
    let cornerRadius: CGFloat
    let tintColor: Color

    func body(content: Content) -> some View {
        #if os(visionOS)
        content
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(tintColor.opacity(0.28), lineWidth: 1)
            )
        #else
        if #available(iOS 26.0, macOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: cornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(tintColor.opacity(0.24), lineWidth: 1)
                )
        } else {
            content
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(tintColor.opacity(0.28), lineWidth: 1)
                )
        }
        #endif
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Stamp Flip Deck — Light") {
    PastportStampFlipDeckView(viewModel: PastportStampFlipViewModel())
}

#Preview("Stamp Flip Deck — Dark") {
    let vm = PastportStampFlipViewModel()
    if let first = vm.stamps.first {
        vm.toggleFlip(for: first)
    }
    return PastportStampFlipDeckView(viewModel: vm)
        .preferredColorScheme(.dark)
}
#endif
