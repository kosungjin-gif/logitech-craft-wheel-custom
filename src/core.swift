// CraftCrown — Logitech Craft 크라운(왼쪽 위 휠)을 원하는 기능으로 바꿔 주는 상주 프로그램
//
// 동작 원리
//  1. 크라운을 HID++ "기본(native) 모드"로 둔다 → 크라운이 볼륨업/다운/재생 신호를 보냄
//  2. IOHID 로 Craft 의 소비자 리포트(0x03)를 받아 크라운 신호만 골라낸다
//  3. 시스템으로 가는 볼륨/재생 이벤트는 이벤트 탭에서 막고, 설정된 동작을 대신 실행한다
//  (크라운이 아닌 다른 볼륨 키 이벤트는 그대로 통과)

import AppKit
import Foundation
import IOKit.hid
import ApplicationServices


func log(_ s: String) {
    let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"
    print("[\(f.string(from: Date()))] \(s)")
}

let home = FileManager.default.homeDirectoryForCurrentUser
let configURL = home.appendingPathComponent("CraftCrown/config.json")
let debug = ProcessInfo.processInfo.environment["CRAFTCROWN_DEBUG"] != nil

// MARK: - 설정

struct Action {
    var type: String = "none"
    var dx: Double = 0, dy: Double = 0
    var keys: String = ""
    var key: String = ""
    var command: String = ""
    var speed: Double = 1
    var modifiers: String = ""
    var every: Int = 1
    var amount: Double = 0.05
    init(_ d: [String: Any]?) {
        guard let d = d else { return }
        type = d["type"] as? String ?? "none"
        dx = (d["dx"] as? NSNumber)?.doubleValue ?? 0
        dy = (d["dy"] as? NSNumber)?.doubleValue ?? 0
        keys = d["keys"] as? String ?? ""
        key = d["key"] as? String ?? ""
        command = d["command"] as? String ?? ""
        speed = (d["speed"] as? NSNumber)?.doubleValue ?? 1
        modifiers = d["modifiers"] as? String ?? ""
        every = max(1, (d["every"] as? NSNumber)?.intValue ?? 1)
        amount = (d["amount"] as? NSNumber)?.doubleValue ?? 0.05
    }
}

struct Profile {
    var actions: [String: Action] = [:]
}

let gestureNames = ["rotate_left", "rotate_right", "press", "press_rotate_left", "press_rotate_right", "hold"]

var defaultProfile = Profile()
var appProfiles: [String: Profile] = [:]   // bundle id → 덮어쓸 동작들
var configMTime: Date?

func parseProfile(_ d: [String: Any]) -> Profile {
    var p = Profile()
    for g in gestureNames where d[g] != nil { p.actions[g] = Action(d[g] as? [String: Any]) }
    return p
}

func loadConfig(force: Bool = false) {
    guard let attrs = try? FileManager.default.attributesOfItem(atPath: configURL.path),
          let mtime = attrs[.modificationDate] as? Date else { return }
    if !force, let m = configMTime, m == mtime { return }
    configMTime = mtime
    do {
        let data = try Data(contentsOf: configURL)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        defaultProfile = parseProfile(root["default"] as? [String: Any] ?? [:])
        appProfiles = [:]
        for (bid, v) in root["apps"] as? [String: Any] ?? [:] {
            if let d = v as? [String: Any] { appProfiles[bid] = parseProfile(d) }
        }
        log("설정 불러옴: 기본 + 앱별 \(appProfiles.count)개")
    } catch {
        log("설정 파일 오류 (이전 설정 유지): \(error.localizedDescription)")
    }
}

func action(for gesture: String) -> Action {
    let bid = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
    if let a = appProfiles[bid]?.actions[gesture] { return a }
    return defaultProfile.actions[gesture] ?? Action(nil)
}

// MARK: - 동작 실행

let synthTag: Int64 = 0xC0FFEE   // 우리가 만든 이벤트 표시 (탭에서 통과시키기 위해)

let mediaKeys: [String: Int32] = [
    "volume_up": 0, "volume_down": 1, "brightness_up": 2, "brightness_down": 3,
    "mute": 7, "play": 16, "next": 17, "previous": 18,
]

