import Foundation

enum LimitPeriod: Int, CaseIterable, Sendable {
    case fiveHours = 300
    case week = 10_080
}

struct LimitReading: Sendable {
    let date: Date
    let usedPercent: Double
    let resetsAt: Date?
}

struct UsageSnapshot: Sendable {
    var days: [Date: Int] = [:]
    var latest: Date?
    var limits: [LimitPeriod: LimitReading] = [:]
    var hasReadableSource = false
}

actor UsageReader {
    static var localRoot: URL {
        ProcessInfo.processInfo.environment["CODEX_HOME"].map {
            URL(fileURLWithPath: $0, isDirectory: true)
        } ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
    }

    private struct Event: Decodable {
        struct Payload: Decodable {
            struct Info: Decodable {
                struct Total: Decodable {
                    let total_tokens: Int
                }
                let total_token_usage: Total
            }
            struct Limits: Decodable {
                struct Window: Decodable {
                    let used_percent: Double
                    let window_minutes: Int?
                    let resets_at: Double?
                }
                let limit_id: String?
                let primary: Window?
                let secondary: Window?
            }
            let type: String
            let info: Info?
            let rate_limits: Limits?

            private enum CodingKeys: String, CodingKey {
                case type, info, rate_limits
            }

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                type = try container.decode(String.self, forKey: .type)
                info = try? container.decode(Info.self, forKey: .info)
                rate_limits = try? container.decode(Limits.self, forKey: .rate_limits)
            }
        }
        let timestamp: String
        let type: String
        let payload: Payload
    }

    private struct FileStamp: Equatable {
        let size: Int
        let modified: Date
    }

    private struct Record {
        let date: Date
        let tokens: Int
    }

    private struct CachedFile {
        let stamp: FileStamp
        let contents: Rollout
    }

    private struct Rollout {
        var records: [Record] = []
        var limits: [LimitPeriod: LimitReading] = [:]
    }

    private var files: [String: CachedFile] = [:]
    private let decoder = JSONDecoder()
    private let tokenMarker = Data("\"token_count\"".utf8)
    private let timestamp = ISO8601DateFormatter()
    private let wholeSeconds = ISO8601DateFormatter()
    private let root: URL

    init(root: URL) {
        self.root = root
        timestamp.formatOptions.insert(.withFractionalSeconds)
    }

    func snapshot(calendar: Calendar) -> UsageSnapshot {
        let manager = FileManager.default
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        var nextFiles: [String: CachedFile] = [:]
        var snapshot = UsageSnapshot()

        for folder in ["sessions", "archived_sessions"] {
            let directory = root.appendingPathComponent(folder, isDirectory: true)
            guard (try? manager.contentsOfDirectory(atPath: directory.path)) != nil,
                  let urls = manager.enumerator(at: directory, includingPropertiesForKeys: Array(keys),
                                                options: [.skipsHiddenFiles]) else { continue }
            snapshot.hasReadableSource = true

            for case let url as URL in urls where url.pathExtension == "jsonl" {
                guard let values = try? url.resourceValues(forKeys: keys),
                      values.isRegularFile == true,
                      let size = values.fileSize,
                      let modified = values.contentModificationDate else { continue }
                let stamp = FileStamp(size: size, modified: modified)
                let id = url.lastPathComponent
                // A rollout can appear in both folders while it is being archived.
                if nextFiles[id] != nil { continue }
                if let cached = files[id], cached.stamp == stamp {
                    nextFiles[id] = cached
                } else if let contents = read(url) {
                    nextFiles[id] = CachedFile(stamp: stamp, contents: contents)
                } else {
                    nextFiles[id] = files[id]
                }
            }
        }

        files = nextFiles
        for file in files.values {
            for (period, reading) in file.contents.limits {
                if snapshot.limits[period].map({ reading.date >= $0.date }) ?? true {
                    snapshot.limits[period] = reading
                }
            }
            for record in file.contents.records {
                snapshot.days[calendar.startOfDay(for: record.date), default: 0] += record.tokens
                if snapshot.latest.map({ record.date > $0 }) ?? true {
                    snapshot.latest = record.date
                }
            }
        }
        return snapshot
    }

    private func read(_ url: URL) -> Rollout? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        var previous = 0
        var rollout = Rollout()
        for line in data.split(separator: 10) {
            guard line.range(of: tokenMarker) != nil,
                  let event = try? decoder.decode(Event.self, from: Data(line)),
                  event.type == "event_msg", event.payload.type == "token_count",
                  let date = timestamp.date(from: event.timestamp) ?? wholeSeconds.date(from: event.timestamp)
            else { continue }

            if let limits = event.payload.rate_limits, limits.limit_id == nil || limits.limit_id == "codex" {
                for case let window? in [limits.primary, limits.secondary] {
                    guard let minutes = window.window_minutes,
                          let period = LimitPeriod(rawValue: minutes),
                          rollout.limits[period].map({ date >= $0.date }) ?? true else { continue }
                    rollout.limits[period] = LimitReading(date: date, usedPercent: window.used_percent,
                                                         resetsAt: window.resets_at.map(Date.init(timeIntervalSince1970:)))
                }
            }

            guard let total = event.payload.info?.total_token_usage.total_tokens, total >= 0 else { continue }
            let increase = total >= previous ? total - previous : total
            previous = total
            if increase > 0 {
                rollout.records.append(Record(date: date, tokens: increase))
            }
        }
        return rollout
    }
}
