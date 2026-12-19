import SwiftUI
import ServiceManagement

let jade = Color(red: 0.045, green: 0.66, blue: 0.53)
let violet = Color(red: 0.52, green: 0.45, blue: 0.93)
func contextColor(_ value: Double?) -> Color {
    let n = value ?? 0
    return n >= 0.90 ? .red : n >= 0.80 ? .orange : jade
}

enum Mode: Int, CaseIterable {
    case attached, floating
    var name: String { ["跟随窗口","独立悬浮"][rawValue] }
}

final class Model: ObservableObject {
    @Published var snapshot = Snapshot()
    @Published var page = 0
    @Published var query = ""
    @Published var archived = false
    @Published var pin: String?
    @Published var mode = Mode(rawValue: UserDefaults.standard.integer(forKey: "mode")) ?? .attached {
        didSet {
            UserDefaults.standard.set(mode.rawValue, forKey: "mode")
            layout()
        }
    }
    @Published var login = SMAppService.mainApp.status == .enabled
    @Published var loginError = ""
    @Published var busy = false
    var layout: () -> Void = {}
    var refresh: () -> Void = {}
    var show: () -> Void = {}
    var reset: () -> Void = {}
    func select(_ id: String?) {
        pin = id
        page = 0
        refresh()
    }
    func loginChange(_ value: Bool) {
        loginError = ""
        do {
            if value { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { loginError = error.localizedDescription }
        login = SMAppService.mainApp.status == .enabled
        if SMAppService.mainApp.status == .requiresApproval {
            loginError = "请在系统设置的登录项中允许 Codex Monitor。"
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}

struct Badge: View {
    var body: some View {
        Image(systemName: "waveform.path.ecg").font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Color(red: 0.41, green: 1, blue: 0.81))
            .frame(width: 30, height: 30)
            .background(LinearGradient(colors: [Color(red: 0.10, green: 0.31, blue: 0.30),
                                                Color(red: 0.05, green: 0.12, blue: 0.16)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 9))
    }
}

struct Meter: View {
    let label: String
    let symbol: String
    let ratio: Double?
    let color: Color
    let detail: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(label, systemImage: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            Text(percent(ratio, precision: 1)).font(.system(size: 26, weight: .semibold, design: .rounded)).monospacedDigit()
            GeometryReader { g in
                Capsule().fill(color.opacity(0.15))
                    .overlay(alignment: .leading) {
                        Capsule().fill(color).frame(width: g.size.width * max(0,min(1,ratio ?? 0)))
                    }
            }.frame(height: 6)
            Text(detail).font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.72)
        }.padding(13).frame(maxWidth: .infinity, alignment: .leading)
            .background(color.opacity(0.075), in: RoundedRectangle(cornerRadius: 13))
    }
}

struct Overview: View {
    @ObservedObject var model: Model
    var s: Snapshot { model.snapshot }
    var u: Usage { s.usage }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text(s.selected?.name ?? "等待本地会话").font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    HStack(spacing: 6) {
                        Image(systemName: "folder")
                        Text(s.selected?.project ?? "—").fixedSize(horizontal: false, vertical: true)
                        if let name = s.selected?.model, !name.isEmpty {
                            Text("·")
                            Text(name).lineLimit(1)
                        }
                    }.font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                Button {
                    if model.pin == nil { model.page = 1 } else { model.select(nil) }
                } label: {
                    Label(model.pin == nil ? "跟随中" : "取消锁定", systemImage: model.pin == nil ? "scope" : "pin.fill")
                        .font(.caption.weight(.medium)).padding(.horizontal, 9).padding(.vertical, 6)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                }.buttonStyle(.plain)
            }
            if let notice = s.notice {
                Label(notice, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Meter(label: "上下文占用", symbol: "circle.dotted", ratio: u.contextRatio,
                      color: contextColor(u.contextRatio), detail: countText(u.context) + " / " + countText(u.window))
                    .help("最近一次请求的总用量 ÷ 模型窗口上限，压缩后等待新记录。")
                Meter(label: "缓存命中率", symbol: "bolt.fill", ratio: u.hitRatio, color: violet,
                      detail: "命中 " + countText(u.measured ? u.cached : nil))
                    .help("会话累计缓存输入 ÷ 累计输入，按 Token 计算。")
            }
            VStack(spacing: 10) {
                item("arrow.down.left", "输入 Token", countText(u.measured ? u.input : nil))
                item("arrow.up.right", "输出 Token", countText(u.measured ? u.output : nil))
                item("arrow.down.right.and.arrow.up.left", "上下文压缩", u.measured ? "\(u.compactions) 次" : "—")
                Divider()
                item("clock", "5 小时额度重置", s.resets.fiveDetail)
                item("calendar", "每周额度重置", s.resets.weekDetail)
                Divider()
                if let git = s.repo {
                    item("arrow.triangle.branch", "当前分支", git.branch)
                    let sync = git.ahead.map { "↑ \($0)    ↓ \(git.behind ?? 0)" } ?? "无上游"
                    item("doc.text", "工作区", (git.changes == 0 ? "干净" : "\(git.changes) 项变更") + "    ·    " + sync)
                        .help("相对于本地上游引用的领先和落后数量，不联网更新。")
                } else {
                    item("arrow.triangle.branch", "当前分支", "未检测到 Git 仓库")
                }
            }.padding(.horizontal, 3)
        }
    }
    func item(_ icon: String, _ label: String, _ value: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon).frame(width: 16).foregroundStyle(.secondary)
            Text(label).foregroundStyle(.secondary).fixedSize()
            Spacer()
            Text(value).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.trailing).monospacedDigit().textSelection(.enabled).help(value)
        }.font(.system(size: 12))
    }
}

