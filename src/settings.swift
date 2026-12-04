// CraftCrown 설정 창 — 메뉴 막대 아이콘에서 열고, config.json 을 고쳐 저장한다.
import AppKit
import SwiftUI

let gestureLabels: [(String, String)] = [
    ("rotate_right", "오른쪽으로 돌리기"),
    ("rotate_left", "왼쪽으로 돌리기"),
    ("press", "누르기 (클릭)"),
    ("press_rotate_right", "누른 채 오른쪽으로"),
    ("press_rotate_left", "누른 채 왼쪽으로"),
    ("hold", "누르고 있는 동안"),
]

let actionTypes: [(String, String)] = [
    ("inherit", "기본 설정 따름"), ("none", "아무것도 안 함"),
    ("up", "위로 스크롤"), ("down", "아래로 스크롤"), ("left", "왼쪽으로 스크롤"), ("right", "오른쪽으로 스크롤"),
    ("zoom_in", "확대"), ("zoom_out", "축소"),
    ("keys", "단축키"), ("media", "미디어 키"), ("shell", "터미널 명령"), ("pan", "화면 잡고 끌기"),
]

let mediaLabels: [(String, String)] = [
    ("volume_up", "볼륨 올리기"), ("volume_down", "볼륨 내리기"), ("mute", "음소거"),
    ("play", "재생/정지"), ("next", "다음 곡"), ("previous", "이전 곡"),
    ("brightness_up", "밝기 올리기"), ("brightness_down", "밝기 내리기"),
]

/// 화면에서 편집하는 한 동작. config.json 의 {"type":...} 와 1:1 로 오간다.
struct EditAction: Equatable {
    var kind = "inherit"
    var amount: Double = 60      // 스크롤 픽셀 / 확대 배율 / 끌기 속도
    var keys = ""
    var media = "play"
    var command = ""
    var every = 1

    init() {}
    init(_ d: [String: Any]?) {
        guard let d = d else { return }
        let num = { (k: String) in (d[k] as? NSNumber)?.doubleValue ?? 0 }
        every = max(1, (d["every"] as? NSNumber)?.intValue ?? 1)
        switch d["type"] as? String ?? "none" {
        case "scroll":
            // 엔진 부호: dy 양수=위, dx 양수=왼쪽
            let dx = num("dx"), dy = num("dy")
            if dx != 0 { kind = dx > 0 ? "left" : "right"; amount = abs(dx) } else { kind = dy < 0 ? "down" : "up"; amount = abs(dy) }
        case "zoom": kind = num("amount") < 0 ? "zoom_out" : "zoom_in"; amount = abs(num("amount"))
        case "pan": kind = "pan"; amount = (d["speed"] as? NSNumber)?.doubleValue ?? 1
        case "keys": kind = "keys"; keys = d["keys"] as? String ?? ""
        case "media": kind = "media"; media = d["key"] as? String ?? "play"
        case "shell": kind = "shell"; command = d["command"] as? String ?? ""
        default: kind = "none"
        }
    }

    /// nil = 기본 설정 따름 (JSON 에서 빠짐)
    var json: [String: Any]? {
        var d: [String: Any]
        switch kind {
        case "inherit": return nil
        case "up": d = ["type": "scroll", "dy": abs(amount)]
        case "down": d = ["type": "scroll", "dy": -abs(amount)]
        case "left": d = ["type": "scroll", "dx": abs(amount)]
        case "right": d = ["type": "scroll", "dx": -abs(amount)]
        case "zoom_in": d = ["type": "zoom", "amount": abs(amount)]
        case "zoom_out": d = ["type": "zoom", "amount": -abs(amount)]
        case "pan": d = ["type": "pan", "speed": amount]
        case "keys": d = ["type": "keys", "keys": keys]
        case "media": d = ["type": "media", "key": media]
        case "shell": d = ["type": "shell", "command": command]
        default: d = ["type": "none"]
        }
        if every > 1 { d["every"] = every }
        return d
    }

