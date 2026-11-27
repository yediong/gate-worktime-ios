import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct ContentView: View {
    @EnvironmentObject private var store: GateStore
    var body: some View {
        TabView {
            TodayView().tabItem { Label("今日打卡", systemImage: "door.left.hand.open") }
            CalendarPage().tabItem { Label("工时月历", systemImage: "calendar") }
            StatisticsPage().tabItem { Label("周期统计", systemImage: "chart.bar.xaxis") }
            SettingsPage().tabItem { Label("设置", systemImage: "gearshape") }
        }
        .alert("操作提示", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("知道了", role: .cancel) { store.errorMessage = nil }
        } message: { Text(store.errorMessage ?? "") }
    }
}

private struct EditRequest: Identifiable {
    let id = UUID()
    let day: String
    let visit: Visit?
}

@MainActor
private func sortedVisits(_ store: GateStore, day: String) -> [Visit] {
    store.archive.visits.filter { $0.day == day }.sorted { $0.start < $1.start }
}

private func displayDate(_ day: String, format: String = "M月d日 EEEE") -> String {
    guard let date = Worktime.date(day) else { return day }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "zh_CN")
    formatter.dateFormat = format
    return formatter.string(from: date)
}

private func shortDuration(_ seconds: Int) -> String {
    let value = max(0, seconds)
    let hours = value / 3600
    let minutes = value % 3600 / 60
    return value < 60 ? "<1分" : String(format: "%d:%02d", hours, minutes)
}

private struct PageBackground: ViewModifier {
    func body(content: Content) -> some View {
        content.background(Color.gateBackground).toolbarBackground(.visible, for: .navigationBar)
    }
}

