//
//  RecordsView.swift
//  第 6 个页签：开门 / 开灯记录
//
//  数据来源：HA 侧脚本 /config/scripts/yf_dump.py 每 5 分钟导出
//           /config/www/yunfeng-records.json（/local/ 免登录静态文件）
//

import SwiftUI
import Observation

// MARK: - 数据模型

struct RecordsPayload: Decodable {
    let updated: String
    let days: Int
    let count: Int
    let summary: [RecordDaySummary]
    let events: [RecordEvent]
}

struct RecordDaySummary: Decodable, Identifiable, Hashable {
    let date: String
    let door_open: Int
    let light_on: Int
    let ac_on: Int?        // 老版本 JSON 没有该字段
    var id: String { date }
    var acCount: Int { ac_on ?? 0 }
}

struct RecordEvent: Decodable, Identifiable, Hashable {
    let t: String          // "2026-12-09 21:17:26"
    let kind: String       // door / light / ac
    let name: String
    let action: String     // 开 / 关
    let dir: String?       // 回来 / 出门（仅开门）
    let dur: Int?          // 开门时长（秒）

    var id: String { "\(t)|\(kind)|\(name)|\(action)" }
    var isDoor: Bool { kind == "door" }
    var isLight: Bool { kind == "light" }
    var isAC: Bool { kind == "ac" }
    var day: String { String(t.prefix(10)) }
    var clock: String {
        let parts = t.split(separator: " ")
        return parts.count > 1 ? String(parts[1]) : t
    }
    var shortClock: String { String(clock.prefix(5)) }
}

// MARK: - 服务

@MainActor
@Observable
final class RecordsStore {

    var payload: RecordsPayload?
    var loading = false
    var error: String?
    var lastLoad: Date?
    var usedHost: String = ""

    /// HA 内网 / 外网地址（与导航页的 Home Assistant 卡片保持一致）
    static let lanBase  = "http://192.168.10.69"
    static let wanBase  = "https://ha.yunfeng.pro"
    static let path     = "/local/yunfeng-records.json"

    static func url(base: String) -> URL? { URL(string: base + path) }

    func load(onLAN: Bool) async {
        guard !loading else { return }
        loading = true
        error = nil
        defer { loading = false }

        var bases = onLAN ? [Self.lanBase, Self.wanBase] : [Self.wanBase, Self.lanBase]
        bases = bases.filter { Self.url(base: $0) != nil }

        var lastError = "无法连接 Home Assistant"
        for base in bases {
            guard let u = Self.url(base: base) else { continue }
            do {
                let data = try await Self.fetch(u)
                let decoded = try JSONDecoder().decode(RecordsPayload.self, from: data)
                payload = decoded
                usedHost = base
                lastLoad = .now
                error = nil
                return
            } catch {
                lastError = "\(base) 取数失败"
            }
        }
        self.error = lastError
    }

    func reset() {
        payload = nil
        error = nil
        lastLoad = nil
        usedHost = ""
    }

    private static func fetch(_ url: URL) async throws -> Data {
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 12
        let (data, resp) = try await InsecureSession.shared.session.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return data
    }
}

// MARK: - 页面

struct RecordsView: View {
    @Environment(NetworkEnv.self) private var net
    @State private var store = RecordsStore()
    @State private var filter = 0          // 0 全部 / 1 门 / 2 灯 / 3 空调
    @State private var dayLimit = 3        // 默认只展开最近 3 天