    mutating func setKind(_ k: String) {
        guard k != kind else { return }
        let old = kind  // 스크롤 방향만 바꿀 땐 양 유지
        kind = k
        switch k {  // 종류를 바꾸면 쓸 만한 기본값으로
        case "up", "down", "left", "right": if !["up", "down", "left", "right"].contains(old) { amount = 60 }
        case "zoom_in", "zoom_out": if !["zoom_in", "zoom_out"].contains(old) { amount = 0.05 }
        case "pan": amount = 1.5
        default: break
        }
    }
}

struct EditProfile: Identifiable {
    var id: String               // "default" 또는 앱 bundle id
    var actions: [String: EditAction]
    var icon: NSImage? {
        guard id != "default", let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
    var name: String {
        if id == "default" { return "기본 (모든 앱)" }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return id
    }
}

final class SettingsStore: ObservableObject {
    @Published var profiles: [EditProfile] = []
    @Published var selected: String? = "default"
    @Published var savedMessage = ""

    init() { reload() }

    func reload() {
        guard let data = try? Data(contentsOf: configURL),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        profiles = Self.decode(root)
    }

    static func decode(_ root: [String: Any]) -> [EditProfile] {
        func prof(_ id: String, _ d: [String: Any]) -> EditProfile {
            var a: [String: EditAction] = [:]
            // 기본 설정엔 "기본 따름"이 없으니 빠진 동작은 "아무것도 안 함"
            for (g, _) in gestureLabels { a[g] = d[g] == nil ? (id == "default" ? EditAction(["type": "none"]) : EditAction()) : EditAction(d[g] as? [String: Any]) }
            return EditProfile(id: id, actions: a)
        }
        var list = [prof("default", root["default"] as? [String: Any] ?? [:])]
        let apps = root["apps"] as? [String: Any] ?? [:]
        for id in apps.keys.sorted() { list.append(prof(id, apps[id] as? [String: Any] ?? [:])) }
        return list
    }

    static func encode(_ profiles: [EditProfile]) -> [String: Any] {
        func dict(_ p: EditProfile) -> [String: Any] {
            var d: [String: Any] = [:]
            for (g, a) in p.actions { if let j = a.json { d[g] = j } }
            return d
        }
        var apps: [String: Any] = [:]
        for p in profiles where p.id != "default" { apps[p.id] = dict(p) }
        return ["default": dict(profiles.first { $0.id == "default" } ?? EditProfile(id: "default", actions: [:])),
                "apps": apps]
    }

    func save() {
        do {
            let data = try JSONSerialization.data(withJSONObject: Self.encode(profiles),
                                                  options: [.prettyPrinted, .sortedKeys])
            try data.write(to: configURL, options: .atomic)
            loadConfig(force: true)
            savedMessage = "저장됨 — 바로 적용됐어요"
        } catch {
            savedMessage = "저장 실패: \(error.localizedDescription)"
        }
    }

    func addApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.prompt = "추가"
        guard panel.runModal() == .OK, let url = panel.url,
              let id = Bundle(url: url)?.bundleIdentifier else { return }
        if !profiles.contains(where: { $0.id == id }) {
            var a: [String: EditAction] = [:]
            for (g, _) in gestureLabels { a[g] = EditAction() }
            profiles.append(EditProfile(id: id, actions: a))
        }
        selected = id
    }

    func removeSelected() {
        guard let s = selected, s != "default" else { return }
        profiles.removeAll { $0.id == s }
        selected = "default"
    }
}

// MARK: - 단축키 녹화 버튼

let keyNames: [CGKeyCode: String] = {
    var r: [CGKeyCode: String] = [:]
    for (name, code) in keyCodes.sorted(by: { $0.key.count > $1.key.count }) { r[code] = name } // 짧은 이름 우선
    return r
}()

/// 녹화 상태는 창 하나에 하나뿐이라 공유 객체에 둔다 (이 SDK 는 @State 매크로를 못 씀)
final class KeyRecording: ObservableObject {
    static let shared = KeyRecording()
    @Published var active: String?   // 녹화 중인 행의 id
    var monitor: Any?