func postMedia(_ code: Int32) {
    for down in [true, false] {
        let flags = NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00)
        let data1 = Int((code << 16) | ((down ? 0xa : 0xb) << 8))
        guard let ev = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags,
                                          timestamp: 0, windowNumber: 0, context: nil,
                                          subtype: 8, data1: data1, data2: -1),
              let cg = ev.cgEvent else { continue }
        cg.setIntegerValueField(.eventSourceUserData, value: synthTag)
        cg.post(tap: .cghidEventTap)
    }
}

let keyCodes: [String: CGKeyCode] = [
    "a":0,"s":1,"d":2,"f":3,"h":4,"g":5,"z":6,"x":7,"c":8,"v":9,"b":11,"q":12,"w":13,"e":14,"r":15,
    "y":16,"t":17,"1":18,"2":19,"3":20,"4":21,"6":22,"5":23,"=":24,"9":25,"7":26,"-":27,"8":28,"0":29,
    "]":30,"o":31,"u":32,"[":33,"i":34,"p":35,"return":36,"enter":36,"l":37,"j":38,"'":39,"k":40,";":41,
    "\\":42,",":43,"/":44,"n":45,"m":46,".":47,"tab":48,"space":49,"`":50,"delete":51,"backspace":51,
    "escape":53,"esc":53,"f17":64,"f18":79,"f19":80,"f20":90,"f5":96,"f6":97,"f7":98,"f3":99,"f8":100,
    "f9":101,"f11":103,"f13":105,"f16":106,"f14":107,"f10":109,"f12":111,"f15":113,"home":115,
    "pageup":116,"forwarddelete":117,"f4":118,"end":119,"f2":120,"pagedown":121,"f1":122,
    "left":123,"right":124,"down":125,"up":126,
]

func postKeys(_ combo: String) {
    var flags: CGEventFlags = []
    var key: CGKeyCode?
    for raw in combo.lowercased().split(separator: "+").map({ $0.trimmingCharacters(in: .whitespaces) }) {
        switch raw {
        case "cmd", "command": flags.insert(.maskCommand)
        case "shift": flags.insert(.maskShift)
        case "alt", "opt", "option": flags.insert(.maskAlternate)
        case "ctrl", "control": flags.insert(.maskControl)
        case "fn": flags.insert(.maskSecondaryFn)
        case "plus": key = 24
        default: key = keyCodes[raw]
        }
    }
    guard let k = key else { log("알 수 없는 키: \(combo)"); return }
    let src = CGEventSource(stateID: .privateState)
    for down in [true, false] {
        guard let e = CGEvent(keyboardEventSource: src, virtualKey: k, keyDown: down) else { continue }
        e.flags = flags
        e.setIntegerValueField(.eventSourceUserData, value: synthTag)
        e.post(tap: .cghidEventTap)
    }
}

func modifierFlags(_ s: String) -> CGEventFlags {
    var f: CGEventFlags = []
    for m in s.lowercased().split(separator: "+") {
        switch m.trimmingCharacters(in: .whitespaces) {
        case "cmd", "command": f.insert(.maskCommand)
        case "shift": f.insert(.maskShift)
        case "alt", "opt", "option": f.insert(.maskAlternate)
        case "ctrl", "control": f.insert(.maskControl)
        default: break
        }
    }
    return f
}

func postScroll(dx: Double, dy: Double, flags: CGEventFlags = []) {
    // 픽셀 단위가 부드럽고 앱 호환성이 좋음. dy 양수 = 위로, 음수 = 아래로
    guard let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                          wheel1: Int32(dy), wheel2: Int32(dx), wheel3: 0) else { return }
    e.flags = flags
    e.setIntegerValueField(.eventSourceUserData, value: synthTag)
    e.post(tap: .cghidEventTap)
}


// 트랙패드 핀치(확대/축소) 제스처 흉내 — 양수 = 확대, 음수 = 축소
// NSEventTypeGesture(29) + kIOHIDEventTypeZoom(8), phase: 1 시작 / 2 진행 / 4 끝
var zoomActive = false
var zoomEndWork: DispatchWorkItem?

