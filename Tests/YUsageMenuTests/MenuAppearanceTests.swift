import AppKit
import XCTest
@testable import YUsage
import YUsageCore

final class MenuAppearanceTests: XCTestCase {
    func testIdleMenuDoesNotWakeEachSecondOrDriftWhenSettingsChange() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let minute = now.addingTimeInterval(60)
        var clock = MenuSchedule()
        func next(_ seconds: Double, _ display: MenuQuotaDisplay, pulse: Bool = false, motion: Bool = true) -> Date {
            clock.update(at: now.addingTimeInterval(seconds), display: display, next: minute,
                         rotation: nil, resetAt: nil, pulse: pulse, motion: motion).deadline
        }
        XCTAssertEqual(next(0, .together), minute)
        XCTAssertEqual(next(0.25, .together, pulse: true), now.addingTimeInterval(1))
        XCTAssertEqual(next(0.5, .together, pulse: true, motion: false), minute)
        XCTAssertEqual(next(1, .alternate), now.addingTimeInterval(6))
        XCTAssertEqual(next(4, .alternate), now.addingTimeInterval(6))
        XCTAssertEqual(clock.period, .fiveHours)
        XCTAssertEqual(next(6, .alternate), now.addingTimeInterval(11))
        XCTAssertEqual(clock.period, .week)
        XCTAssertEqual(next(7, .together), minute)
        XCTAssertNil(clock.period)
    }

    func testMenuWakeForRotationPanelPauseAndReset() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let minute = now.addingTimeInterval(60)
        var clock = MenuSchedule()
        var selection = MenuSelection()
        func advance(_ seconds: Double, open: Bool) -> Bool {
            selection.advance(mode: .rotate, panelOpen: open, now: now.addingTimeInterval(seconds), eligible: [.codex, .claude])
        }
        XCTAssertFalse(advance(0, open: false))
        XCTAssertEqual(selection.rotationAt, now.addingTimeInterval(12))
        XCTAssertFalse(advance(10, open: true))
        XCTAssertNil(selection.rotationAt)
        XCTAssertFalse(advance(15, open: false))
        XCTAssertTrue(advance(27, open: false))
        let reset = now.addingTimeInterval(30)
        func frame(_ age: Double, motion: Bool = true) -> (deadline: Date, opacity: Double) {
            clock.update(at: reset.addingTimeInterval(age), display: .together, next: minute,
                         rotation: selection.rotationAt, resetAt: reset, pulse: false, motion: motion)
        }
        XCTAssertEqual(frame(0).opacity, 0.6)
        XCTAssertEqual(frame(0).deadline, reset.addingTimeInterval(0.08))
        XCTAssertEqual(frame(0.3).opacity, 0.8, accuracy: 0.00001)
        XCTAssertEqual(frame(0, motion: false).opacity, 1)
        XCTAssertEqual(frame(1).deadline, reset.addingTimeInterval(4))
        XCTAssertEqual(frame(4).deadline, try XCTUnwrap(selection.rotationAt))
    }

    @MainActor
    func testHeatGridHoverSelectsCorrectTimeBucket() {
        for period in QuotaPeriod.allCases {
            let count = period.columns * QuotaPeriod.rows
            for step in [4.0, 8.5] {
                func index(_ x: CGFloat, _ y: CGFloat) -> Int? {
                    HeatGrid.index(at: CGPoint(x: x, y: y), step: step, count: count)
                }
                for i in 0..<count {
                    XCTAssertEqual(index(CGFloat(i / 4) * step + 1, CGFloat(i % 4) * step + 1), i)
                }
                XCTAssertNil(index(-1, 0))
                XCTAssertNil(index(0, step * 4))
                XCTAssertNil(index(step * CGFloat(period.columns), 0))
            }
        }
    }

    func testEarlierSettingsKeepTheirPaletteAndPreferences() throws {
        let legacy = Data(#"{"shape":"bead","mode":"rotate","pinned":["claude"],"group":[],"resets":["codex"],"credits":[]}"#.utf8)
        var settings = try JSONDecoder().decode(UsageSettings.self, from: legacy)
        XCTAssertEqual(settings.selectedMenuPalette, .color)
        XCTAssertEqual(settings.selectedMenuFrame, .square)
        XCTAssertEqual(settings.menuQuotaDisplay, .together)
        settings.menuPalette = .black
        settings.menuFrame = .round
        settings.menuQuotaDisplay = .alternate
        let restored = try JSONDecoder().decode(UsageSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(restored.selectedMenuPalette, .black)
        XCTAssertEqual(restored.selectedMenuFrame, .round)
        XCTAssertEqual(restored.menuQuotaDisplay, .alternate)
        XCTAssertEqual(restored.shape, .bead)
        XCTAssertEqual(restored.mode, .rotate)
        XCTAssertEqual(restored.pinned, [.claude])
        XCTAssertEqual(restored.resets, [.codex])
    }

    @MainActor
    func testEveryMonitoredAgentHasAMarkAndReservesItsSpaceInBothPalettes() throws {
        for agent in Agent.allCases where agent.monitorsQuota {
            for palette in MenuPalette.allCases {
                let normal = render(agent, unread: false, palette: palette)
                let unread = render(agent, unread: true, palette: palette)
                XCTAssertEqual(normal.size, unread.size)
                XCTAssertEqual(normal.size.height, 22)
                XCTAssertEqual(normal.isTemplate, palette == .black)
                XCTAssertFalse(unread.isTemplate)
                let bitmap = try bitmap(normal)
                let markWidth = Int(MenuGlyph.markWidth * CGFloat(bitmap.pixelsWide) / normal.size.width)
                let hasMark = (0..<markWidth).contains { x in
                    (0..<bitmap.pixelsHigh).contains { y in (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 }
                }
                XCTAssertTrue(hasMark, agent.name)
            }
        }
    }

    @MainActor
    func testOnlyTheUnreadTicketPulsesAndReduceMotionKeepsItBright() throws {
        let group = QuotaGroup(id: "test", name: "Test", windows: [
            .fiveHours: try XCTUnwrap(QuotaWindow(used: 32, resetAt: Date(timeIntervalSince1970: 7_200))),
            .week: try XCTUnwrap(QuotaWindow(used: 57.5, resetAt: Date(timeIntervalSince1970: 432_000)))
        ])
        for palette in MenuPalette.allCases {
            let image = render(.codex, group: group, unread: true, palette: palette)
            let bright = try bitmap(image)
            let dim = try bitmap(render(.codex, group: group, unread: true, palette: palette, second: 1))
            let still = try bitmap(render(.codex, group: group, unread: true, palette: palette, second: 1, motion: false))
            let scale = CGFloat(bright.pixelsWide) / image.size.width
            let x = Int(5 * scale), y = bright.pixelsHigh / 2
            let red = try XCTUnwrap(bright.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
            XCTAssertGreaterThan(red.redComponent, red.greenComponent + 0.5)
            XCTAssertGreaterThan(red.alphaComponent, try XCTUnwrap(dim.colorAt(x: x, y: y)).alphaComponent + 0.5)
            XCTAssertEqual(red.alphaComponent, try XCTUnwrap(still.colorAt(x: x, y: y)).alphaComponent, accuracy: 0.01)
            for x in Int(MenuGlyph.markWidth * scale)..<bright.pixelsWide {
                for y in 0..<bright.pixelsHigh {
                    XCTAssertEqual(bright.colorAt(x: x, y: y), dim.colorAt(x: x, y: y))
                }
            }
        }
    }

    func testSharedMarkersUseARealCutoutForBeads() {
        let rect = CGRect(x: 0, y: 0, width: 20, height: 20)
        let center = CGPoint(x: 10, y: 10)
        let corner = CGPoint(x: 1, y: 1)
        let rim = CGPoint(x: 10, y: 2)
        XCTAssertTrue(PixelShape.square.mark(in: rect).contains(corner, using: .evenOdd))
        XCTAssertFalse(PixelShape.round.mark(in: rect).contains(corner, using: .evenOdd))
        XCTAssertTrue(PixelShape.round.mark(in: rect).contains(center, using: .evenOdd))
        XCTAssertFalse(PixelShape.bead.mark(in: rect).contains(center, using: .evenOdd))
        XCTAssertTrue(PixelShape.bead.mark(in: rect).contains(rim, using: .evenOdd))
    }

    @MainActor
    func testCodexCloudKeepsItsSilhouetteAndTerminalCutouts() throws {
        let url = try XCTUnwrap(AppResources.bundle?.url(forResource: "codex", withExtension: "svg", subdirectory: "AgentMarks"))
        let rep = try bitmap(XCTUnwrap(NSImage(contentsOf: url)))
        // Sample inside the 24-point design, away from antialiased edges.
        func alpha(_ x: Int, _ y: Int) throws -> CGFloat {
            try XCTUnwrap(rep.colorAt(x: x * rep.pixelsWide / 24, y: y * rep.pixelsHigh / 24)).alphaComponent
        }
        XCTAssertLessThan(try alpha(11, 1), 0.2)
        XCTAssertLessThan(try alpha(12, 22), 0.2)
        XCTAssertGreaterThan(try alpha(2, 13), 0.8)
        XCTAssertGreaterThan(try alpha(21, 10), 0.8)
        XCTAssertGreaterThan(try alpha(11, 14), 0.8)
        XCTAssertLessThan(try alpha(9, 14), 0.3, "Chevron")
        XCTAssertLessThan(try alpha(14, 17), 0.3, "Underscore")
    }

    @MainActor
    func testMenuBarRendersEveryMarkerAndFrameInBothPalettes() throws {
        let group = QuotaGroup(id: "test", name: "Test", windows: [
            .fiveHours: try XCTUnwrap(QuotaWindow(used: 75, resetAt: Date(timeIntervalSince1970: 7_200))),
            .week: try XCTUnwrap(QuotaWindow(used: 45, resetAt: Date(timeIntervalSince1970: 432_000)))
        ])
        for palette in MenuPalette.allCases {
            for frame in MenuFrameShape.allCases {
                for reading in [group, nil] {
                    let images = PixelShape.allCases.map { shape in
                        render(.antigravity, group: reading, unread: false, palette: palette, shape: shape, frame: frame)
                    }
                    XCTAssertTrue(images.allSatisfy { $0.size == images[0].size && $0.isTemplate == (palette == .black) })
                    let representations = try images.map { try XCTUnwrap($0.tiffRepresentation) }
                    XCTAssertEqual(Set(representations).count, PixelShape.allCases.count)
                    for image in images {
                        try assertFrame(frame, in: image, hasProgress: reading != nil)
                    }
                }
            }
        }
    }

    @MainActor
    func testResetStatesAreDistinctInBothLanguagesAndAllMenuStyles() throws {
        let now = Date(timeIntervalSince1970: 1_900_000_000)
        let unknown = try XCTUnwrap(QuotaWindow(used: 41, resetAt: nil))
        let pending = try XCTUnwrap(QuotaWindow(used: 41, resetAt: now))
        let future = try XCTUnwrap(QuotaWindow(used: 41, resetAt: now.addingTimeInterval(5400)))
        let empty = try XCTUnwrap(QuotaWindow(used: 100, resetAt: nil))
        for locale in [AppLocale.english, .simplifiedChinese] {
            XCTAssertNil(MenuQuotaPanel.resetStatus(nil, at: now, locale: locale))
            XCTAssertNil(MenuQuotaPanel.resetStatus(future, at: now, locale: locale))
            XCTAssertEqual(MenuQuotaPanel.resetStatus(unknown, at: now, locale: locale)?.short,
                           locale == .english ? "Unknown" : "时间未知")
            XCTAssertEqual(MenuQuotaPanel.resetStatus(pending, at: now, locale: locale)?.short,
                           locale == .english ? "Pending" : "待确认")
        }
        for frame in MenuFrameShape.allCases {
            for palette in MenuPalette.allCases {
                for dark in [false, true] {
                    for shape in PixelShape.allCases {
                        let images = try [nil, unknown, pending, future, empty].map { (window: QuotaWindow?) -> Data in
                            let group = window.map { QuotaGroup(id: "q", name: "", windows: [.fiveHours: $0]) }
                            let glyph = MenuGlyph(agent: .codex, group: group, newsMark: nil, notice: nil)
                            return try XCTUnwrap(MenuGlyphImage.make([glyph], palette: palette, shape: shape, frame: frame,
                                now: now, dark: dark, motion: false, preferredPeriod: .fiveHours).tiffRepresentation)
                        }
                        XCTAssertEqual(Set(images).count, 5)
                    }
                }
            }
        }
    }

    @MainActor
    func testSeparateQuotaIconFitsTwoCellsIncludingTheNewsDot() throws {
        let now = Date(timeIntervalSince1970: 20)
        let window = try XCTUnwrap(QuotaWindow(used: 0, resetAt: nil))
        let layouts: [([QuotaPeriod], CGFloat)] = [([.month], 22), ([.fiveHours, .week, .month], 44)]
        for (periods, width) in layouts {
            let windows = Dictionary(uniqueKeysWithValues: periods.map { ($0, window) })
            let group = QuotaGroup(id: "test", name: "Test", windows: windows)
            let glyph = MenuGlyph(agent: .cursor, group: group, newsMark: .ticket, notice: nil)
            func image(arrival: Date?) -> NSImage {
                MenuGlyphImage.make([glyph], palette: .black, shape: .square, frame: .square,
                                    now: now, dark: false, motion: false, hiddenArrival: arrival, compact: true)
            }
            let quota = image(arrival: nil)
            XCTAssertEqual(quota.size, NSSize(width: width, height: 22))
            XCTAssertTrue(quota.isTemplate)
            let alert = image(arrival: now)
            XCTAssertEqual(alert.size, quota.size)
            XCTAssertFalse(alert.isTemplate)
            let rep = try bitmap(alert)
            let scale = CGFloat(rep.pixelsHigh) / alert.size.height
            let left = try XCTUnwrap(rep.colorAt(x: 0, y: rep.pixelsHigh / 2))
            XCTAssertGreaterThan(left.alphaComponent, 0.9)
            let dot = try XCTUnwrap(rep.colorAt(x: Int((width - 3) * scale), y: Int(4 * scale))?.usingColorSpace(.sRGB))
            XCTAssertGreaterThan(dot.redComponent, dot.greenComponent + 0.5)
        }
    }

    @MainActor
    func testQuotaRotationUsesOneCellPerAgentInBothLayouts() {
        let codex = MenuGlyph(agent: .codex, group: nil, newsMark: nil, notice: nil)
        let claude = MenuGlyph(agent: .claude, group: nil, newsMark: nil, notice: nil)
        func width(_ glyphs: [MenuGlyph], compact: Bool, period: QuotaPeriod? = nil) -> CGFloat {
            MenuGlyphImage.make(glyphs, palette: .black, shape: .square, frame: .square,
                                now: .now, dark: false, motion: false, compact: compact, preferredPeriod: period).size.width
        }
        XCTAssertEqual(width([codex, claude], compact: false), 137)
        XCTAssertEqual(width([codex], compact: true), 44)
        for period in [QuotaPeriod.fiveHours, .week] {
            XCTAssertEqual(codex.periods(compact: false, preferredPeriod: period), [period])
            XCTAssertEqual(codex.periods(compact: true, preferredPeriod: period), [period])
            XCTAssertEqual(width([codex, claude], compact: false, period: period), 89)
            XCTAssertEqual(width([codex], compact: true, period: period), 22)
        }
    }

    func testQuotaRotationKeepsMonthlyQuotaVisible() throws {
        let window = try XCTUnwrap(QuotaWindow(used: 0, resetAt: nil))
        let monthly = QuotaGroup(id: "monthly", name: "Monthly", windows: [.month: window])
        let glyph = MenuGlyph(agent: .grok, group: monthly, newsMark: nil, notice: nil)
        XCTAssertEqual(glyph.periods(compact: false, preferredPeriod: .fiveHours), [.month])
        XCTAssertEqual(glyph.periods(compact: true, preferredPeriod: .week), [.month])
        let mixed = QuotaGroup(id: "mixed", name: "Mixed", windows: [.fiveHours: window, .month: window])
        let cursor = MenuGlyph(agent: .cursor, group: mixed, newsMark: nil, notice: nil)
        XCTAssertEqual(cursor.periods(compact: false, preferredPeriod: .fiveHours), [.fiveHours])
        XCTAssertEqual(cursor.periods(compact: false, preferredPeriod: .week), [.month])
    }

    @MainActor
    func testCombinedSlotKeepsItsWidthAsVisibleAgentsAndNewsChange() throws {
        let codex = MenuGlyph(agent: .codex, group: nil, newsMark: nil, notice: nil)
        let claude = MenuGlyph(agent: .claude, group: nil, newsMark: nil, notice: nil)
        let now = Date(timeIntervalSince1970: 20)
        for period in [nil, QuotaPeriod.fiveHours, .week] {
            let count = codex.periods(compact: false, preferredPeriod: period).count
            let reserved = MenuGlyphImage.combinedWidth(periodCounts: [count, count], reservingNews: true)
            for glyphs in [[codex, claude], [codex], []] {
                for arrival in [nil, now] {
                    let image = MenuGlyphImage.make(glyphs, palette: .black, shape: .square, frame: .square,
                                                    now: now, dark: false, motion: false, hiddenArrival: arrival,
                                                    preferredPeriod: period, minimumWidth: reserved)
                    XCTAssertEqual(image.size.width, reserved)
                    if glyphs.count == 1 {
                        let rep = try bitmap(image)
                        XCTAssertEqual(try XCTUnwrap(rep.colorAt(x: 0, y: rep.pixelsHigh / 2)).alphaComponent, 0)
                        if arrival != nil {
                            let dot = try XCTUnwrap(rep.colorAt(x: rep.pixelsWide - Int(3 * CGFloat(rep.pixelsWide) / reserved),
                                                              y: rep.pixelsHigh / 2)?.usingColorSpace(.sRGB))
                            XCTAssertGreaterThan(dot.redComponent, dot.greenComponent + 0.5)
                        }
                    }
                }
            }
        }
    }

    @MainActor
    func testHiddenDotSpacingMotionAndExpiry() throws {
        let glyph = MenuGlyph(agent: .codex, group: nil, newsMark: nil, notice: nil)
        let start = Date(timeIntervalSince1970: 20)
        func image(_ age: Double, motion: Bool) -> NSImage {
            MenuGlyphImage.make([glyph], palette: .black, shape: .square, frame: .square,
                                now: start.addingTimeInterval(age), dark: false, motion: motion, hiddenArrival: start)
        }
        let resting = image(0, motion: false)
        XCTAssertFalse(resting.isTemplate)
        let glyphWidth = MenuGlyph.markWidth + CGFloat(glyph.periods(compact: false).count * 24)
        XCTAssertEqual(resting.size.width, glyphWidth - 3 + 2 + 6)
        let rep = try bitmap(resting)
        let scale = CGFloat(rep.pixelsWide) / resting.size.width
        let mid = rep.pixelsHigh / 2
        let rimEnd = Int((glyphWidth - 3) * scale)
        let dotStart = rimEnd + Int(2 * scale)
        XCTAssertGreaterThan(try XCTUnwrap(rep.colorAt(x: rimEnd - 1, y: mid)).alphaComponent, 0)
        for x in rimEnd..<dotStart {
            XCTAssertEqual(try XCTUnwrap(rep.colorAt(x: x, y: mid)).alphaComponent, 0)
        }
        XCTAssertGreaterThan(try XCTUnwrap(rep.colorAt(x: dotStart, y: mid)).alphaComponent, 0)
        let still = try XCTUnwrap(resting.tiffRepresentation)
        XCTAssertNotEqual(image(0.6, motion: true).tiffRepresentation, still)
        XCTAssertEqual(image(0.6, motion: false).tiffRepresentation, still)
        XCTAssertEqual(image(15.6, motion: true).tiffRepresentation, still)
    }

    private func assertFrame(_ frame: MenuFrameShape, in image: NSImage, hasProgress: Bool) throws {
        let rep = try bitmap(image)
        let scale = CGFloat(rep.pixelsHigh) / image.size.height
        func alpha(_ x: CGFloat, _ y: CGFloat) throws -> CGFloat {
            let color = try XCTUnwrap(rep.colorAt(x: Int((MenuGlyph.markWidth + x) * scale), y: Int(y * scale)))
            return color.alphaComponent
        }

        if frame == .square {
            XCTAssertGreaterThan(try alpha(1.5, 1.5), 0.2)
        } else {
            XCTAssertEqual(try alpha(1.5, 1.5), 0, accuracy: 0.01)
            XCTAssertGreaterThan(try alpha(11.5, 1.5), 0.18)
            if hasProgress {
                // The 25% progress arc covers the upper-right quarter.
                XCTAssertGreaterThan(try alpha(17.5, 4.5), 0.9)
                XCTAssertLessThan(try alpha(4.5, 4.5), 0.5)
            }
        }
    }

    @MainActor
    private func render(_ agent: Agent, group: QuotaGroup? = nil, unread: Bool, palette: MenuPalette,
                        second: Int = 0, motion: Bool = true, shape: PixelShape = .square,
                        frame: MenuFrameShape = .square) -> NSImage {
        let glyph = MenuGlyph(agent: agent, group: group, newsMark: unread ? .ticket : nil, notice: nil)
        return MenuGlyphImage.make([glyph], palette: palette, shape: shape, frame: frame,
                                   now: Date(timeIntervalSince1970: Double(second)), dark: false, motion: motion)
    }

    private func bitmap(_ image: NSImage) throws -> NSBitmapImageRep {
        try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(image.tiffRepresentation)))
    }
}