private struct SectionTitle: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct BlockedBanner: View {
    @EnvironmentObject private var store: GateStore
    var body: some View {
        if store.loadBlocked {
            Label("存档读取异常，原文件已保留。请到设置导入备份恢复。", systemImage: "exclamationmark.triangle.fill")
                .font(.footnote).foregroundStyle(.orange)
                .padding().frame(maxWidth: .infinity, alignment: .leading)
                .background(.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
        }
    }
}

private struct PunchGroupHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct TodayView: View {
    @EnvironmentObject private var store: GateStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var edit: EditRequest?
    @State private var todayTick = Date()
    @State private var punchGroupHeight: CGFloat = 0
    private var today: String { Worktime.dayString(todayTick) }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let contentHeight = max(0, geometry.size.height - 24)
                let spacing: CGFloat = 14
                // Preserve room for records even when the blue group grows with larger text.
                let minimumRecordsHeight = min(200, contentHeight * 0.40)
                let bottomHeight = min(punchGroupHeight > 0 ? punchGroupHeight : 480,
                                       max(0, contentHeight - spacing - minimumRecordsHeight))
                let recordsHeight = max(0, contentHeight - spacing - bottomHeight)
                let scrollRecordsHeader = recordsHeight < 160 || dynamicTypeSize.isAccessibilitySize
                VStack(spacing: spacing) {
                    VStack(spacing: 12) {
                        if !scrollRecordsHeader { recordsHeader }
                        ScrollView {
                            VStack(spacing: 12) {
                                if scrollRecordsHeader { recordsHeader }
                                recordsContent
                            }
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                        .scrollIndicators(.visible)
                        .scrollIndicatorsFlash(onAppear: true)
                        .scrollBounceBehavior(.basedOnSize)
                        .accessibilityIdentifier("todayRecordsScroll")
                    }
                    .frame(height: recordsHeight, alignment: .top)
                    ScrollView {
                        punchAndAverageGroup
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity)
                            .background {
                                GeometryReader { groupGeometry in
                                    Color.clear.preference(key: PunchGroupHeightKey.self,
                                                           value: groupGeometry.size.height)
                                }
                            }
                    }
                    .scrollIndicators(.visible)
                    .scrollBounceBehavior(.basedOnSize)
                    .accessibilityIdentifier("punchSummaryScroll")
                    .frame(height: bottomHeight, alignment: .top)
                }
                .padding(.horizontal, 20).padding(.vertical, 12)
                .onPreferenceChange(PunchGroupHeightKey.self) { height in
                    if height.isFinite && height > 0 && abs(punchGroupHeight - ceil(height)) > 0.5 {
                        punchGroupHeight = ceil(height)
                    }
                }
            }
            .modifier(PageBackground())
            .navigationTitle("闸机工时")
            .navigationBarTitleDisplayMode(.inline)
            .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { now in
                if Worktime.dayString(now) != today { todayTick = now }
            }
            .sheet(item: $edit) { request in VisitEditor(day: request.day, visit: request.visit) }
        }
    }

    private var recordsHeader: some View {
        HStack(spacing: 12) {
            SectionTitle(title: "今日记录")
            Text("\(sortedVisits(store, day: today).count) 段")
                .font(.caption).foregroundStyle(.secondary)
            Button { edit = EditRequest(day: today, visit: nil) } label: { Label("补录", systemImage: "plus") }
                .font(.subheadline.weight(.semibold)).disabled(store.loadBlocked)
        }
    }

    private var recordsContent: some View {
        VStack(spacing: 12) {
            BlockedBanner()
        let oldAnomalies = store.archive.visits.filter { $0.day < today && $0.end == nil }.sorted { $0.day < $1.day }
        if let firstAnomaly = oldAnomalies.first {
            Button { edit = EditRequest(day: firstAnomaly.day, visit: firstAnomaly) } label: {
                HStack(spacing: 9) {
                    Image(systemName: "exclamationmark.circle")
                    Text("\(oldAnomalies.count) 天存在未出闸记录，点击补录。异常日不参与周期统计。")
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption)
                }.font(.footnote).foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading)
            }.disabled(store.loadBlocked)
        }
            RecordsList(day: today) { visit in edit = EditRequest(day: today, visit: visit) }
        }
    }

    private var punchAndAverageGroup: some View {
        VStack(spacing: 14) {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let day = Worktime.dayString(context.date)
            let visits = sortedVisits(store, day: day)
            let running = visits.first { $0.end == nil }
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(displayDate(day)).font(.subheadline).opacity(0.85)
                            .accessibilityIdentifier("todayDate")
                        Text(Worktime.clock(Worktime.seconds(context.date))).font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit()
                            .accessibilityIdentifier("todayLiveClock")
                    }
                    Spacer()
                    Image(systemName: running == nil ? "clock.badge.checkmark" : "timer")
                        .font(.system(size: 31, weight: .light)).opacity(0.8)
                        .accessibilityHidden(true)
                }
                HStack {
                    Text("今日累计工时").font(.subheadline.weight(.semibold)).opacity(0.9)
                    Spacer()
                    HStack(spacing: 5) {
                        Circle().fill(running == nil ? Color.white.opacity(0.7) : Color.green).frame(width: 5, height: 5)
                        Text(running == nil ? (visits.isEmpty ? "未进闸" : "已出闸") : "计时中")
                            .font(.caption.weight(.medium))
                    }
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(.white.opacity(0.12), in: Capsule())
                }
                Text(Worktime.duration(Worktime.totalSeconds(store.archive.visits, on: day, now: context.date, includeRunning: true)))
                    .font(.system(size: 39, weight: .semibold, design: .rounded))
                    .monospacedDigit().minimumScaleFactor(0.45).lineLimit(1)
                    .accessibilityLabel("今日累计工时")
                OrbitalPunchButton(isRunning: running != nil, isBlocked: store.loadBlocked) {
                    store.perform {
                        if running == nil { try store.addEntry(now: context.date) }
                        else { try store.finishEntry(now: context.date) }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .foregroundStyle(.white).padding(.horizontal, 20).padding(.vertical, 18)
            .background(LinearGradient(colors: [.gateBlue, Color(red: 0.22, green: 0.48, blue: 0.95)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 25))
        }
        let period = Worktime.period(containing: todayTick, anchor: store.archive.rules.anchor)
        let summary = Worktime.summary(visits: store.archive.visits, rules: store.archive.rules, excluded: Set(store.archive.excluded), from: period.start, through: period.end, today: today)
        HStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("本期日均").font(.caption).foregroundStyle(.secondary)
                Text(summary.averageSeconds.map(Worktime.duration) ?? "—")
                    .font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(Color.gateBlue)
                    .lineLimit(1).minimumScaleFactor(0.65)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 3) {
                Text("已计入 \(summary.countedDays.count) 天").font(.caption.weight(.medium))
                Text("\(period.start) 至 \(period.end)").font(.system(size: 9)).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: true, vertical: false)
        }.padding(.horizontal, 16).padding(.vertical, 12).background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 17))
        }
    }
}