func postZoomEvent(_ magnification: Double, phase: Int64) {
    guard let e = CGEvent(source: nil) else { return }
    e.setIntegerValueField(CGEventField(rawValue: 55)!, value: 29)
    e.setIntegerValueField(CGEventField(rawValue: 110)!, value: 8)
    e.setIntegerValueField(CGEventField(rawValue: 132)!, value: phase)
    e.setDoubleValueField(CGEventField(rawValue: 113)!, value: magnification)
    e.post(tap: .cghidEventTap)
}

func postZoom(_ amount: Double) {
    if !zoomActive { postZoomEvent(0, phase: 1); zoomActive = true }
    postZoomEvent(amount, phase: 2)
    zoomEndWork?.cancel()
    let w = DispatchWorkItem { postZoomEvent(0, phase: 4); zoomActive = false }
    zoomEndWork = w
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: w)
}

var gestureCounts: [String: Int] = [:]

func perform(_ gesture: String) {
    let a = action(for: gesture)
    // "every": N → N칸 돌릴 때마다 한 번만 실행 (단계가 큰 확대 단축키 등)
    if a.every > 1 {
        let n = (gestureCounts[gesture] ?? 0) + 1
        gestureCounts[gesture] = n % a.every
        if n % a.every != 0 { return }
    }
    if debug { log("동작: \(gesture) → \(a.type)") }
    switch a.type {
    case "scroll": postScroll(dx: a.dx, dy: a.dy, flags: modifierFlags(a.modifiers))
    case "keys": postKeys(a.keys)
    case "zoom": postZoom(a.amount)
    case "media":
        if let c = mediaKeys[a.key] { postMedia(c) } else { log("알 수 없는 media key: \(a.key)") }
    case "shell":
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lc", a.command]; try? p.run()
    default: break
    }
}

// MARK: - 크라운 제스처 판별

var pressed = false
var rotatedWhilePressed = false
var lastCrownReport: CFAbsoluteTime = 0
// "hold": {"type":"pan"} — 누르고 있는 동안 마우스 움직임을 화면 잡고 끌기(스크롤)로 바꿈
var panning = false
var panSpeed: Double = 1
var pannedDistance: Double = 0

func pressBegan() {
    let h = action(for: "hold")
    if h.type == "pan" { panning = true; panSpeed = h.speed; pannedDistance = 0 }
}

func pressEnded() {
    let wasPanning = panning
    panning = false
    // 화면을 실제로 끌었거나 돌렸으면 "press"(클릭) 동작은 하지 않음
    if !rotatedWhilePressed && !(wasPanning && pannedDistance > 3) { perform("press") }
}

func crownUsage(_ usage: UInt8) {
    lastCrownReport = CFAbsoluteTimeGetCurrent()
    switch usage {
    case 0xE9: // 오른쪽(시계 방향)
        if pressed { rotatedWhilePressed = true; perform("press_rotate_right") } else { perform("rotate_right") }
    case 0xEA: // 왼쪽
        if pressed { rotatedWhilePressed = true; perform("press_rotate_left") } else { perform("rotate_left") }
    case 0xCD: // 누름 시작
        if !pressed { pressed = true; rotatedWhilePressed = false; pressBegan() }
    case 0x00: // 모두 뗌 (회전 한 칸이 끝날 때도 옴)
        break
    default:
        if debug { log(String(format: "미확인 usage 0x%02x", usage)) }
    }
}

// 키보드 볼륨 키(F12 등)도 크라운과 똑같이 E9/EA 를 보냄. 구별: 크라운은 다음 리포트가 40ms 안에 옴,
// 손가락으로 누른 키는 90ms 이상 뒤에 옴. 그래서 E9/EA 는 다음 리포트를 보고 나서 크라운인지 정함.
let crownGap: CFAbsoluteTime = 0.04
var pendingRotation: (usage: UInt8, at: CFAbsoluteTime)?
var lastCrownRotation: CFAbsoluteTime = 0   // 크라운 회전으로 확정된 시각 (이벤트 탭이 씀)

func isCrownRotation(pendingAt: CFAbsoluteTime, now: CFAbsoluteTime) -> Bool { now - pendingAt < crownGap }

