// CraftCrown 실행기 — 한 번 빌드하면 바뀌지 않음 (macOS 권한 유지용)
// 실제 기능은 ~/CraftCrown/build/libCraftCrown.dylib 에 있고, 그것만 다시 빌드한다.
import Foundation
let lib = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("CraftCrown/build/libCraftCrown.dylib").path
guard let h = dlopen(lib, RTLD_NOW) else { print("불러오기 실패: \(String(cString: dlerror()))"); exit(1) }
guard let sym = dlsym(h, "craftcrown_main") else { print("craftcrown_main 없음"); exit(1) }
typealias Entry = @convention(c) () -> Void
unsafeBitCast(sym, to: Entry.self)()
