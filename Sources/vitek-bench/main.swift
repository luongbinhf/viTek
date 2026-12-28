#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import Foundation
import VitekEngine
import VitekSession

// Measures per-keystroke latency through InputSession using the real host character path
// (`automaticallyDetectsMethod: true`, spaces/punctuation sent as `.character`).
// Uses CLOCK_THREAD_CPUTIME_ID to stay immune to shared CI host noise and exits non-zero
// if the p99 budget (50 µs/key) is exceeded.

let telex = """
    Tooi yeeu tieengs Vieetj Nam. Hoom nay trowif ddepj quas, chungs tooi ddi dao quanh Hoof Guowm \
    vaf uoongs caf phee suwax ddas. Nguwowif Vieetj Nam raast hieeus khachs vaf thaan thieenj. \
    Ddaay laf mootj ddoanj vawn banr ddeer ddo toocs ddooj cuar booj gox: tieengs, nguwowif, khuyeenr, \
    nghieeng, quyeetj, giuwax, chuyeenj, thuowr, khoarng, ddwowcj. server express github test reset \
    vieetjj aaa ddd wwow tieengss Truwowngf Ddaij hocj Baachs khoa Haf Nooij.
    """
let vni = "Tie6ng1 Vie65t ra6t1 hay. Truo7ng72 dda5i ho5c, nguo7i72 Vie65t Nam, khuye6n3 khi1ch1."

var keys: [Character] = []
for _ in 0..<60 { keys.append(contentsOf: telex) }
for _ in 0..<60 { keys.append(contentsOf: vni) }
var seed: UInt64 = 0x5EED
let alphabet = Array("abcdefghijklmnopqrstuvwxyz      .,sfrxjwaeod")
for _ in 0..<20_000 {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    keys.append(alphabet[Int(seed >> 33) % alphabet.count])
}

@inline(__always)
func threadCPUNanoseconds() -> UInt64 {
    var ts = timespec()
    clock_gettime(CLOCK_THREAD_CPUTIME_ID, &ts)
    return UInt64(ts.tv_sec) &* 1_000_000_000 &+ UInt64(ts.tv_nsec)
}

func runPass(label: String, keys: [Character], autoNormalizeTeencode: Bool, shortcuts: Shortcuts) -> Double {
    var session = InputSession(
        engine: VitekEngine(options: EngineOptions(automaticallyDetectsMethod: true)),
        shortcuts: shortcuts,
        autoNormalizeTeencode: autoNormalizeTeencode
    )
    // Warm up lazy static tables before timing
    for ch in "Tooi yeeu tieengs Vieetj " { _ = session.handle(.character(ch)) }

    var samples: [Double] = []
    samples.reserveCapacity(keys.count)
    var sink = 0
    for key in keys {
        let t0 = threadCPUNanoseconds()
        let output = session.handle(.character(key))
        let elapsed = threadCPUNanoseconds() &- t0
        samples.append(Double(elapsed) / 1_000.0)
        sink &+= output.commands.count
    }
    if sink == -1 { print(sink) }

    let sorted = samples.sorted()
    func percentile(_ p: Double) -> Double { sorted[min(sorted.count - 1, Int(Double(sorted.count) * p))] }
    let mean = sorted.reduce(0, +) / Double(sorted.count)
    let p50 = percentile(0.50)
    let p99 = percentile(0.99)
    print("[\(label)] keys: \(sorted.count)  mean: \(String(format: "%.2f", mean)) µs  p50: \(String(format: "%.2f", p50)) µs  p99: \(String(format: "%.2f", p99)) µs  max: \(String(format: "%.2f", sorted.last!)) µs")
    return p99
}

let sampleShortcuts = Shortcuts([
    "ko": "không", "vn": "Việt Nam", "hn": "Hà Nội", "hcm": "TP. Hồ Chí Minh",
    "ttco": "Trân trọng cảm ơn,", "mdlink": "[{{cursor}}](https://example.com)",
])

let p99Default = runPass(label: "default+autoDetect", keys: keys, autoNormalizeTeencode: false, shortcuts: sampleShortcuts)
let p99Teencode = runPass(label: "teencode+autoDetect", keys: keys, autoNormalizeTeencode: true, shortcuts: sampleShortcuts)

// Also verify optimized `:shortcode` and `candidateExpansions` micro-costs
let shortStart = threadCPUNanoseconds()
for _ in 0..<2_000 {
    _ = WordPrediction.suggest(context: "Xin chào :cuoi", prefix: "")
}
let shortcodeAvgUs = Double(threadCPUNanoseconds() &- shortStart) / 2_000_000.0

var bigTable: [String: String] = [:]
for i in 0..<1_000 { bigTable["pre\(i)"] = "expansion \(i)" }
let bigShortcuts = Shortcuts(bigTable)
let scStart = threadCPUNanoseconds()
for _ in 0..<2_000 {
    _ = bigShortcuts.candidateExpansions(forPrefix: "pre", limit: 2)
}
let scAvgUs = Double(threadCPUNanoseconds() &- scStart) / 2_000_000.0
print(String(format: "[micro] :shortcode avg: %.2f µs  candidateExpansions(1000) avg: %.2f µs", shortcodeAvgUs, scAvgUs))

func writeStderr(_ message: String) {
    FileHandle.standardError.write(Data(message.utf8))
}

let budgetUs = 50.0
let shortcodeBudgetUs = 25.0
let shortcutPrefixBudgetUs = 25.0
if p99Default < budgetUs && p99Teencode < budgetUs
    && shortcodeAvgUs < shortcodeBudgetUs && scAvgUs < shortcutPrefixBudgetUs {
    print("within the 50 µs p99 CPU budget (micro: shortcode < \(Int(shortcodeBudgetUs)) µs, candidateExpansions < \(Int(shortcutPrefixBudgetUs)) µs)")
} else {
    writeStderr("OVER CPU budget (default p99=\(p99Default) µs, teencode p99=\(p99Teencode) µs, shortcode=\(shortcodeAvgUs) µs, candidateExpansions=\(scAvgUs) µs)\n")
    exit(1)
}
