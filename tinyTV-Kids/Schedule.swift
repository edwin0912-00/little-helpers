import Foundation

enum Schedule {
    static let defaults: [String: Any] = [
        "weekday": ["limit": 0, "sleep": "21:00", "wake": "07:00"],
        "weekend": ["limit": 0, "sleep": "22:00", "wake": "08:00"],
    ]

    static func minutes(_ v: Any?) -> Int? {
        guard let s = v as? String, s.range(of: #"^([01]\d|2[0-3]):[0-5]\d$"#, options: .regularExpression) != nil else { return nil }
        return Int(s.prefix(2))! * 60 + Int(s.suffix(2))!
    }

    /// The rules as the core sent them, checked: nil when they are not rules at all (nothing is changed then).
    static func clean(_ v: Any?) -> [String: Any]? {
        guard let j = v as? [String: Any] else { return nil }
        var out: [String: Any] = [:]
        for kind in ["weekday", "weekend"] {
            guard let r = j[kind] as? [String: Any] else { return nil }
            let n = (r["limit"] as? NSNumber)?.doubleValue ?? 0
            let limit = n.isFinite ? Int(min(max(n, 0), 1440)) : 0
            let s = minutes(r["sleep"]), w = minutes(r["wake"])
            let on = s != nil && w != nil && s != w
            out[kind] = ["limit": limit, "sleep": on ? r["sleep"] as! String : "", "wake": on ? r["wake"] as! String : ""]
        }
        return out
    }

    static func isWeekend(_ d: Date) -> Bool { let w = Calendar.current.component(.weekday, from: d); return w == 1 || w == 7 }
    static func hhmm(_ m: Int) -> String { String(format: "%02d:%02d", (m / 60) % 24, m % 60) }
    static func dur(_ m: Int) -> String { m >= 60 ? "\(m / 60) год" + (m % 60 > 0 ? " \(m % 60) хв" : "") : "\(m) хв" }

    /// What the page needs: {locked: "" | "sleep" | "limit", title, text, left (minutes, -1 = no limit), limit, used, warn, kind, rules, from}.
    /// `used` is in minutes. Pure: the tests give their own moment and minutes.
    static func state(rules: [String: Any], at now: Date, used: Double) -> [String: Any] {
        let cal = Calendar.current
        let tomorrow = cal.date(byAdding: .day, value: 1, to: now) ?? now
        func r(_ d: Date) -> [String: Any] { rules[isWeekend(d) ? "weekend" : "weekday"] as? [String: Any] ?? [:] }
        let today = r(now), next = r(tomorrow)
        let m = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)
        let limit = today["limit"] as? Int ?? 0
        let usedMin = Int(used.rounded(.down))
        var out: [String: Any] = ["kind": isWeekend(now) ? "weekend" : "weekday", "limit": limit, "used": usedMin,
                                  "left": limit > 0 ? max(limit - usedMin, 0) : -1, "locked": "", "title": "", "text": "", "warn": "", "rules": rules]
        // sleep: the morning part (today's wake), and the evening part (tonight's sleep, by tomorrow's kind; one after midnight by today's)
        let wakeToday = minutes(today["wake"])
        let eveRules = (minutes(next["sleep"]) ?? 0) >= 720 ? next : today
        let sleepEve = minutes(eveRules["sleep"]).flatMap { $0 >= 720 ? $0 : nil }
        let sleepMorning = minutes(today["sleep"]).flatMap { $0 < 720 ? $0 : nil }
        var asleep = false, until = ""
        if let w = wakeToday, m < w, sleepMorning.map({ m >= $0 }) ?? true { asleep = true; until = hhmm(w) }
        if !asleep, let s = sleepEve, m >= s { asleep = true; until = (next["wake"] as? String) ?? "" }
        if asleep {
            out["locked"] = "sleep"; out["title"] = "Час спати"
            out["text"] = until.isEmpty ? "Фільми повернуться вранці" : "Фільми повернуться о \(until)"
            return out
        }
        if limit > 0, usedMin >= limit {
            let nl = next["limit"] as? Int ?? 0
            out["locked"] = "limit"; out["title"] = "На сьогодні все"
            out["text"] = nl > 0 ? "Завтра буде ще \(dur(nl))" : "Завтра можна знову"
            return out
        }
        if limit > 0, limit - usedMin <= 5 { out["warn"] = "Ще \(max(limit - usedMin, 1)) хв на сьогодні" }
        else if let s = sleepEve, s - m <= 10, s - m > 0 { out["warn"] = "Скоро час спати: о \(hhmm(s))" }
        return out
    }

}
