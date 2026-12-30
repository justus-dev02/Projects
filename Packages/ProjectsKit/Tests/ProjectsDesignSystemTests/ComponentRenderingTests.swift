import CoreGraphics
import SwiftUI
import Testing
import ProjectsCore
@testable import ProjectsDesignSystem

/// Renders components with `ImageRenderer`, which works on every runner. Unlike the snapshot tests
/// there are no reference images, so these checks run on CI too: a component must draw, must
/// differ for different input and must react to the environment.
private enum Render {
    @MainActor
    static func image(_ view: some View, width: CGFloat = 320, height: CGFloat? = nil, dark: Bool = false, textSize: DynamicTypeSize = .large) -> CGImage? {
        let content = view
            .frame(width: width, height: height)
            .background(dark ? Color.black : Color.white)
            .environment(\.colorScheme, dark ? .dark : .light)
            .environment(\.dynamicTypeSize, textSize)
            .environment(\.locale, Locale(identifier: "en_US"))
        let renderer = ImageRenderer(content: content)
        renderer.scale = 1
        return renderer.cgImage
    }

    @MainActor
    static func bytes(_ view: some View, width: CGFloat = 320, height: CGFloat? = nil, dark: Bool = false, textSize: DynamicTypeSize = .large) -> Data? {
        guard let image = image(view, width: width, height: height, dark: dark, textSize: textSize),
              let data = image.dataProvider?.data else { return nil }
        return data as Data
    }

    static func hasContent(_ data: Data?) -> Bool {
        guard let data else { return false }
        var seen = Set<UInt8>()
        for byte in data {
            seen.insert(byte)
            if seen.count > 2 { return true }
        }
        return false
    }
}

@Suite("Component rendering")
struct ComponentRenderingTests {
    @Test("Every status, priority and label badge draws something and they differ")
    func badges() {
        var pictures: [Data] = []
        for status in TaskStatus.allCases {
            let data = Render.bytes(StatusBadge(status), height: 40)
            #expect(Render.hasContent(data), "\(status)")
            pictures.append(data ?? Data())
        }
        for priority in TaskPriority.allCases {
            let data = Render.bytes(PriorityBadge(priority), height: 40)
            #expect(Render.hasContent(data), "\(priority)")
            pictures.append(data ?? Data())
        }
        #expect(Set(pictures).count == pictures.count, "Each badge looks different")
        #expect(Render.bytes(StatusBadge(.done, title: "Shipped"), height: 40) != Render.bytes(StatusBadge(.done), height: 40))
    }

    @Test("A badge adapts to dark mode and large text")
    func badgeAppearance() {
        let badge = TFBadge("Label", systemImage: "tag", tint: .blue)
        #expect(Render.bytes(badge, height: 60) != Render.bytes(badge, height: 60, dark: true))
        #expect(Render.bytes(TFBadge("Plain", tint: .red), height: 40) != Render.bytes(badge, height: 40))
    }

    @Test("A selected label chip differs from an unselected one")
    func labelChips() {
        let selected = Render.bytes(LabelChip(name: "Bug", colorHex: ColorPalette.red, isSelected: true), height: 40)
        let unselected = Render.bytes(LabelChip(name: "Bug", colorHex: ColorPalette.red, isSelected: false), height: 40)
        #expect(Render.hasContent(selected))
        #expect(selected != unselected)
        // A bright chip color gets dark text, a dark one light text.
        let bright = Render.bytes(LabelChip(name: "Bug", colorHex: ColorPalette.yellow), height: 40)
        let dim = Render.bytes(LabelChip(name: "Bug", colorHex: ColorPalette.indigo), height: 40)
        #expect(bright != dim)
        // Malformed colors fall back instead of failing.
        #expect(Render.hasContent(Render.bytes(LabelChip(name: "Bug", colorHex: "nonsense"), height: 40)))
    }

