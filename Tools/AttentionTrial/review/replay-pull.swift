import Foundation

// Local-only replay of a pulled Attention Trial container through the frozen C-v1 engine.
// Reads: <pull>/Library/Application Support/AttentionShadow/session-v1.json plus readings/insulin CSVs exported by review-phone.sh.
// Writes nothing; prints a summary without glucose values.

struct Stored: Codable { var reading: Reading?; var context: Context?; var tick: Double? }
struct Payload: Codable { var version: Int; var policyID: String; var events: [Stored] }

let args = CommandLine.arguments
let pull = URL(fileURLWithPath: args[1])
let policy = Policy.reassessmentCandidates[0]
let fmt = DateFormatter(); fmt.dateFormat = "EEE dd MMM HH:mm"
func t(_ s: Double) -> String { fmt.string(from: Date(timeIntervalSince1970: s)) }

func summarise(_ title: String, _ rows: [Evaluation]) {
    let prompts = rows.filter { $0.decision.isPrompt }
    let resolves = rows.filter { $0.decision == .resolve }
    let episodes = Set(rows.compactMap(\.episode))
    print("\n== \(title)")
    print("decisions: \(rows.count) · episodes: \(episodes.count) · prompts: \(prompts.count) (notify \(prompts.filter { $0.decision == .notify }.count), escalate \(prompts.filter { $0.decision == .escalate }.count)) · resolves: \(resolves.count)")
    var byDay: [String: Int] = [:]
    let day = DateFormatter(); day.dateFormat = "EEE dd MMM"
    for p in prompts { byDay[day.string(from: Date(timeIntervalSince1970: p.at)), default: 0] += 1 }
    print("prompts per day: " + byDay.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ", "))
    for p in prompts {
        print("  \(t(p.at))  ep \(p.episode.map(String.init) ?? "-")  \(p.decision.rawValue)  \(p.reason)  ctx=\(p.context.map(\.rawValue).joined(separator: "+"))")
    }
    var reasons: [String: Int] = [:]
    for r in rows { reasons[r.reason, default: 0] += 1 }
    print("reasons: " + reasons.sorted { $0.value > $1.value }.prefix(12).map { "\($0.key)=\($0.value)" }.joined(separator: ", "))
}

// 1. What the phone actually saw: replay the journal exactly as the runtime does.
let journal = try JSONDecoder().decode(Payload.self, from: Data(contentsOf: pull.appendingPathComponent("Library/Application Support/AttentionShadow/session-v1.json")))
var engine = try Engine(policy: policy)
var rows: [Evaluation] = []
for e in journal.events {
    let ev: Event? = e.reading.map(Event.reading) ?? e.context.map(Event.context) ?? e.tick.map(Event.tick)
    if let ev { rows.append(engine.process(ev)) }
}
summarise("Journal replay (what the phone's engine actually saw) · \(journal.events.count) events", rows)

// 2. If it had run continuously: every stored reading, received on time, plus insulin records.
let csv = try String(contentsOf: URL(fileURLWithPath: args[2]), encoding: .utf8)
var readings: [Reading] = []
for line in csv.split(whereSeparator: \.isNewline) {
    let f = line.split(separator: ","); guard f.count == 2, let s = Double(f[0]), let g = Double(f[1]), g > 0 else { continue }
    readings.append(Reading(s, g))
}
let tcsv = try String(contentsOf: URL(fileURLWithPath: args[3]), encoding: .utf8)
var contexts: [Context] = []
for line in tcsv.split(whereSeparator: \.isNewline) {
    let f = line.split(separator: ","); guard f.count == 3, let s = Double(f[1]) else { continue }
    contexts.append(Context(id: "insulin:\(f[0])", kind: .recordedInsulin, occurredAt: s, retracted: f[2] == "1"))
}
readings.sort { $0.observedAt < $1.observedAt }
let gap = Double(10 * 24 * 3600)
var segments: [[Reading]] = [[]]
for r in readings {
    if let last = segments[segments.count - 1].last, r.observedAt - last.observedAt > gap { segments.append([]) }
    segments[segments.count - 1].append(r)
}
for seg in segments where !seg.isEmpty {
    let lo = seg.first!.observedAt, hi = seg.last!.observedAt
    let ctx = contexts.filter { $0.occurredAt >= lo - 86400 && $0.occurredAt <= hi }
    let result = try Replay.run(Dataset(readings: seg, contexts: ctx), policy: policy)
    summarise("Continuous replay \(t(lo)) → \(t(hi)) · \(seg.count) readings, \(ctx.count) insulin records, \(result.gapCount) CGM gaps", result.rows)
}
