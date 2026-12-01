# CraftCrown

Logitech Craft 키보드의 크라운(왼쪽 위 휠)을 원하는 기능으로 바꿔 주는 상주 프로그램입니다.
로그인할 때 자동으로 실행됩니다 (`~/Library/LaunchAgents/com.kyeokyeo.craftcrown.plist`).

## 설정 바꾸기

메뉴 막대의 다이얼 아이콘 → **크라운 설정…** 에서 앱별로 바꾸고 **저장**하면 바로 적용됩니다.
앱 추가는 왼쪽 아래 `+`, 단축키는 **녹화** 버튼을 누르고 원하는 키를 누르면 됩니다.

직접 고치고 싶다면 `config.json` 을 편집해도 됩니다:

저장하면 2초 안에 자동으로 반영됩니다. 재시작할 필요가 없습니다.

- `default`: 모든 앱에 공통으로 적용되는 동작
- `apps`: 앱별로 덮어쓰는 동작. 키는 앱 ID입니다 (예: `com.apple.Preview`).
  앱 ID는 터미널에서 `osascript -e 'id of app "앱이름"'`으로 확인할 수 있습니다.

### 제스처
| 키 | 언제 |
|---|---|
| `rotate_right` / `rotate_left` | 그냥 돌릴 때 |
| `press` | 눌렀다 뗄 때 (누른 채 돌리지 않았을 때만) |
| `press_rotate_right` / `press_rotate_left` | 누른 채 돌릴 때 |
| `hold` | 누르고 있는 동안 (지금은 `pan`만 지원) |

### 동작
| 예시 | 설명 |
|---|---|
| `{"type":"scroll","dy":-60}` | 스크롤 (dy 음수 = 아래로, dx = 가로 방향) |
| `{"type":"zoom","amount":0.05}` | 트랙패드 핀치 확대 (음수면 축소) |
| `{"type":"keys","keys":"cmd+shift+z"}` | 단축키 |
| `{"type":"media","key":"volume_up"}` | volume_up/down, mute, play, next, previous, brightness_up/down |
| `{"type":"shell","command":"open -a Safari"}` | 터미널 명령 실행 |
| `{"type":"pan","speed":1.5}` | (`hold` 전용) 누르고 있는 동안 마우스로 화면 잡고 끌기 |
| `{"type":"none"}` | 아무것도 안 함 |

모든 동작에 `"every": 2`를 붙이면 2칸마다 한 번씩만 실행됩니다.

## 코드 고치기

- 기능 코드: `src/core.swift`, 설정 창: `src/settings.swift`. 고친 뒤 `./install.sh`를 실행하면 macOS 권한이 그대로 유지됩니다.
- 실행기: `src/launcher.swift`. 이건 고칠 일이 거의 없습니다. 고쳤다면 `./install.sh --launcher`로 다시 만들어야 하고,
  이때는 손쉬운 사용·입력 모니터링 권한을 다시 켜야 합니다.
- 실행 기록: `~/Library/Logs/CraftCrown.log`

## 동작 원리

크라운을 HID++ 기본(native) 모드로 둡니다. 이 모드에서 크라운은 볼륨 업·다운과 재생 신호를 보냅니다.
프로그램은 Craft의 소비자 리포트(0x03)로 크라운 신호만 골라내고, 시스템으로 가는 볼륨·재생 이벤트는 막은 뒤
설정된 동작을 대신 실행합니다. 일반 키 입력(리포트 0x01)은 읽지 않습니다.
Logi Options+는 크라운을 다른 모드로 바꿔 버리므로 자동 실행을 꺼 두었습니다 (`launchctl disable`).
