// ./install.sh 가 실행: 새로 빌드한 dylib 의 설정 왕복 자가검사
import Foundation
guard let h = dlopen(CommandLine.arguments[1], RTLD_NOW), let s = dlsym(h, "craftcrown_selftest") else { print("dylib 불러오기 실패"); exit(1) }
exit(unsafeBitCast(s, to: (@convention(c) () -> Int32).self)())