    func start(_ id: String, _ done: @escaping (String) -> Void) {
        stop()
        active = id
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let name = keyNames[CGKeyCode(e.keyCode)] else { return nil }
            var parts: [String] = []
            let f = e.modifierFlags
            if f.contains(.control) { parts.append("ctrl") }
            if f.contains(.option) { parts.append("alt") }
            if f.contains(.shift) { parts.append("shift") }
            if f.contains(.command) { parts.append("cmd") }
            done((parts + [name]).joined(separator: "+"))
            self?.stop()
            return nil
        }
    }

    func stop() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        active = nil
    }
}

struct KeyRecorder: View {
    let id: String
    @Binding var keys: String
    @ObservedObject var rec = KeyRecording.shared

    var body: some View {
        HStack {
            Text(keys.isEmpty ? "없음" : keys).font(.system(.body, design: .monospaced))
                .frame(minWidth: 120, alignment: .leading)
            Button(rec.active == id ? "키를 누르세요…" : "녹화") {
                if rec.active == id { rec.stop() } else { rec.start(id) { keys = $0 } }
            }
        }
    }
}

// MARK: - 화면

struct ActionRow: View {
    let label: String
    let gesture: String
    let isDefault: Bool
    @Binding var action: EditAction

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label).frame(width: 140, alignment: .leading)
                Picker("", selection: Binding(get: { action.kind }, set: { action.setKind($0) })) {
                    ForEach(actionTypes.filter { allowed($0.0) }, id: \.0) { Text($0.1).tag($0.0) }
                }
                .labelsHidden().frame(width: 180)
                detail
                Spacer()
            }
            if ["up", "down", "left", "right", "zoom_in", "zoom_out", "keys", "media", "shell"].contains(action.kind) && gesture.contains("rotate") {
                Stepper("\(action.every)칸마다 한 번", value: $action.every, in: 1...10)
                    .padding(.leading, 140).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    func allowed(_ k: String) -> Bool {
        if k == "inherit" { return !isDefault }
        if gesture == "hold" { return ["inherit", "none", "pan"].contains(k) }
        return k != "pan"
    }

    @ViewBuilder var detail: some View {
        switch action.kind {
        case "up", "down", "left", "right":
            TextField("", value: $action.amount, format: .number).frame(width: 60)
            Text("픽셀 (한 칸에 움직일 양)")
                .font(.caption).foregroundStyle(.secondary)
        case "zoom_in", "zoom_out":
            TextField("", value: $action.amount, format: .number).frame(width: 60)
            Text("한 칸에 (0.05 = 5%)").font(.caption).foregroundStyle(.secondary)
        case "pan":
            TextField("", value: $action.amount, format: .number).frame(width: 60)
            Text("속도").font(.caption).foregroundStyle(.secondary)
        case "keys": KeyRecorder(id: gesture, keys: $action.keys)
        case "media":
            Picker("", selection: $action.media) {
                ForEach(mediaLabels, id: \.0) { Text($0.1).tag($0.0) }
            }.labelsHidden().frame(width: 140)
        case "shell": TextField("예: open -a Safari", text: $action.command).frame(width: 240)
        default: EmptyView()
        }
    }
}

