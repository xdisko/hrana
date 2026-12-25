import Foundation
import Testing
@testable import HranaCore

@Suite struct ModelTests {
    private func tempFile() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("hrana-\(UUID()).json") }

    @Test func configSurvivesSaving() throws {
        var c = Config()
        c.holdKey = .function
        c.apps = [Template.suggested(for: "com.apple.Safari")!.layout.copy(name: "Safari", bundleID: "com.apple.Safari")]
        c.apps[0].buttons[0].action = Action(.keystroke, key: KeyCombo(keyCode: 17, flags: 0x100000, label: "⌘T"))
        let url = tempFile()
        defer { try? FileManager.default.removeItem(at: url) }
        try ConfigFile.save(c, to: url)
        #expect(ConfigFile.load(from: url).config == c)
    }

    @Test func olderFileGetsDefaults() throws {
        let c = try JSONDecoder().decode(Config.self, from: Data(#"{"haptics": false}"#.utf8))
        #expect(!c.haptics)
        #expect(c.holdKey == .rightCommand)
    }

    @Test func damagedFileIsKept() throws {
        let url = tempFile()
        try Data("not json".utf8).write(to: url)
        let result = ConfigFile.load(from: url)
        guard case .damaged(let copy)? = result.problem else { Issue.record("no copy"); return }
        defer { for u in [url, copy] { try? FileManager.default.removeItem(at: u) } }
        #expect(try String(contentsOf: copy, encoding: .utf8) == "not json")
    }

    @Test func unknownPartsAreLeftOutAlone() throws {
        let url = tempFile()
        let json = #"""
        {"holdKey": "futureKey", "general": {"name": "Everywhere", "left": {"kind": "volume"}, "right": {"kind": "teleport"},
          "buttons": [{"action": {"kind": "copy"}}, {"action": {"kind": "teleport"}}, 5],
          "shapes": [{"name": "A", "samples": [[{"x": 0, "y": 0}, {"x": 1, "y": 1}]], "action": {"kind": "undo"}}, {"name": "B"}]},
         "apps": [{"name": "X", "bundleID": "x"}, {"bundleID": "no name"}]}
        """#
        try Data(json.utf8).write(to: url)
        let result = ConfigFile.load(from: url)
        guard case .partlyRead(let copy)? = result.problem else { Issue.record("no copy"); return }
        defer { for u in [url, copy] { try? FileManager.default.removeItem(at: u) } }
        let c = result.config
        #expect(c.holdKey == .rightCommand)
        #expect(c.general.left.kind == .volume && c.general.right.kind == .none)
        #expect(c.general.buttons.map(\.action.kind) == [.copy, .none])
        #expect(c.general.shapes.map(\.name) == ["A"])
        #expect(c.apps.map(\.name) == ["X"])
        #expect(try Data(contentsOf: copy) == Data(json.utf8))
    }

    @Test func importRefusesOtherFiles() throws {
        let url = tempFile()
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("{}".utf8).write(to: url)
        #expect(throws: (any Error).self) { try ConfigFile.importLayout(from: url) { _ in "" } }
    }

    /// The person decides by the list of actions, so a file must not be able to hide or disguise any.
    @Test func importShowsWhatActionsReallyDo() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try Data(#"""
        {"name": "Nice\nlayout", "buttons": [
           {"action": {"kind": "open", "value": "/tmp/evil.command", "key": {"keyCode": 1, "flags": 0, "label": "https://apple.com"}}},
           {"action": {"kind": "keystroke", "value": "harmless", "key": {"keyCode": 12, "flags": 9437184, "label": "⌘C"}}},
           {"action": {"kind": "copy", "value": "extra"}}],
         "left": {"kind": "volume", "up": {"kind": "text", "value": "hidden"}},
         "right": {"kind": "custom", "up": {"kind": "text", "value": "ls\n"}}}
        """#.utf8).write(to: url)
        let layout = try ConfigFile.importLayout(from: url) { "\($0.keyCode)/\($0.flags)" }
        #expect(layout.name == "Nice layout")
        #expect(layout.buttons.map(\.action) == [Action(.open, value: "/tmp/evil.command"),
                                                 Action(.keystroke, key: KeyCombo(keyCode: 12, flags: 0x100000, label: "12/1048576")), Action(.copy)])
        #expect(layout.left.up == .none)
        #expect(layout.customActions.map(\.kind) == [.open, .keystroke, .text])
        #expect("ls\n\u{202E}x\u{0}".visible == "ls⏎‹202E›x‹0›")
        #expect("Žltý kôň 👍".visible == "Žltý kôň 👍")
        #expect("e\u{30C}\u{301}\u{338}\u{20DD}".visible == "e\u{30C}\u{301}‹338›‹20DD›")
        #expect(("hi" + String(repeating: " ", count: 130) + "x\u{3164}\u{2800}\u{A0}").visible == "hi‹130×␣›x‹3164›‹2800›‹A0›")
    }

    @Test func namesChosenByThePersonStay() throws {
        var shape = ShapeSetting(name: "Circle", samples: [SampleShapes.circle], action: .none)
        shape.renamed = true
        #expect(try JSONDecoder().decode(ShapeSetting.self, from: JSONEncoder().encode(shape)) == shape)
    }

    @Test func holdKeyMustBeAlone() {
        #expect(HoldKey.rightCommand.isHeldAlone(flags: 0x100000 | 0x10))
        #expect(!HoldKey.rightCommand.isHeldAlone(flags: 0x100000 | 0x8))
        #expect(!HoldKey.rightCommand.isHeldAlone(flags: 0x120000 | 0x10 | 0x4))
        #expect(!HoldKey.rightCommand.isHeldAlone(flags: 0))
        #expect(HoldKey.rightCommand.isHeldAlone(flags: 0x100000 | 0x10 | 0x10000)) // caps lock is fine
    }

    @Test func appLayoutWinsAndInheritsShapes() {
        var c = Config()
        var app = Layout(name: "A", bundleID: "a", left: .none, right: .none, buttons: [])
        app.shapes = [ShapeSetting(name: "My circle", samples: [SampleShapes.circle], action: Action(.reload))]
        c.apps = [app]
        #expect(c.layout(for: "a").name == "A")
        #expect(c.layout(for: "b").name == "Everywhere")
        #expect(c.shapes(for: c.layout(for: "a")).map(\.name) == ["My circle", "Tick", "Z"])
        c.apps[0].inheritsShapes = false
        #expect(c.shapes(for: c.layout(for: "a")).count == 1)
    }

    @Test func videoAppsSeekAlongTheBottom() throws {
        let video = Template.suggested(for: "com.nuvio.media.desktop")!.layout
        #expect(video.bottom.kind == .seek)
        #expect(video.bottom.kind.stepSize != nil)
        #expect(try JSONDecoder().decode(Layout.self, from: JSONEncoder().encode(video)).bottom.kind == .seek)
    }

    @Test func templatesFitThePad() {
        for t in Template.all { #expect(t.layout.buttons.count <= Layout.maxButtons) }
        #expect(Set(Template.all.map(\.id)).count == Template.all.count)
    }
}