private struct OrbitalPunchButton: View {
    let isRunning: Bool
    let isBlocked: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathing = false

    private var accent: Color { isRunning ? Color(red: 1, green: 0.76, blue: 0.38) : Color(red: 0.43, green: 0.96, blue: 1) }
    private var ink: Color { isRunning ? Color(red: 0.45, green: 0.24, blue: 0.06) : Color.gateBlue }
    private var animates: Bool { !reduceMotion && !isBlocked }

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            action()
        } label: {
            ZStack {
                Circle()
                    .stroke(accent.opacity(breathing && animates ? 0.40 : 0.13), lineWidth: 2)
                    .scaleEffect(breathing && animates ? 1.025 : 0.975)
                    .blur(radius: 2)
                    .animation(animates ? .easeInOut(duration: 2.2).repeatForever(autoreverses: true) : nil, value: breathing)
                Circle().fill(.white.opacity(0.045))
                    .overlay(Circle().stroke(.white.opacity(0.17), lineWidth: 1))
                Circle().trim(from: 0.025, to: 0.30)
                    .stroke(LinearGradient(colors: [accent.opacity(0.1), accent, .white], startPoint: .topLeading, endPoint: .bottomTrailing), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-58))
                    .padding(3)
                Circle().trim(from: 0.54, to: 0.72)
                    .stroke(accent.opacity(0.85), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-58))
                    .padding(3)
                Circle()
                    .fill(RadialGradient(colors: [.white, isRunning ? Color(red: 1, green: 0.94, blue: 0.79) : Color(red: 0.85, green: 0.96, blue: 1)], center: .topLeading, startRadius: 5, endRadius: 205))
                    .shadow(color: accent.opacity(isBlocked ? 0.04 : 0.40), radius: 23, y: 3)
                    .shadow(color: Color(red: 0.04, green: 0.18, blue: 0.55).opacity(0.27), radius: 10, y: 9)
                    .padding(15)
                Circle().stroke(.white.opacity(0.9), lineWidth: 1).padding(19)
                VStack(spacing: 10) {
                    Image(systemName: isRunning ? "arrow.left.to.line" : "arrow.right.to.line")
                        .font(.system(size: 31, weight: .semibold))
                        .frame(width: 58, height: 58)
                        .background(ink.opacity(0.065), in: Circle())
                    Text(isRunning ? "出闸打卡" : "进闸打卡")
                        .font(.title2.weight(.bold)).lineLimit(1).minimumScaleFactor(0.55)
                    Text(isRunning ? "结束本段计时" : "轻触开始计时")
                        .font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.6)
                        .foregroundStyle(ink.opacity(0.65))
                }
                .foregroundStyle(ink)
                .frame(width: 168)
            }
            .frame(width: 220, height: 220)
            .contentShape(Circle())
            .opacity(isBlocked ? 0.55 : 1)
        }
        .buttonStyle(OrbitalPunchPressStyle())
        .disabled(isBlocked)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isRunning ? "出闸打卡" : "进闸打卡")
        .accessibilityHint(isRunning ? "结束当前时段计时并保存" : "开始一个新的打卡计时时段")
        .onAppear { breathing = animates }
        .onChange(of: animates) { _, value in breathing = value }
    }
}

private struct OrbitalPunchPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .brightness(configuration.isPressed ? -0.035 : 0)
            .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.64), value: configuration.isPressed)
    }
}

