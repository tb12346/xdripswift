import Foundation
import AttentionReplayCore

umask(0o077)

// Historical reports never print readings to stdout or write outside PrivateHealthData.
func privateFile(_ path: String) throws -> URL {
    let url = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
    guard url.pathComponents.contains("PrivateHealthData") else { throw ReplayError.invalidDataset }
    let git = Process()
    git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    git.arguments = ["-C", url.deletingLastPathComponent().path, "check-ignore", "--quiet", "--", url.path]
    git.standardOutput = FileHandle.nullDevice; git.standardError = FileHandle.nullDevice
    try git.run(); git.waitUntilExit()
    // Tracked files do not pass check-ignore. A folder name alone is not a privacy boundary.
    guard git.terminationStatus == 0 else { throw ReplayError.invalidDataset }
    return url
}

do {
    let args = Array(CommandLine.arguments.dropFirst())
    switch args.first {
    case "frozen-policy" where args.count == 1:
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        print(String(decoding: try encoder.encode(Policy.reassessmentCandidates[0]), as: UTF8.self))
    case "synthetic":
        let report = try Replay.report(Scenarios.all, title: "Synthetic attention-policy comparison")
        if args.count == 2 {
            try report.write(to: URL(fileURLWithPath: args[1]), atomically: true, encoding: .utf8)
            print("Synthetic comparison written. No personal data was accessed.")
        } else { print(report) }
    case "history" where args.count == 3, "audit" where args.count == 3, "audit-reassessment" where args.count == 3:
        let input = try privateFile(args[1]), output = try privateFile(args[2])
        guard input != output, !FileManager.default.fileExists(atPath: output.path) else { throw ReplayError.invalidDataset }
        let raw = try Data(contentsOf: input)
        guard raw.count <= 25_000_000 else { throw ReplayError.invalidDataset }
        let data = try JSONDecoder().decode(Dataset.self, from: raw)
        let result: Data
        if args[0].hasPrefix("audit") {
            struct Run: Encodable { let policy: Policy; let baseline: Bool; let rows: [Evaluation] }
            var runs: [String: Run] = [:]
            let policies = Policy.candidates + (args[0] == "audit-reassessment" ? Policy.reassessmentCandidates : [])
            for p in policies {
                runs[p.name] = Run(policy: p, baseline: false, rows: try Replay.run(data, policy: p).rows)
            }
            let p = Policy.candidates[0]
            runs["fixed-baseline"] = Run(policy: p, baseline: true, rows: try Replay.run(data, policy: p, baseline: true).rows)
            let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
            result = try encoder.encode(runs)
        } else {
            let scenario = Scenario(name: "local-history", expectation: "Unlabelled historical observations: no assumed treatment or attention ground truth.", data: data)
            result = Data(try Replay.report([scenario], title: "Private historical attention-policy comparison").utf8)
        }
        try result.write(to: output, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: output.path)
        print("Private comparison written locally. No data or credentials printed or uploaded.")
    default:
        print("""
        Shadow-only Attention replay. No app, simulator, notifications or dosing.
          attention-replay synthetic [report.md]
          attention-replay history PrivateHealthData/input.json PrivateHealthData/report.md
          attention-replay audit PrivateHealthData/input.json PrivateHealthData/audit.json
          attention-replay audit-reassessment PrivateHealthData/input.json PrivateHealthData/comparison.json
        Historical input and report must stay in the Git-ignored private directory.
        """)
    }
} catch {
    // Errors can contain file names, raw decoding values or credentials. Do not print them.
    FileHandle.standardError.write(Data("Replay failed: check schema, conflicting observations, private paths, and output permissions. No partial result accepted.\n".utf8))
    exit(1)
}