// 누름 해제 판별: 0xCD 가 안 보이는 리포트가 오면 해제
func handleConsumerReport(_ bytes: [UInt8]) {
    let usages = bytes.dropFirst()
    let hasPress = usages.contains(0xCD)
    let now = CFAbsoluteTimeGetCurrent()
    if let p = pendingRotation {
        pendingRotation = nil
        if isCrownRotation(pendingAt: p.at, now: now) { lastCrownRotation = now; crownUsage(p.usage) }
        else if debug { log("키보드 볼륨 키로 판단 → 그대로 통과") }
    }
    for u in usages where u != 0 && u != 0xCD {
        if u == 0xE9 || u == 0xEA { pendingRotation = (u, now) } else { crownUsage(u) }
    }
    if hasPress { crownUsage(0xCD) }
    lastCrownReport = CFAbsoluteTimeGetCurrent()
    if pressed && !hasPress {
        pressed = false
        pressEnded()
    }
}

// MARK: - HID++ (크라운 모드를 native 로 유지)

var craft: IOHIDDevice?
var crownIndex: UInt8 = 0

func hidpp(_ bytes: [UInt8]) {
    guard let dev = craft else { return }
    var p = bytes + Array(repeating: 0, count: max(0, 20 - bytes.count))
    IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, CFIndex(p[0]), &p, p.count)
}

let reportBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)

func onReport(_ report: UnsafeMutablePointer<UInt8>, _ len: Int) {
    guard len > 0 else { return }
    let id = report[0]
    if id == 0x01 { return }                      // 일반 키 입력: 절대 보지 않음
    let bytes = Array(UnsafeBufferPointer(start: report, count: len))
    if debug && id != 0x03 { log("report " + bytes.map { String(format: "%02x", $0) }.joined(separator: " ")) }
    if id == 0x03 {
        if debug { log("consumer " + bytes.map { String(format: "%02x", $0) }.joined(separator: " ")) }
        handleConsumerReport(bytes)
    } else if id == 0x11 && len >= 6 {
        // 응답: [11 ff idx fn|swid ...]
        if bytes[2] == 0x00 && bytes[3] == 0x0e {         // root getFeature 응답
            crownIndex = bytes[4]
            log(String(format: "크라운 기능 위치: 0x%02x", crownIndex))
            ensureNative()
        } else if crownIndex != 0 && bytes[2] == crownIndex && bytes[3] == 0x1e { // getMode 응답
            if bytes[4] != 0x01 {
                log("크라운이 native 모드가 아님(\(bytes[4])) → native 로 전환")
                hidpp([0x11, 0xff, crownIndex, 0x2e, 0x01])
            }
        }
    }
}

func ensureNative() {
    guard craft != nil else { return }
    if crownIndex == 0 { hidpp([0x11, 0xff, 0x00, 0x0e, 0x46, 0x00]); return }
    hidpp([0x11, 0xff, crownIndex, 0x1e])
}