struct History: View {
    @ObservedObject var model: Model
    var body: some View {
        let items = model.snapshot.sessions.filter {
            (model.archived || !$0.archived) && (model.query.isEmpty || ($0.name + " " + $0.project).localizedCaseInsensitiveContains(model.query))
        }
        VStack(spacing: 10) {
            HStack {
                TextField("搜索会话或项目", text: $model.query).textFieldStyle(.roundedBorder)
                Toggle("含归档", isOn: $model.archived).font(.caption)
            }
            HStack {
                Text("\(items.count) 个会话").foregroundStyle(.secondary)
                Spacer()
                Button("恢复自动跟随") { model.select(nil) }.disabled(model.pin == nil)
            }.controlSize(.small)
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(items) { session in
                        let active = model.snapshot.selected?.id == session.id
                        let u = model.snapshot.summaries[session.id]
                        Button { model.select(session.id) } label: {
                            HStack(spacing: 8) {
                                Circle().fill(active ? jade : Color.secondary.opacity(0.22)).frame(width: 6, height: 6)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(session.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                                    Text((session.archived ? "归档 · " : "") + session.project)
                                        .lineLimit(1).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                                Label(percent(u?.contextRatio), systemImage: "circle.dotted")
                                    .foregroundStyle(contextColor(u?.contextRatio)).frame(width: 58)
                                Label(percent(u?.hitRatio), systemImage: "bolt.fill")
                                    .foregroundStyle(violet).frame(width: 56)
                            }.font(.caption).monospacedDigit().padding(8)
                                .background(Color.primary.opacity(active ? 0.08 : 0.025), in: RoundedRectangle(cornerRadius: 9))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).help("锁定显示此会话")
                    }
                }
            }.frame(height: 248)
            Text("点击锁定会话    ◌ 上下文占用    ϟ 缓存命中率").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct Preferences: View {
    @ObservedObject var model: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("状态栏", selection: $model.mode) {
                ForEach(Mode.allCases, id: \.rawValue) { m in Text(m.name).tag(m) }
            }.pickerStyle(.segmented)
            Text(model.mode == .attached
                 ? "仅在 ChatGPT 位于前台时显示。拖动后，状态条会跟随窗口移动。"
                 : "切换应用时仍然显示。拖动后，状态条会保留在屏幕上的指定位置。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Label("按住状态条任意位置拖动", systemImage: "hand.draw")
                Spacer()
                Button("重置位置") { model.reset() }
            }
            Divider()
            Toggle("登录时启动", isOn: Binding(get: { model.login }, set: { model.loginChange($0) }))
            if !model.loginError.isEmpty { Text(model.loginError).font(.caption).foregroundStyle(.orange) }
            Divider()
            Text("每秒检查会话与用量，每 5 秒检查 Git。只读取本机记录，不上传数据。多窗口时依据桌面端最近保存的会话，可在会话列表手动锁定。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.toggleStyle(.switch).controlSize(.small)
    }
}

struct Dashboard: View {
    @ObservedObject var model: Model
    var body: some View {
        VStack(spacing: 15) {
            HStack(spacing: 9) {
                Badge()
                Text("Codex Monitor").font(.system(size: 15, weight: .semibold, design: .rounded))
                Spacer()
                Button { model.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.plain).help("立即刷新").disabled(model.busy)
            }
            Picker("", selection: $model.page) {
                Text("概览").tag(0)
                Text("会话").tag(1)
                Text("设置").tag(2)
            }.labelsHidden().pickerStyle(.segmented)
            Group {
                switch model.page {
                case 1: History(model: model)
                case 2: Preferences(model: model)
                default: ScrollView { Overview(model: model).padding(.trailing, 3) }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Divider()
            HStack {
                Circle().fill(model.snapshot.selected == nil ? Color.orange : jade).frame(width: 6, height: 6)
                Text(model.pin != nil ? "已锁定会话" : model.snapshot.selected == nil ? "等待会话" : "自动跟随")
                Spacer()
                Button("退出 Codex Monitor") { NSApp.terminate(nil) }.buttonStyle(.plain)
            }.font(.caption).foregroundStyle(.secondary)
        }.padding(18).frame(width: 392, height: 584)
    }
}

struct Strip: View {
    @ObservedObject var model: Model
    static let width: CGFloat = 442
    private let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)

    func project(_ s: Snapshot) -> some View {
        HStack(spacing: 6) {
            Image(systemName: model.pin == nil ? "waveform.path.ecg" : "pin.fill").foregroundStyle(jade)
            Text(verbatim: s.selected?.project ?? "Codex Monitor")
                .fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
        }
    }

    func branch(_ repo: Repository) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "arrow.triangle.branch").foregroundStyle(.secondary)
            Text(verbatim: repo.branch).fixedSize(horizontal: false, vertical: true)
            if repo.changes > 0 {
                Text("● \(repo.changes)").font(.caption).foregroundStyle(.orange).fixedSize()
            }
        }
    }