private struct RecordsList: View {
    @EnvironmentObject private var store: GateStore
    let day: String
    let onEdit: (Visit) -> Void
    @State private var deleting: Visit?
    var body: some View {
        let visits = sortedVisits(store, day: day)
        VStack(spacing: 1) {
            if visits.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "clock").font(.system(size: 30, weight: .light)).foregroundStyle(Color.gateBlue.opacity(0.6))
                    Text("这一天还没有打卡记录").font(.subheadline).foregroundStyle(.secondary)
                    Text("点击进闸打卡，或补录已有时段").font(.caption).foregroundStyle(.tertiary)
                }.padding(.vertical, 30).frame(maxWidth: .infinity)
            } else {
                ForEach(Array(visits.enumerated()), id: \.element.id) { index, visit in
                    HStack(spacing: 13) {
                        Text(String(format: "%02d", index + 1)).font(.caption.weight(.semibold)).foregroundStyle(Color.gateBlue)
                            .frame(width: 31, height: 31).background(Color.gateBlue.opacity(0.08), in: Circle())
                        VStack(alignment: .leading, spacing: 7) {
                            Text("\(Worktime.clock(visit.start))  –  \(visit.end.map(Worktime.clock) ?? "待出闸")")
                                .font(.system(.subheadline, design: .rounded).weight(.medium)).monospacedDigit()
                            Text(visit.end.map { "本段 \(Worktime.duration($0 - visit.start))" } ?? (day == Worktime.dayString(Date()) ? "进行中 · 尚未出闸" : "异常 · 请补录出闸时间"))
                                .font(.caption).foregroundStyle(visit.end == nil ? Color.orange : Color.secondary)
                        }
                        Spacer(minLength: 4)
                        Menu {
                            Button("编辑时段", systemImage: "pencil") { onEdit(visit) }
                            Button("删除记录", systemImage: "trash", role: .destructive) { deleting = visit }
                        } label: {
                            Image(systemName: "ellipsis").frame(width: 33, height: 38).contentShape(Rectangle())
                        }.disabled(store.loadBlocked).accessibilityLabel("管理第\(index + 1)段记录")
                    }.padding(16).background(Color(uiColor: .secondarySystemGroupedBackground))
                }
            }
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 17))
        .clipShape(RoundedRectangle(cornerRadius: 17))
        .alert("删除这条打卡记录？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("取消", role: .cancel) { deleting = nil }
            Button("删除", role: .destructive) {
                if let visit = deleting { store.perform { try store.delete(visit) } }
                deleting = nil
            }
        } message: { Text("此操作会重新计算当日与周期工时。") }
    }
}

private struct VisitEditor: View {
    @EnvironmentObject private var store: GateStore
    @Environment(\.dismiss) private var dismiss
    let visit: Visit?
    @State private var date: Date
    @State private var startText: String
    @State private var endText: String
    @State private var hasEnd: Bool
    @State private var error: String?
    init(day: String, visit: Visit?) {
        self.visit = visit
        let selected = Worktime.date(day) ?? Date()
        _date = State(initialValue: selected)
        _startText = State(initialValue: Worktime.clock(visit?.start ?? 9 * 3600))
        _endText = State(initialValue: Worktime.clock(visit?.end ?? 18 * 3600))
        _hasEnd = State(initialValue: visit == nil || visit?.end != nil)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("打卡时段") {
                    DatePicker("日期", selection: $date, displayedComponents: .date)
                    LabeledContent("进闸时间") { clockField("HH:mm:ss", text: $startText) }
                    Toggle("已出闸", isOn: $hasEnd)
                    if hasEnd { LabeledContent("出闸时间") { clockField("HH:mm:ss", text: $endText) } }
                }
                Section {
                    Label("同一天内，出闸时间须晚于进闸时间，且时段不能重叠。跨天请拆成两天记录。", systemImage: "info.circle")
                        .font(.footnote).foregroundStyle(.secondary)
                    if !hasEnd {
                        Label("未出闸记录会让当天标为异常，整天不计入周期统计。", systemImage: "exclamationmark.triangle")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                }
            }
            .navigationTitle(visit == nil ? "补录打卡" : "编辑打卡")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        do {
                            guard let start = Worktime.parseClock(startText) else { throw GateStoreError(message: "进闸时间格式应为 HH:mm:ss，例如 09:00:00。") }
                            let end = hasEnd ? Worktime.parseClock(endText) : nil
                            if hasEnd && end == nil { throw GateStoreError(message: "出闸时间格式应为 HH:mm:ss，例如 18:00:00。") }
                            try store.upsert(Visit(id: visit?.id ?? UUID().uuidString, day: Worktime.dayString(date), start: start, end: end))
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }.fontWeight(.semibold).disabled(store.loadBlocked)
                }
            }
            .alert("记录未保存", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("知道了", role: .cancel) { error = nil }
            } message: { Text(error ?? "") }
        }
    }
    private func clockField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .font(.system(.body, design: .monospaced))
            .keyboardType(.numbersAndPunctuation)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .multilineTextAlignment(.trailing)
            .frame(maxWidth: 145)
    }
}