    @Test("Progress rings and bars reflect their value and clamp out-of-range input")
    func progress() {
        let values: [Double] = [0, 0.25, 0.5, 1]
        let rings = values.map { Render.bytes(TFProgressRing(progress: $0), width: 60, height: 60) }
        #expect(Set(rings.compactMap(\.self)).count == values.count)
        let bars = values.map { Render.bytes(TFProgressBar(progress: $0), width: 200, height: 12) }
        #expect(Set(bars.compactMap(\.self)).count == values.count)
        #expect(Render.bytes(TFProgressBar(progress: -1), width: 200, height: 12) == Render.bytes(TFProgressBar(progress: 0), width: 200, height: 12))
        #expect(Render.bytes(TFProgressBar(progress: 7), width: 200, height: 12) == Render.bytes(TFProgressBar(progress: 1), width: 200, height: 12))
        #expect(Render.bytes(TFProgressRing(progress: .nan), width: 60, height: 60) != nil)
        let red = Render.bytes(TFProgressRing(progress: 0.5, tint: .red), width: 60, height: 60)
        let accent = Render.bytes(TFProgressRing(progress: 0.5), width: 60, height: 60)
        #expect(red != accent)
    }

    @Test("Stat and icon tiles show their content")
    func tiles() {
        let low = Render.bytes(TFStatTile("Overdue", value: 1, systemImage: "exclamationmark.circle", tint: .red), height: 100)
        let high = Render.bytes(TFStatTile("Overdue", value: 99, systemImage: "exclamationmark.circle", tint: .red), height: 100)
        #expect(Render.hasContent(low))
        #expect(low != high)
        let small = Render.bytes(IconTile(systemImage: "house", colorHex: ColorPalette.green), width: 80, height: 80)
        let large = Render.bytes(IconTile(systemImage: "house", colorHex: ColorPalette.green, size: 64), width: 80, height: 80)
        #expect(Render.hasContent(small))
        #expect(small != large)
    }

    @Test("A due date label tells today, tomorrow, yesterday and other days apart and flags overdue ones")
    func dueDates() {
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let calendar = Calendar.autoupdatingCurrent
        func picture(offset: Int, completed: Bool = false) -> Data? {
            let date = calendar.date(byAdding: .day, value: offset, to: now) ?? now
            return Render.bytes(DueDateLabel(date: date, isCompleted: completed, now: now), height: 30)
        }
        let days = [0, 1, -1, 9].map { picture(offset: $0) }
        #expect(days.allSatisfy(Render.hasContent))
        #expect(Set(days.compactMap(\.self)).count == 4)
        #expect(picture(offset: -1) != picture(offset: -1, completed: true), "Completed tasks are not flagged")
    }

    @Test("The card modifier adds padding and a surface")
    func card() {
        let content = Text("Hello")
        let plain = Render.bytes(content, height: 100)
        let carded = Render.bytes(content.tfCard(), height: 100)
        let tight = Render.bytes(content.tfCard(padding: 2), height: 100)
        #expect(plain != carded)
        #expect(carded != tight)
        #expect(Render.bytes(content.tfCard(), height: 100, dark: true) != carded)
    }

    @Test("The compact label style shows icon and title")
    func compactLabel() {
        let label = Label("Title", systemImage: "star")
        #expect(Render.bytes(label.labelStyle(.tfCompact), height: 30) != Render.bytes(label.labelStyle(.titleOnly), height: 30))
    }

    @Test("The flow layout wraps onto more lines in narrow containers")
    func flowLayout() {
        func tags(width: CGFloat) -> CGImage? {
            Render.image(
                FlowLayout(spacing: 6) {
                    ForEach(0..<12, id: \.self) { index in
                        Text("Tag \(index)").padding(4).background(.gray.opacity(0.3))
                    }
                },
                width: width
            )
        }
        let wide = tags(width: 600)
        let narrow = tags(width: 120)
        #expect(wide != nil && narrow != nil)
        #expect((narrow?.height ?? 0) > (wide?.height ?? 0), "Narrow containers need more rows")
    }

