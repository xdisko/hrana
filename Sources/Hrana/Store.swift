import Foundation
import HranaCore
import Combine

@MainActor
final class Store: ObservableObject {
    @Published var config: Config { didSet { if config != oldValue { scheduleSave() } } }
    @Published var problem: String?

    private let url: URL?
    /// The file on disk could not be read or copied; writing would destroy it.
    private var readOnly = false
    private var pendingSave: DispatchWorkItem?

    /// With no file the settings live only in memory.
    init(url: URL?) {
        self.url = url
        guard let url else { config = Config(); return }
        let loaded = ConfigFile.load(from: url)
        config = loaded.config
        switch loaded.problem {
        case .partlyRead(let copy):
            problem = String(localized: "Some settings could not be read. The others are in use. The original file was kept as \(copy.lastPathComponent).")
        case .damaged(let copy):
            problem = String(localized: "The settings could not be read, so you are starting with the defaults. The original file was kept as \(copy.lastPathComponent).")
        case .stuck:
            readOnly = true
            problem = String(localized: "The settings file cannot be read. To protect it, changes are not being saved. Check the permissions of the folder Application Support/Hrana and restart Hrana.")
        case nil: break
        }
    }

    static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Hrana/config.json")
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.saveNow() } }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        guard let url, !readOnly else { return }
        do { try ConfigFile.save(config, to: url) } catch {
            problem = String(localized: "The settings could not be saved: \(error.localizedDescription)")
        }
    }
}