private struct CalendarPage: View {
    @EnvironmentObject private var store: GateStore
    @State private var monthOffset = 0
    @State private var selected = Worktime.dayString(Date())
    @State private var edit: EditRequest?
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 7)
    private var month: Date {
        let calendar = Calendar.current
        return calendar.date(byAdding: .month, value: monthOffset, to: calendar.date(from: calendar.dateComponents([.year, .month], from: Date()))!)!
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    BlockedBanner()
                    VStack(spacing: 17) {
                        HStack {
                            Button { moveMonth(-1) } label: { Image(systemName: "chevron.left").frame(width: 36, height: 36) }.accessibilityLabel("上个月")
                            Spacer()
                            Text(displayDate(Worktime.dayString(month), format: "yyyy年M月")).font(.headline)
                            Spacer()
                            Button { moveMonth(1) } label: { Image(systemName: "chevron.right").frame(width: 36, height: 36) }.accessibilityLabel("下个月")
                        }
                        LazyVGrid(columns: columns, spacing: 7) {
                            ForEach(Array(["一", "二", "三", "四", "五", "六", "日"].enumerated()), id: \.offset) { _, title in
                                Text(title).font(.caption).foregroundStyle(.secondary).padding(.bottom, 4)
                            }
                            let offset = (Calendar.current.component(.weekday, from: month) + 5) % 7
                            let days = Calendar.current.range(of: .day, in: .month, for: month)!.count
                            ForEach(0..<(offset + days), id: \.self) { index in
                                if index < offset { Color.clear.frame(height: 57) }
                                else {
                                    let date = Calendar.current.date(byAdding: .day, value: index - offset, to: month)!
                                    let day = Worktime.dayString(date)
                                    CalendarCell(day: day, date: date, selected: selected == day) { selected = day }
                                }
                            }
                        }
                        HStack(spacing: 15) {
                            Label("完整记录", systemImage: "circle.fill").foregroundStyle(Color.gateBlue)
                            Label("未出闸", systemImage: "circle.fill").foregroundStyle(.orange)
                            Label("已排除", systemImage: "minus.circle").foregroundStyle(.secondary)
                        }.font(.system(size: 10))
                    }.padding(14).background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
                    HStack {
                        SectionTitle(title: displayDate(selected), subtitle: "已完成工时 \(Worktime.duration(Worktime.completedSeconds(sortedVisits(store, day: selected))))")
                        Button { edit = EditRequest(day: selected, visit: nil) } label: { Label("补录", systemImage: "plus") }
                            .font(.subheadline.weight(.semibold)).disabled(store.loadBlocked)
                    }
                    RecordsList(day: selected) { edit = EditRequest(day: selected, visit: $0) }
                }.padding(20)
            }
            .modifier(PageBackground()).navigationTitle("工时月历")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("今天") { monthOffset = 0; selected = Worktime.dayString(Date()) } } }
            .sheet(item: $edit) { VisitEditor(day: $0.day, visit: $0.visit) }
        }
    }
    private func moveMonth(_ change: Int) {
        monthOffset += change
        selected = Worktime.dayString(month)
    }
}

