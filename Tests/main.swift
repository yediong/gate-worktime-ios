import Foundation

var checks = 0
func check(_ condition: @autoclosure () -> Bool, _ label: String) {
    checks += 1
    if !condition() { print("FAIL: \(label)"); exit(1) }
}
func rejects(_ label: String, _ action: () throws -> Void) {
    checks += 1
    do { try action(); print("FAIL: accepted \(label)"); exit(1) } catch {}
}
let day = "2026-11-23"
let r = Rules()
check(r.anchor == 26 && r.weekends, "original defaults")
check(Worktime.parseClock("09:00") == 32400, "HH:mm")
check(Worktime.parseClock(" 23:59:59 ") == 86399, "trim seconds")
check(Worktime.parseClock("9:00") == nil, "two digit hours")
check(Worktime.parseClock("24:00") == nil, "day limit")
check(Worktime.parseClock("12:60") == nil, "minute limit")
check(Worktime.duration(90061) == "25:01:01", "duration not clock wrapped")
check(Worktime.date("2026-02-29") == nil, "invalid leap day")
check(Worktime.date("2024-02-29") != nil, "valid leap day")
check(Worktime.date("2026-1-01") == nil, "canonical date")
let p1 = Worktime.period(containing: Worktime.date("2026-11-25")!, anchor: 26)
check(p1.start == "2026-10-26" && p1.end == "2026-11-25", "before boundary")
let p2 = Worktime.period(containing: Worktime.date("2026-11-26")!, anchor: 26)
check(p2.start == "2026-11-26" && p2.end == "2026-12-25", "at boundary")
let p3 = Worktime.period(containing: Worktime.date("2026-02-28")!, anchor: 31)
check(p3.start == "2026-02-28" && p3.end == "2026-03-30", "short month")
let p4 = Worktime.period(containing: Worktime.date("2026-01-30")!, anchor: 31, offset: 1)
check(p4.start == "2026-01-31" && p4.end == "2026-02-27", "offset short month")
let a = Visit(id:"a", day:day, start:32400, end:43200)
let b = Visit(id:"b", day:day, start:46800, end:64800)
let c = Visit(id:"c", day:"2026-11-24", start:28800, end:64801)
let weekend = Visit(id:"w", day:"2026-11-28", start:32400, end:36000)
var archive = Archive(visits:[a,b,c,weekend])
try Worktime.validate(archive)
check(Worktime.completedSeconds([a,b]) == 28800, "multiple segments")
func summary(_ ar: Archive) -> PeriodSummary {
    Worktime.summary(visits:ar.visits, rules:ar.rules, excluded:Set(ar.excluded), from:"2026-11-01", through:"2026-11-30", today:"2026-11-26")
}
let s = summary(archive)
check(s.totalSeconds == 68401 && s.averageSeconds == 22800 && s.countedDays.count == 3, "weekend default and truncated mean")
archive.rules.weekends = false
check(summary(archive).totalSeconds == 64801 && summary(archive).averageSeconds == 32400, "weekends off")
archive.excluded = [day]
check(summary(archive).totalSeconds == 36001 && summary(archive).countedDays.count == 1, "exclude full day")
archive.visits.append(Visit(id:"pending",day:"2026-11-24",start:68400,end:nil))
check(summary(archive).countedDays.isEmpty && summary(archive).averageSeconds == nil, "incomplete whole day excluded")
check(summary(archive).anomalyDays == ["2026-11-24"], "anomaly day")
let now = Worktime.date(day)!.addingTimeInterval(16*3600)
let running = Visit(id:"running",day:day,start:46800,end:nil)
check(Worktime.totalSeconds([a,running],on:day,now:now,includeRunning:true) == 21600, "live total")
check(Worktime.totalSeconds([a,running],on:day,now:now,includeRunning:false) == 10800, "completed total")
check(Worktime.totalSeconds([running],on:day,now:now.addingTimeInterval(86400),includeRunning:true) == 0, "no cross day automatic close")
let adjacent = Archive(visits:[a,Visit(id:"adjacent",day:day,start:43200,end:46800)])
try Worktime.validate(adjacent)
check(true, "adjacent valid")
rejects("overlap") { try Worktime.validate(Archive(visits:[a,Visit(day:day,start:43199,end:46800)])) }
rejects("open overlap") { try Worktime.validate(Archive(visits:[running,Visit(day:day,start:65000,end:66000)])) }
rejects("duplicate id") { try Worktime.validate(Archive(visits:[a,a])) }
rejects("blank id") { try Worktime.validate(Archive(visits:[Visit(id:" \n",day:day,start:0,end:1)])) }
rejects("zero duration") { try Worktime.validate(Archive(visits:[Visit(day:day,start:1,end:1)])) }
rejects("cross day") { try Worktime.validate(Archive(visits:[Visit(day:day,start:86399,end:86400)])) }
rejects("anchor") { try Worktime.validate(Archive(rules:Rules(anchor:32))) }
rejects("bad excluded date") { try Worktime.validate(Archive(excluded:["2026-02-29"])) }
let json = #"{"version":1,"anchor":26,"weekends":true,"excluded":[],"visits":[{"id":"android","day":"2026-11-26","start":32400,"end":null}]}"#
let imported = try Worktime.decode(Data(json.utf8))
check(imported.visits.count == 1 && imported.visits[0].end == nil && imported.rules.anchor == 26, "Android JSON import")
let encoded = try Worktime.encode(imported)
let obj = try JSONSerialization.jsonObject(with:encoded) as! [String:Any]
check(obj["anchor"] as? Int == 26 && obj["rules"] == nil, "Android flat export")
check(((obj["visits"] as! [[String:Any]])[0]["end"]) is NSNull, "explicit end null")
let roundtrip = try Worktime.decode(encoded)
check(roundtrip.visits == imported.visits, "roundtrip")
rejects("missing end") { _ = try Worktime.decode(Data(json.replacingOccurrences(of:",\"end\":null",with:"").utf8)) }
rejects("string number") { _ = try Worktime.decode(Data(json.replacingOccurrences(of:"\"start\":32400",with:"\"start\":\"32400\"").utf8)) }
rejects("decimal number") { _ = try Worktime.decode(Data(json.replacingOccurrences(of:"\"start\":32400",with:"\"start\":32400.5").utf8)) }
rejects("version") { _ = try Worktime.decode(Data(json.replacingOccurrences(of:"\"version\":1",with:"\"version\":2").utf8)) }
let baselineVisits = [
    Visit(id:"fri-a",day:"2026-11-20",start:32400,end:43200), Visit(id:"fri-b",day:"2026-11-20",start:46800,end:64800),
    Visit(id:"sat",day:"2026-11-21",start:36000,end:50400), Visit(id:"sun",day:"2026-11-22",start:36000,end:nil),
    Visit(id:"mon-a",day:"2026-11-23",start:32400,end:43200), Visit(id:"mon-b",day:"2026-11-23",start:46800,end:nil),
    Visit(id:"excluded",day:"2026-11-24",start:32400,end:64800), Visit(id:"thu",day:"2026-11-26",start:32400,end:64801)
]
let baseline = Worktime.summary(visits:baselineVisits, rules:Rules(), excluded:["2026-11-24"], from:"2026-11-01", through:"2026-11-30", today:"2026-11-26")
check(baseline.totalSeconds == 75601 && baseline.averageSeconds == 25200, "original DEX reference fixture")
let weekdaysBaseline = Worktime.summary(visits:baselineVisits, rules:Rules(anchor:26,weekends:false), excluded:["2026-11-24"], from:"2026-11-01", through:"2026-11-30", today:"2026-11-26")
check(weekdaysBaseline.totalSeconds == 61201 && weekdaysBaseline.averageSeconds == 30600, "original weekdays reference fixture")
let referenceNow = Worktime.date("2026-11-26")!.addingTimeInterval(55815)
let referenceToday = [Visit(id:"morning",day:"2026-11-26",start:32400,end:43200),Visit(id:"running",day:"2026-11-26",start:46800,end:nil)]
check(Worktime.totalSeconds(referenceToday,on:"2026-11-26",now:referenceNow,includeRunning:true) == 19815, "original live reference fixture")
print("PASS \(checks) checks: timing, periods, averages, validation, Android JSON")