let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
func setupHID() {
    IOHIDManagerSetDeviceMatching(mgr, [kIOHIDVendorIDKey: 0x046d, kIOHIDProductIDKey: 0xb350,
                                        kIOHIDDeviceUsagePageKey: 0xff43] as CFDictionary)
    IOHIDManagerRegisterDeviceMatchingCallback(mgr, { _, _, _, dev in
        log("Craft 키보드 연결됨")
        craft = dev
        crownIndex = 0
        IOHIDDeviceRegisterInputReportCallback(dev, reportBuf, 64, { _, _, _, _, _, report, len in
            onReport(report, len)
        }, nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { ensureNative() }
    }, nil)
    IOHIDManagerRegisterDeviceRemovalCallback(mgr, { _, _, _, _ in
        log("Craft 키보드 연결 끊김"); craft = nil; crownIndex = 0
    }, nil)
    IOHIDManagerScheduleWithRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
}

// MARK: - 이벤트 탭: 크라운이 만든 볼륨/재생 이벤트를 시스템에 안 보냄

let crownSystemKeys: Set<Int> = [0, 1, 16]   // sound up, sound down, play
let window: CFAbsoluteTime = 0.15
var tapRef: CFMachPort?

func repostSystemEvent(_ data1: Int, _ flags: UInt) {
    guard let ev = NSEvent.otherEvent(with: .systemDefined, location: .zero,
                                      modifierFlags: NSEvent.ModifierFlags(rawValue: flags),
                                      timestamp: 0, windowNumber: 0, context: nil,
                                      subtype: 8, data1: data1, data2: -1),
          let cg = ev.cgEvent else { return }
    cg.setIntegerValueField(.eventSourceUserData, value: synthTag)
    cg.post(tap: .cghidEventTap)
}

let tapCallback: CGEventTapCallBack = { _, type, event, _ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let t = tapRef { CGEvent.tapEnable(tap: t, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    if type == .mouseMoved {
        guard panning else { return Unmanaged.passUnretained(event) }
        let dx = Double(event.getIntegerValueField(.mouseEventDeltaX)) * panSpeed
        let dy = Double(event.getIntegerValueField(.mouseEventDeltaY)) * panSpeed
        pannedDistance += abs(dx) + abs(dy)
        postScroll(dx: dx, dy: dy)   // 마우스를 내리면 내용도 내려감 (잡고 끄는 느낌)
        return nil                   // 커서는 제자리에
    }
    guard type.rawValue == 14 else { return Unmanaged.passUnretained(event) }   // NX_SYSDEFINED
    if event.getIntegerValueField(.eventSourceUserData) == synthTag { return Unmanaged.passUnretained(event) }
    guard let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else { return Unmanaged.passUnretained(event) }
    let key = (ns.data1 & 0xFFFF0000) >> 16
    guard crownSystemKeys.contains(key) else { return Unmanaged.passUnretained(event) }

    let now = CFAbsoluteTimeGetCurrent()
    // 볼륨은 "크라운 회전으로 확정"된 것만 막음 (키보드 볼륨 키는 통과), 재생은 크라운 신호 기준
    func crownTime() -> CFAbsoluteTime { key == 16 ? lastCrownReport : lastCrownRotation }
    if now - crownTime() < window { return nil }   // 방금 크라운 신호가 있었음 → 막기

    // 크라운 확정은 최대 40ms 뒤에 나니 잠깐 붙잡았다가, 크라운 것이 아니면 다시 보냄
    let data1 = ns.data1, flags = ns.modifierFlags.rawValue
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
        if crownTime() >= now - 0.02 { return }       // 크라운 것이었음 → 버림
        repostSystemEvent(data1, flags)
    }
    return nil
}

func installTap() -> Bool {
    let mask = CGEventMask(1 << 14) | CGEventMask(1 << CGEventType.mouseMoved.rawValue)
    guard let tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                      eventsOfInterest: mask, callback: tapCallback, userInfo: nil) else { return false }
    tapRef = tap
    let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
    CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
    return true
}

// MARK: - 시작

func startEverything() {
    IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
    if installTap() { log("이벤트 탭 설치됨") } else { log("이벤트 탭 실패 — 권한을 확인하세요 (10초 후 재시도)") }
}

var started = false
func tryStart() {
    if !started && AXIsProcessTrusted() {
        started = true
        startEverything()
    } else if !started {
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { tryStart() }
    }
}
@_cdecl("craftcrown_main")
public func craftcrownMain() {
    setvbuf(stdout, nil, _IOLBF, 0)
    NSApplication.shared.setActivationPolicy(.accessory)
    SettingsController.shared.installMenuBar()
    loadConfig(force: true)
    setupHID()
    let trusted = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    log("손쉬운 사용 권한: \(trusted ? "있음" : "없음 — 시스템 설정 > 개인정보 보호 및 보안 > 손쉬운 사용에서 CraftCrown 을 켜 주세요")")
    if IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) != kIOHIDAccessTypeGranted {
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        log("입력 모니터링 권한 요청함 — 시스템 설정에서 CraftCrown 을 켜 주세요")
    }

    tryStart()

    // 주기 작업: 설정 변경 감지, Options+ 가 모드를 되돌렸는지 확인
    Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
        loadConfig()
        ensureNative()
    }
    NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { ensureNative() }
    }

    log("CraftCrown 시작")
    NSApplication.shared.run()
}