    func reset(_ name: String, _ time: String) -> some View {
        HStack(spacing: 5) {
            Text(name).foregroundStyle(.secondary)
            Text(time)
        }.fixedSize()
    }

    var body: some View {
        let s = model.snapshot
        Button { model.show() } label: {
            VStack(alignment: .leading, spacing: 6) {
                if let repo = s.repo {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) {
                            project(s)
                            Divider().frame(height: 12)
                            branch(repo)
                        }.fixedSize()
                        VStack(alignment: .leading, spacing: 4) {
                            project(s)
                            branch(repo)
                        }
                    }
                } else {
                    project(s)
                }
                HStack(spacing: 8) {
                    HStack(spacing: 4) {
                        Image(systemName: "circle.dotted")
                        Text(percent(s.usage.contextRatio))
                    }.foregroundStyle(contextColor(s.usage.contextRatio)).fixedSize()
                    HStack(spacing: 4) {
                        Image(systemName: "bolt.fill")
                        Text(percent(s.usage.hitRatio))
                    }.foregroundStyle(violet).fixedSize()
                    Spacer(minLength: 0)
                    Divider().frame(height: 12)
                    Spacer(minLength: 0)
                    reset("5h 重置", s.resets.five)
                    Spacer(minLength: 0)
                    reset("周重置", s.resets.week)
                }.font(.system(size: 11, weight: .medium)).monospacedDigit()
            }.font(.system(size: 12, weight: .medium))
                .lineLimit(nil).multilineTextAlignment(.leading)
                .padding(.horizontal, 13).padding(.vertical, 9)
                .frame(width: Self.width - 2, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .background(.regularMaterial, in: shape)
            .overlay(shape.stroke(Color.primary.opacity(0.13), lineWidth: 1)).padding(1)
            .fixedSize()
    }
}