private struct CalendarCell: View {
    @EnvironmentObject private var store: GateStore
    let day: String
    let date: Date
    let selected: Bool
    let action: () -> Void
    var body: some View {
        let visits = sortedVisits(store, day: day)
        let anomaly = visits.contains { $0.end == nil }
        let excluded = store.archive.excluded.contains(day)
        let isToday = day == Worktime.dayString(Date())
        Button(action: action) {
            VStack(spacing: 5) {
                Text("\(Calendar.current.component(.day, from: date))").font(.system(size: 16, weight: isToday || selected ? .bold : .regular))
                if visits.isEmpty {
                    Text(excluded ? "已排除" : " ").font(.system(size: 8))
                } else {
                    Text(anomaly ? "未出闸" : shortDuration(Worktime.completedSeconds(visits)))
                        .font(.system(size: 8, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(selected ? Color.white : (anomaly ? .orange : excluded ? .secondary : .gateBlue))
                }
                Circle().fill(visits.isEmpty ? Color.clear : (selected ? Color.white : anomaly ? .orange : excluded ? .gray : .gateBlue)).frame(width: 4, height: 4)
            }
            .frame(maxWidth: .infinity).frame(height: 57)
            .foregroundStyle(selected ? Color.white : isToday ? Color.gateBlue : Color.primary)
            .background(selected ? Color.gateBlue : isToday ? Color.gateBlue.opacity(0.07) : .clear, in: RoundedRectangle(cornerRadius: 11))
        }.buttonStyle(.plain)
        .accessibilityLabel("\(day)，\(anomaly ? "未出闸" : visits.isEmpty ? "无记录" : shortDuration(Worktime.completedSeconds(visits))))\(excluded ? "，已排除" : "")")
    }
}

private struct StatisticsPage: View {
    @EnvironmentObject private var store: GateStore
    @State private var offset = 0
    @State private var detail: DayDetail?
    var body: some View {
        let period = Worktime.period(containing: Date(), anchor: store.archive.rules.anchor, offset: offset)
        let summary = Worktime.summary(visits: store.archive.visits, rules: store.archive.rules, excluded: Set(store.archive.excluded), from: period.start, through: period.end, today: Worktime.dayString(Date()))
        let days = Array(Set(store.archive.visits.filter { $0.day >= period.start && $0.day <= period.end }.map(\.day))).sorted(by: >)
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    BlockedBanner()
                    VStack(spacing: 13) {
                        HStack {
                            Button { offset -= 1 } label: { Label("上一期", systemImage: "chevron.left") }.font(.caption)
                            Spacer()
                            Button(offset == 0 ? "本期" : "回到本期") { offset = 0 }.font(.subheadline.weight(.semibold))
                            Spacer()
                            Button { offset += 1 } label: { Label("下一期", systemImage: "chevron.right").labelStyle(.titleAndIcon) }.font(.caption)
                        }
                        Text("\(period.start)  至  \(period.end)").font(.system(.subheadline, design: .rounded)).monospacedDigit()
                        Text("每月 \(store.archive.rules.anchor) 日起算").font(.caption).foregroundStyle(.secondary)
                    }.padding(18).background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
                    VStack(alignment: .leading, spacing: 11) {
                        Label("周期总工时", systemImage: "clock").font(.subheadline).foregroundStyle(.white.opacity(0.85))
                        Text(Worktime.duration(summary.totalSeconds)).font(.system(size: 37, weight: .semibold, design: .rounded)).monospacedDigit().minimumScaleFactor(0.5).lineLimit(1)
                        Text("仅累计符合规则且全部出闸的完整记录日").font(.caption).foregroundStyle(.white.opacity(0.8))
                    }.foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading).padding(23).background(Color.gateBlue, in: RoundedRectangle(cornerRadius: 22))
                    HStack(spacing: 10) {
                        MetricCard(title: "日均工时", value: summary.averageSeconds.map(Worktime.duration) ?? "—", symbol: "chart.line.uptrend.xyaxis")
                        MetricCard(title: "计入天数", value: "\(summary.countedDays.count) 天", symbol: "calendar.badge.checkmark")
                        MetricCard(title: "异常日", value: "\(summary.anomalyDays.count) 天", symbol: "exclamationmark.circle", orange: !summary.anomalyDays.isEmpty)
                    }
                    SectionTitle(title: "周期记录", subtitle: "\(store.archive.rules.weekends ? "周末参与平均" : "周末不参与平均") · 无打卡的日期不计入分母")
                    if days.isEmpty {
                        Text("这个周期还没有打卡记录").font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(30)
                    } else {
                        VStack(spacing: 1) {
                            ForEach(days, id: \.self) { day in
                                let visits = sortedVisits(store, day: day)
                                let counted = summary.countedDays.contains(day)
                                let anomaly = visits.contains { $0.end == nil }
                                Button { detail = DayDetail(day: day) } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 6) {
                                            Text(displayDate(day, format: "M月d日 EEE")).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                                            Text(anomaly ? "未出闸 · 整天不计入" : store.archive.excluded.contains(day) ? "排除日期 · 不计入" : counted ? "完整记录 · 已计入" : "按当前规则不计入")
                                                .font(.caption).foregroundStyle(anomaly ? Color.orange : Color.secondary)
                                        }
                                        Spacer()
                                        Text(Worktime.duration(Worktime.completedSeconds(visits))).font(.system(.subheadline, design: .rounded).weight(.semibold)).foregroundStyle(counted ? Color.gateBlue : Color.secondary)
                                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                                    }.padding(16).background(Color(uiColor: .secondarySystemGroupedBackground))
                                }.buttonStyle(.plain)
                            }
                        }.clipShape(RoundedRectangle(cornerRadius: 17))
                    }
                }.padding(20)
            }.modifier(PageBackground()).navigationTitle("周期统计")
            .sheet(item: $detail) { DayDetailsPage(day: $0.day) }
        }
    }
}