    private var today: String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: .now)
    }

    private var filtered: [RecordEvent] {
        let all = store.payload?.events ?? []
        switch filter {
        case 1: return all.filter(\.isDoor)
        case 2: return all.filter(\.isLight)
        case 3: return all.filter(\.isAC)
        default: return all
        }
    }

    private var grouped: [(day: String, items: [RecordEvent])] {
        var order: [String] = []
        var map: [String: [RecordEvent]] = [:]
        for e in filtered.reversed() {          // JSON 是升序，列表要新的在上
            if map[e.day] == nil { order.append(e.day) }
            map[e.day, default: []].append(e)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    private var todaySummary: RecordDaySummary? {
        store.payload?.summary.first { $0.date == today }
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                headerCard
                filterRow

                if let err = store.error, store.payload == nil {
                    errorCard(err)
                }

                if store.payload == nil && store.error == nil {
                    loadingCard
                }

                ForEach(Array(grouped.enumerated()), id: \.element.day) { idx, group in
                    dayCard(index: idx, day: group.day, items: group.items)
                }

                if let p = store.payload, p.events.isEmpty {
                    GlassCard {
                        Text("最近 \(p.days) 天没有记录").font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .refreshable { await store.load(onLAN: net.activeOnLAN) }
        .scrollIndicators(.hidden)
        .task(id: net.activeOnLAN) {
            if store.payload == nil { await store.load(onLAN: net.activeOnLAN) }
        }
        .navigationTitle("记录")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await store.load(onLAN: net.activeOnLAN) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(store.loading)
            }
        }
    }

    // MARK: 卡片

    private var headerCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "door.left.hand.open")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.blue)
                    Text("开门 · 开灯 · 空调记录")
                        .font(.system(size: 16, weight: .semibold))
                    Spacer()
                    StatusDot(on: store.payload != nil, warn: store.error != nil)
                }

                HStack(spacing: 16) {
                    statBlock(title: "今日开门", value: "\(todaySummary?.door_open ?? 0)", unit: "次")
                    statBlock(title: "今日开灯", value: "\(todaySummary?.light_on ?? 0)", unit: "次")
                    statBlock(title: "今日开空调", value: "\(todaySummary?.acCount ?? 0)", unit: "次")
                }

                if let p = store.payload {
                    HStack(spacing: 6) {
                        Text("近 \(p.days) 天共 \(p.count) 条")
                        Text("·").opacity(0.5)
                        Text("更新 \(p.updated)")
                        if !store.usedHost.isEmpty {
                            Text("·").opacity(0.5)
                            Text(store.usedHost.contains("192.168") ? "内网" : "外网")
                        }
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                } else if store.loading {
                    Text("读取中…").font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func statBlock(title: String, value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 11.5)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.system(size: 20, weight: .semibold, design: .rounded))
                Text(unit).font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
    }

    private var filterRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Chip(title: "全部", selected: filter == 0) { filter = 0 }
                Chip(title: "只看门", selected: filter == 1) { filter = 1 }
                Chip(title: "只看灯", selected: filter == 2) { filter = 2 }
                Chip(title: "只看空调", selected: filter == 3) { filter = 3 }
            }
            .padding(.horizontal, 2)
        }
    }

    private var loadingCard: some View {
        GlassCard {
            HStack(spacing: 10) {
                ProgressView()
                Text("正在从 Home Assistant 取记录…")
                    .font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }
    }

    private func errorCard(_ msg: String) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                Label("取不到记录", systemImage: "exclamationmark.triangle")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.orange)
                Text(msg + "，已尝试内网与外网两个地址。").font(.system(size: 12.5)).foregroundStyle(.secondary)
                Text("内网需连家里 Wi-Fi；外网需 HA 公网可访问。")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                GhostButton(title: "重试", systemImage: "arrow.clockwise") {
                    Task { await store.load(onLAN: net.activeOnLAN) }
                }
            }
        }
    }

    private func dayCard(index: Int, day: String, items: [RecordEvent]) -> some View {
        let collapsed = index >= dayLimit
        let doors = items.filter { $0.isDoor && $0.action == "开" }.count
        let lights = items.filter { $0.isLight && $0.action == "开" }.count
        let acs = items.filter { $0.isAC && $0.action == "开" }.count
        let shown = collapsed ? Array(items.prefix(3)) : items

        return GlassCard(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(dayTitle(day)).font(.system(size: 14, weight: .semibold))
                    Text(acs > 0 ? "门 \(doors) · 灯 \(lights) · 空调 \(acs)" : "门 \(doors) · 灯 \(lights)")
                        .font(.system(size: 11.5)).foregroundStyle(.secondary)
                    Spacer()
                    if items.count > 3 {
                        Button(collapsed ? "展开 \(items.count) 条" : "收起") {
                            dayLimit = collapsed ? index + 1 : index
                        }
                        .font(.system(size: 11.5))
                        .buttonStyle(.plain)
                        .foregroundStyle(.blue)
                    }
                }

                Divider().opacity(0.15)

                VStack(spacing: 0) {
                    ForEach(shown) { e in
                        row(e)
                        if e.id != shown.last?.id {
                            Divider().opacity(0.08)
                        }
                    }
                    if collapsed && items.count > shown.count {
                        Text("… 还有 \(items.count - shown.count) 条")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 6)
                    }
                }
            }
        }
    }

    private func row(_ e: RecordEvent) -> some View {
        HStack(spacing: 9) {
            Text(e.clock)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 58, alignment: .leading)

            Image(systemName: icon(e))
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(e.action == "开" ? toneColor(e) : Color.secondary)
                .frame(width: 18)

            Text(label(e))
                .font(.system(size: 13))
                .lineLimit(1)

            Spacer()

            if let d = e.dir, !d.isEmpty {
                Text(d)
                    .font(.system(size: 10.5, weight: .medium))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(
                        Capsule().fill((d == "回来" ? Color.green : Color.orange).opacity(0.18))
                    )
                    .foregroundStyle(d == "回来" ? Color.green : Color.orange)
            }

            if let dur = e.dur, e.isDoor, e.action == "开" {
                Text("\(dur)s")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
    }

    private func icon(_ e: RecordEvent) -> String {
        if e.isDoor {
            return e.action == "开" ? "door.left.hand.open" : "door.left.hand.closed"
        }
        if e.isAC {
            return e.action == "开" ? "air.conditioner.horizontal.fill" : "air.conditioner.horizontal"
        }
        return e.action == "开" ? "lightbulb.fill" : "lightbulb"
    }

    private func toneColor(_ e: RecordEvent) -> Color {
        if e.isDoor { return .blue }
        if e.isAC { return .teal }
        return .orange
    }

    private func label(_ e: RecordEvent) -> String {
        if e.isDoor { return e.action == "开" ? "开门" : "关门" }
        if e.isAC { return "\(e.name) \(e.action)" }
        return "\(e.name) \(e.action)"
    }

    private func dayTitle(_ day: String) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        guard let d = df.date(from: day) else { return day }
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "今天" }
        if cal.isDateInYesterday(d) { return "昨天" }
        df.dateFormat = "M月d日"
        let s = df.string(from: d)
        df.dateFormat = "EEE"
        df.locale = Locale(identifier: "zh_CN")
        return "\(s) \(df.string(from: d))"
    }
}