struct SettingsView: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        NavigationSplitView {
            List(store.profiles, selection: $store.selected) { p in
                Label {
                    Text(p.name)
                } icon: {
                    if let icon = p.icon { Image(nsImage: icon).resizable().frame(width: 18, height: 18) }
                    else { Image(systemName: p.id == "default" ? "globe" : "app") }
                }.tag(p.id)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
            HStack {
                Button { store.addApp() } label: { Image(systemName: "plus") }.help("앱 추가")
                Button { store.removeSelected() } label: { Image(systemName: "minus") }
                    .help("선택한 앱 삭제").disabled(store.selected == "default")
                Spacer()
            }.buttonStyle(.borderless).padding(8)
        } detail: {
            if let i = store.profiles.firstIndex(where: { $0.id == store.selected }) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(store.profiles[i].name).font(.title2).bold().padding(.bottom, 4)
                    Text(store.profiles[i].id == "default"
                         ? "앱별 설정이 없는 모든 앱에 적용돼요."
                         : "‘기본 설정 따름’으로 둔 동작은 기본 설정을 그대로 써요.")
                        .font(.caption).foregroundStyle(.secondary).padding(.bottom, 12)
                    ForEach(gestureLabels, id: \.0) { g, label in
                        ActionRow(label: label, gesture: g, isDefault: store.profiles[i].id == "default",
                                  action: Binding(get: { store.profiles[i].actions[g] ?? EditAction() },
                                                  set: { store.profiles[i].actions[g] = $0; store.savedMessage = "" }))
                        Divider()
                    }
                    Spacer()
                    HStack {
                        Text(store.savedMessage).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("되돌리기") { store.reload(); store.savedMessage = "" }
                        Button("저장") { store.save() }.keyboardShortcut("s").buttonStyle(.borderedProminent)
                    }
                }
                .padding(20)
            } else {
                Text("왼쪽에서 앱을 고르세요")
            }
        }
        .frame(minWidth: 820, minHeight: 520)
    }
}

// MARK: - 메뉴 막대 + 창

final class SettingsController: NSObject {
    static let shared = SettingsController()
    var statusItem: NSStatusItem?
    var window: NSWindow?

    func installMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "dial.medium", accessibilityDescription: "CraftCrown")
        let menu = NSMenu()
        menu.addItem(withTitle: "크라운 설정…", action: #selector(open), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "설정 파일 열기", action: #selector(openFile), keyEquivalent: "").target = self
        item.menu = menu
        statusItem = item
    }

    @objc func open() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 880, height: 560),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = "CraftCrown 크라운 설정"
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        window?.contentView = NSHostingView(rootView: SettingsView(store: SettingsStore()))  // 열 때마다 파일에서 새로 읽음
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    @objc func openFile() { NSWorkspace.shared.open(configURL) }
}

/// 설정 ↔ JSON 왕복이 값을 잃지 않는지 확인 (./install.sh 가 빌드 전에 실행)
@_cdecl("craftcrown_selftest")
public func craftcrownSelfTest() -> Int32 {
    // 크라운(다음 리포트 0~30ms) vs 키보드 볼륨 키(90ms 이상) 구별
    guard isCrownRotation(pendingAt: 0, now: 0.015), !isCrownRotation(pendingAt: 0, now: 0.09) else {
        print("selftest 실패: 크라운/볼륨 키 구별"); return 1
    }
    let sample: [String: Any] = [
        "default": ["rotate_right": ["type": "scroll", "dy": -60], "rotate_left": ["type": "scroll", "dy": 60],
                    "press": ["type": "media", "key": "play"], "press_rotate_right": ["type": "none"],
                    "press_rotate_left": ["type": "zoom", "amount": -0.1], "hold": ["type": "none"]],
        "apps": ["com.apple.Preview": ["hold": ["type": "pan", "speed": 1.5],
                                       "press_rotate_right": ["type": "zoom", "amount": 0.05],
                                       "press_rotate_left": ["type": "keys", "keys": "cmd+-", "every": 2],
                                       "rotate_left": ["type": "scroll", "dx": 30], "rotate_right": ["type": "scroll", "dy": -60],
                                       "press": ["type": "none"]]],
    ]
    let back = SettingsStore.encode(SettingsStore.decode(sample))
    let a = try! JSONSerialization.data(withJSONObject: sample, options: .sortedKeys)
    let b = try! JSONSerialization.data(withJSONObject: back, options: .sortedKeys)
    guard a == b else {
        print("selftest 실패\n기대: \(String(data: a, encoding: .utf8)!)\n결과: \(String(data: b, encoding: .utf8)!)")
        return 1
    }
    print("selftest 통과")
    return 0
}
