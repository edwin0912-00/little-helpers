import Foundation

@main struct KidsDemo {
    static func main() {
        let cal = Calendar(identifier: .gregorian)
        func makeDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int) -> Date {
            var c = DateComponents()
            c.year = y; c.month = m; c.day = d; c.hour = h; c.minute = min
            return cal.date(from: c)!
        }

        let rules: [String: Any] = [
            "weekday": ["limit": 45, "sleep": "21:00", "wake": "07:00"],
            "weekend": ["limit": 90, "sleep": "22:00", "wake": "08:00"],
        ]

        let cases: [(String, Date, Double)] = [
            ("Tue 16:30 · 20m used (open)",         makeDate(2026, 12, 15, 16, 30), 20),
            ("Tue 17:10 · 42m used (5m warning)",   makeDate(2026, 12, 15, 17, 10), 42),
            ("Tue 17:15 · 45m used (daily limit)",  makeDate(2026, 12, 15, 17, 15), 45),
            ("Tue 20:52 · 15m used (bedtime warn)", makeDate(2026, 12, 15, 20, 52), 15),
            ("Tue 21:05 · 15m used (bedtime lock)", makeDate(2026, 12, 15, 21, 5),  15),
            ("Fri 21:15 · 30m used (Sat tomorrow)", makeDate(2026, 12, 18, 21, 15), 30),
            ("Sat 07:30 ·  0m used (morning lock)", makeDate(2026, 12, 19,  7, 30),  0),
            ("Sat 10:00 · 30m used (weekend open)", makeDate(2026, 12, 19, 10,  0), 30),
        ]

        let cleaned = Schedule.clean(rules)!
        print("tinyTV-Kids Schedule.state (synthetic fixture)")
        print("Rules: weekday limit=45m sleep=21:00-07:00 | weekend limit=90m sleep=22:00-08:00")
        print(String(repeating: "-", count: 92))
        for (label, dt, used) in cases {
            let s = Schedule.state(rules: cleaned, at: dt, used: used)
            let locked = (s["locked"] as? String ?? "")
            let kind = s["kind"] as? String ?? ""
            let left = s["left"] as? Int ?? -1
            let title = s["title"] as? String ?? ""
            let text = s["text"] as? String ?? ""
            let warn = s["warn"] as? String ?? ""
            let status = locked.isEmpty ? "OPEN (left=\(left)m)" : "LOCK[\(locked)]"
            let note = !title.isEmpty ? "\(title) — \(text)" : (!warn.isEmpty ? "warn: \(warn)" : "ok")
            print("\(label.padding(toLength: 37, withPad: " ", startingAt: 0)) | \(kind.padding(toLength: 7, withPad: " ", startingAt: 0)) | \(status.padding(toLength: 15, withPad: " ", startingAt: 0)) | \(note)")
        }
    }
}