private struct MetricCard: View {
    let title: String
    let value: String
    let symbol: String
    var orange = false
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Image(systemName: symbol).font(.subheadline).foregroundStyle(orange ? Color.orange : Color.gateBlue)
            Text(value).font(.system(size: 17, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.55)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(14).background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct DayDetail: Identifiable {
    let day: String
    var id: String { day }
}

private struct DayDetailsPage: View {
    @EnvironmentObject private var store: GateStore
    @Environment(\.dismiss) private var dismiss
    let day: String
    @State private var edit: EditRequest?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SectionTitle(title: displayDate(day), subtitle: "已完成工时 \(Worktime.duration(Worktime.completedSeconds(sortedVisits(store, day: day))))")
                    RecordsList(day: day) { edit = EditRequest(day: day, visit: $0) }
                    Button { edit = EditRequest(day: day, visit: nil) } label: { Label("补录打卡", systemImage: "plus.circle").frame(maxWidth: .infinity).padding(14) }.buttonStyle(.bordered).disabled(store.loadBlocked)
                }.padding(20)
            }.modifier(PageBackground()).navigationTitle("当日记录").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
                .sheet(item: $edit) { VisitEditor(day: $0.day, visit: $0.visit) }
        }
    }
}

private struct JSONDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

private struct SettingsPage: View {
    @EnvironmentObject private var store: GateStore
    @State private var exclusionDate = Date()
    @State private var exporting = false
    @State private var importing = false
    @State private var exportDocument: JSONDocument?
    @State private var preview: Archive?
    @State private var showPreview = false
    @State private var exportSuccess = false
    @State private var removingDay: String?

    var body: some View {
        NavigationStack {
            Form {
                if store.loadBlocked { Section { BlockedBanner() } }
                rulesSection
                excludedSection
                backupSection
                aboutSection
            }
            .scrollContentBackground(.hidden)
            .background(Color.gateBackground)
            .navigationTitle("设置")
            .fileExporter(isPresented: $exporting, document: exportDocument, contentType: .json, defaultFilename: "gate-worktime-\(Worktime.dayString(Date()))") { result in
                switch result {
                case .success: exportSuccess = true
                case .failure(let error): store.errorMessage = "备份导出未完成：\(error.localizedDescription)"
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .data], allowsMultipleSelection: false, onCompletion: importBackup)
            .sheet(isPresented: $showPreview, onDismiss: { preview = nil }) {
                if let archive = preview { ImportPreviewPage(archive: archive) }
            }
            .alert("备份已导出", isPresented: $exportSuccess) { Button("好", role: .cancel) { } } message: { Text("请妥善保存 JSON 文件，恢复时在此选择该文件。") }
            .alert("移除这个排除日期？", isPresented: Binding(get: { removingDay != nil }, set: { if !$0 { removingDay = nil } })) {
                Button("取消", role: .cancel) { removingDay = nil }
                Button("移除", role: .destructive) {
                    if let day = removingDay { store.perform { try store.removeExcluded(day) } }
                    removingDay = nil
                }
            } message: { Text("该日期将重新按统计规则参与计算，打卡记录不会被删除。") }
        }
    }

    private var rulesSection: some View {
        Section {
            Picker("每月起算日", selection: Binding(get: { store.archive.rules.anchor }, set: { value in store.perform { try store.setAnchor(value) } })) {
                ForEach(1...31, id: \.self) { Text("\($0) 日").tag($0) }
            }
            Toggle("周末参与平均", isOn: Binding(get: { store.archive.rules.weekends }, set: { value in store.perform { try store.setWeekends(value) } }))
        } header: { Text("工时统计规则") } footer: {
            Text("起算日超出当月天数时按月末计算。仅有记录且全部出闸的日期参与统计；未打卡日不计入分母。")
        }.disabled(store.loadBlocked)
    }