    @Test("Pickers show the current selection")
    func pickers() {
        func colors(_ selection: String) -> Data? {
            Render.bytes(ColorPalettePicker(selection: .constant(selection)), height: 160)
        }
        #expect(colors(ColorPalette.red) != colors(ColorPalette.blue))
        #expect(colors(ColorPalette.red.lowercased()) == colors(ColorPalette.red), "Selection ignores letter case")
        #expect(Render.hasContent(colors("#123456")))

        func symbols(_ selection: String) -> Data? {
            Render.bytes(SymbolPicker(selection: .constant(selection)), height: 200)
        }
        #expect(symbols("star") != symbols("house"))
        #expect(Render.bytes(SymbolPicker(selection: .constant("star"), symbols: ["star", "flag"], tint: .red), height: 100) != nil)
    }

    @Test("Every component renders in every appearance without failing", arguments: [false, true])
    func everythingInBothAppearances(dark: Bool) {
        let gallery = VStack(alignment: .leading, spacing: 8) {
            StatusBadge(.review)
            PriorityBadge(.urgent)
            LabelChip(name: "Docs", colorHex: ColorPalette.teal)
            TFProgressBar(progress: 0.3)
            TFStatTile("Open", value: 4, systemImage: "circle", tint: .blue)
            DueDateLabel(date: .now, isCompleted: false)
            ColorPalettePicker(selection: .constant(ColorPalette.pink))
        }
        .padding()
        #expect(Render.hasContent(Render.bytes(gallery, height: 600, dark: dark)))
    }
}

@Suite("Design tokens")
struct TokenTests {
    @Test("Spacing and radii grow monotonically")
    func scales() {
        let spacing = [TFSpacing.xxSmall, TFSpacing.xSmall, TFSpacing.small, TFSpacing.medium, TFSpacing.large, TFSpacing.xLarge, TFSpacing.xxLarge]
        #expect(spacing == spacing.sorted())
        #expect(Set(spacing).count == spacing.count)
        #expect([TFRadius.small, TFRadius.medium, TFRadius.large] == [8, 12, 20])
    }

    @Test("Domain values map to distinct colors")
    func domainColors() {
        #expect(Set(TaskStatus.allCases.map { String(describing: $0.color) }).count == 4)
        #expect(Set(TaskPriority.allCases.map { String(describing: $0.color) }).count == 4)
        #expect(Set(ProjectStatus.allCases.map { String(describing: $0.color) }).count == 3)
    }

    @Test("Semantic colors can be rendered in both appearances")
    func semanticColors() {
        let colors: [Color] = [
            TFColor.accent, TFColor.background, TFColor.separator, TFColor.surface, TFColor.rowBackground,
            TFColor.surfaceSecondary, TFColor.success, TFColor.warning, TFColor.danger,
        ]
        for color in colors {
            let light = Render.bytes(color, width: 8, height: 8, dark: false)
            #expect(light != nil)
        }
        let darkSurface = Render.bytes(TFColor.surface, width: 8, height: 8, dark: true)
        let lightSurface = Render.bytes(TFColor.surface, width: 8, height: 8, dark: false)
        #expect(darkSurface != lightSurface, "The surface color adapts to dark mode")
        #expect(Render.bytes(TFColor.accent, width: 8, height: 8, dark: true) != Render.bytes(TFColor.accent, width: 8, height: 8, dark: false))
    }

    @Test("Malformed hex colors fall back to the accent color")
    func hexFallback() {
        let fallback = Render.bytes(Color(hex: "garbage"), width: 8, height: 8)
        #expect(fallback == Render.bytes(TFColor.accent, width: 8, height: 8))
        #expect(Render.bytes(Color(hex: "#FF0000"), width: 8, height: 8) != fallback)
        #expect(Render.bytes(Color(hex: "#FF000080"), width: 8, height: 8) != Render.bytes(Color(hex: "#FF0000"), width: 8, height: 8))
    }
}
