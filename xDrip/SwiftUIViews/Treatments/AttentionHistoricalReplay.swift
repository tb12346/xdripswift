import Foundation

/// Local, in-memory CSV preview only. Files and individual readings are not retained.
enum AttentionHistoricalReplay {
    struct Summary: Equatable {
        let rows: Int
        let contextRows: Int
        let unknownRows: Int
    }
    struct Session {
        let summary: Summary
        fileprivate let samples: [(Date, Double)]
        func replay(candidateFloor: Double, notifyFloor: Double, rise: Double) -> [AttentionEpisodeDecision] {
            var prior: Double?, open = false
            return samples.sorted { $0.0 < $1.0 }.compactMap { sample in
                let glucose = sample.1
                let delta = glucose - (prior ?? glucose); defer { prior = glucose }
                open = open || (glucose >= candidateFloor && delta >= rise)
                guard open else { return nil }
                return glucose >= notifyFloor ? .notify : .quiet
            }
        }
    }
    static func preview(_ text: String) -> Session? {
        let lines = text.split(whereSeparator: \.isNewline)
        guard let header = lines.first?.lowercased(), header == "timestamp,glucose_mgdl,recorded_context" else { return nil }
        var rows = 0, context = 0, samples: [(Date, Double)] = []
        let formatter = ISO8601DateFormatter()
        for line in lines.dropFirst() {
            let fields = line.split(separator: ",", omittingEmptySubsequences: false)
            guard fields.count == 3, let date = formatter.date(from: String(fields[0])), let glucose = Double(fields[1]), glucose.isFinite else { return nil }
            rows += 1
            samples.append((date, glucose))
            if !fields[2].trimmingCharacters(in: .whitespaces).isEmpty { context += 1 }
        }
        return rows > 0 ? .init(summary: .init(rows: rows, contextRows: context, unknownRows: rows - context), samples: samples) : nil
    }

    /// Converts the dedicated read-only Nightscout download into the same local
    /// replay shape as a CSV. No downloaded readings are written to disk.
    static func preview(_ readings: [AttentionReadOnlyNightscout.ReplayReading]) -> Session? {
        guard !readings.isEmpty else { return nil }
        let samples = readings.map { ($0.timestamp, $0.glucoseMgdl) }
        return .init(
            summary: .init(rows: samples.count, contextRows: 0, unknownRows: samples.count),
            samples: samples
        )
    }
}