    private var excludedSection: some View {
        Section {
            DatePicker("选择排除日期", selection: $exclusionDate, displayedComponents: .date)
            Button { store.perform { try store.addExcluded(Worktime.dayString(exclusionDate)) } } label: { Label("添加排除日期", systemImage: "plus.circle") }
            ForEach(store.archive.excluded.sorted(by: >), id: \.self) { day in
                HStack {
                    Text(displayDate(day, format: "yyyy年M月d日 EEE"))
                    Spacer()
                    Button(role: .destructive) { removingDay = day } label: { Image(systemName: "minus.circle.fill") }
                        .buttonStyle(.borderless).accessibilityLabel("移除排除日期 \(day)")
                }
            }
            if store.archive.excluded.isEmpty { Text("暂无排除日期").font(.caption).foregroundStyle(.secondary) }
        } header: { Text("排除日期") } footer: {
            Text("排除日期保留原始打卡记录，但不参与周期总工时与日均。")
        }.disabled(store.loadBlocked)
    }

    private var backupSection: some View {
        Section {
            Button(action: exportBackup) { Label("导出 JSON 备份", systemImage: "square.and.arrow.up") }.disabled(store.loadBlocked)
            Button { importing = true } label: { Label("从文件恢复备份", systemImage: "square.and.arrow.down") }
            LabeledContent("当前记录", value: "\(store.archive.visits.count) 段 / \(Set(store.archive.visits.map(\.day)).count) 天")
        } header: { Text("备份与恢复") } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("数据仅保存在本机。更换设备前，请在设置中导出 JSON 备份。")
                Text("导出后可保存到“文件”或 iCloud 云盘。恢复前会校验数据并展示预览，确认后替换本机数据，同时自动保留替换前的本机存档。")
            }
        }
    }

    private var aboutSection: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: "door.left.hand.open").font(.title).foregroundStyle(Color.gateBlue)
                    .frame(width: 43, height: 43).background(Color.gateBlue.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text("闸机工时 · iOS").font(.headline)
                    Text("离线记录，让每一段时间都有迹可循").font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.vertical, 5)
        } footer: { Text("所有数据仅保存在本机；本应用不请求定位、网络或通知权限。") }
    }

    private func exportBackup() {
        do { exportDocument = JSONDocument(data: try Worktime.encode(store.archive)); exporting = true }
        catch { store.errorMessage = error.localizedDescription }
    }

    private func importBackup(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { return }
            let granted = url.startAccessingSecurityScopedResource()
            defer { if granted { url.stopAccessingSecurityScopedResource() } }
            let decoded = try Worktime.decode(Data(contentsOf: url))
            try Worktime.validate(decoded)
            preview = decoded
            showPreview = true
        } catch { store.errorMessage = "备份未导入：\(error.localizedDescription)" }
    }
}

private struct ImportPreviewPage: View {
    @EnvironmentObject private var store: GateStore
    @Environment(\.dismiss) private var dismiss
    let archive: Archive
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("备份数据校验通过", systemImage: "checkmark.shield.fill").foregroundStyle(.green)
                    LabeledContent("打卡记录", value: "\(archive.visits.count) 段")
                    LabeledContent("记录天数", value: "\(Set(archive.visits.map(\.day)).count) 天")
                    LabeledContent("每月起算日", value: "\(archive.rules.anchor) 日")
                    LabeledContent("周末参与平均", value: archive.rules.weekends ? "是" : "否")
                    LabeledContent("排除日期", value: "\(archive.excluded.count) 天")
                } header: { Text("恢复预览") }
                Section {
                    Text("确认恢复会替换本机全部记录、统计规则与排除日期，不会合并。替换前的本机存档会自动备份；写入成功后才会更新界面。")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("确认替换并恢复", role: .destructive) {
                        do { try store.replace(with: archive); dismiss() }
                        catch { self.error = error.localizedDescription }
                    }
                }
            }.navigationTitle("恢复备份").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
                .alert("恢复未完成", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                    Button("知道了", role: .cancel) { error = nil }
                } message: { Text(error ?? "") }
        }
    }
}
