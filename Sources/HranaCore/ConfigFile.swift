import Foundation

public enum ConfigFile {
    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }
    public enum Problem: Equatable {
        /// Some parts were unknown and left out; the whole file is in the copy.
        case partlyRead(copy: URL)
        /// Nothing could be read; defaults are used and the file is in the copy.
        case damaged(copy: URL)
        /// The file could not be read or set aside, so it must not be overwritten.
        case stuck
    }

    /// Reads the settings. A file that cannot be read completely is kept as a copy, never lost.
    public static func load(from url: URL) -> (config: Config, problem: Problem?) {
        guard FileManager.default.fileExists(atPath: url.path) else { return (Config(), nil) }
        guard let data = try? Data(contentsOf: url) else { return (Config(), .stuck) }
        let losses = Losses()
        let decoder = JSONDecoder()
        decoder.userInfo[Losses.key] = losses
        let config = try? decoder.decode(Config.self, from: data)
        if let config, losses.count == 0 { return (config, nil) }

        let stamp = "\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(4))"
        let copy = url.deletingPathExtension().appendingPathExtension("damaged-\(stamp).json")
        do { try FileManager.default.copyItem(at: url, to: copy) } catch { return (config ?? Config(), .stuck) }
        return config.map { ($0, .partlyRead(copy: copy)) } ?? (Config(), .damaged(copy: copy))
    }
    public static func save(_ config: Config, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(config).write(to: url, options: .atomic)
    }
    public static func exportLayout(_ layout: Layout, to url: URL) throws {
        try encoder.encode(layout).write(to: url, options: .atomic)
    }
    /// `label` names a shortcut on this keyboard.
    public static func importLayout(from url: URL, label: (KeyCombo) -> String) throws -> Layout {
        try JSONDecoder().decode(Layout.self, from: Data(contentsOf: url)).cleaned(label: label)
    }
}
