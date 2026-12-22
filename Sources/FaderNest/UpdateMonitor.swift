import Foundation
import Observation

enum UpdateCheck: Equatable {
    case current
    case available(PublishedRelease)
    case none
    case failed
}

@MainActor
@Observable
final class UpdateMonitor {
    static let releasesPage = URL(string: "https://github.com/Davin-X/FaderNest/releases")!
    static let day: TimeInterval = 86_400

    private let defaults: UserDefaults
    private let installed: String
    private let fetch: @Sendable (String) async -> UpdateCheck
    @ObservationIgnored private var request: Task<UpdateCheck, Never>?
    @ObservationIgnored private var scheduler: NSBackgroundActivityScheduler?
    private(set) var available: PublishedRelease?

    var automatic: Bool {
        didSet {
            defaults.set(automatic, forKey: "automaticUpdates")
            if automatic { start() } else { stop() }
        }
    }

    init(defaults: UserDefaults = .standard,
         installed: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0",
         fetch: @escaping @Sendable (String) async -> UpdateCheck = UpdateMonitor.fetch) {
        self.defaults = defaults
        self.installed = installed
        self.fetch = fetch
        automatic = defaults.object(forKey: "automaticUpdates") as? Bool ?? true
    }

    // The system coalesces one daily background wakeup; the date gate keeps it to one request per day.
    func start() {
        stop()
        let scheduler = NSBackgroundActivityScheduler(identifier: "com.fadernest.app.update-check")
        scheduler.repeats = true
        scheduler.interval = Self.day
        scheduler.tolerance = 3600
        self.scheduler = scheduler
        scheduler.schedule { [weak self] completion in
            Task { @MainActor in
                await self?.checkIfDue()
                completion(.finished)
            }
        }
        Task { await checkIfDue() }
    }

    func stop() {
        scheduler?.invalidate()
        scheduler = nil
    }

    // At most one automatic check per day while the app runs; manual checks bypass the schedule.
    func checkIfDue(now: Date = Date()) async {
        guard automatic else { return }
        if let last = defaults.object(forKey: "lastUpdateAttempt") as? Date,
           last <= now, now.timeIntervalSince(last) < Self.day { return }
        _ = await check(now: now)
    }

    func check(now: Date = Date()) async -> UpdateCheck {
        if let request { return await request.value }
        let task = Task { [fetch, installed] in await fetch(installed) }
        request = task
        let result = await task.value
        request = nil
        if result != .failed { defaults.set(now, forKey: "lastUpdateAttempt") }
        switch result {
        case .available(let release): available = release
        case .current, .none: available = nil
        case .failed: break // Keep the last successful answer while offline.
        }
        return result
    }

    nonisolated static func fetch(installed: String) async -> UpdateCheck {
        let url = URL(string: "https://api.github.com/repos/Davin-X/FaderNest/releases?per_page=10")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("FaderNest/\(installed)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request) else { return .failed }
        switch (response as? HTTPURLResponse)?.statusCode {
        case 404: return .none
        case 200:
            guard let published = try? JSONDecoder().decode([PublishedRelease].self, from: data) else { return .failed }
            return evaluate(published, installed: installed)
        default: return .failed
        }
    }

    nonisolated static func evaluate(_ releases: [PublishedRelease], installed: String) -> UpdateCheck {
        guard let latest = PublishedRelease.newest(in: releases) else { return .none }
        return latest.version.compare(installed, options: .numeric) == .orderedDescending
            ? .available(latest) : .current
    }
}
