# Farm

Farm은 이 Mac에서 사용한 Codex 토큰을 잔디 달력으로 보여주는 macOS 메뉴바 앱입니다. 오늘 토큰 수와 5시간·주간 한도 사용률을 메뉴바에서 확인할 수 있습니다.

## 설치 및 실행

macOS 13 이상과 Swift 컴파일러가 필요합니다. Swift 컴파일러가 없다면 터미널에서 `xcode-select --install`로 Xcode Command Line Tools를 설치하세요.

```sh
git clone https://github.com/jesssiieee/Farm.git
cd Farm
./build.sh
open dist/Farm.app
```

빌드한 Farm을 Finder에서 열려면 프로젝트의 `dist` 폴더에서 `Farm.app`을 더블클릭하세요. 응용 프로그램 목록에서 실행하려면 `Farm.app`을 Finder의 **응용 프로그램** 폴더에 복사하세요.

## 사용법

1. 메뉴바의 새싹 아이콘을 클릭하세요. 새싹은 오늘 누적 토큰에 따라 자라고, 새로운 사용량이 기록되면 잠깐 움직입니다.
2. 상단의 **토큰**, **5시간**, **주간**을 눌러 지표를 바꾸세요. **토큰**은 오늘 누적 토큰 수를, **5시간**과 **주간**은 Codex가 마지막으로 기록한 한도 사용률과 기록에 포함된 초기화 시간을 보여줍니다. 초기화 시간이 지나면 새 기록을 기다립니다.
3. 잔디 칸을 클릭하면 해당 날짜의 토큰 수가 표시됩니다. **1년 보기**를 누르면 최근 52주를 볼 수 있습니다.
4. 종료하려면 팝오버 맨 아래의 **Farm 종료**를 누르세요. 업데이트할 때는 실행 중인 Farm을 종료한 뒤 새로 빌드한 앱을 여세요.

## 사용량 데이터

Farm은 기본적으로 `~/.codex/sessions`와 `~/.codex/archived_sessions`의 로컬 세션 기록을 읽습니다. 실행 환경에 `CODEX_HOME`이 설정되어 있으면 그 경로를 사용합니다. 기록은 5초마다 확인하고, Mac의 현지 시간대로 토큰을 날짜별로 합산합니다. 앱은 사용량을 외부로 전송하지 않습니다.

## Windows에서 실행

Windows 10 이상에서 [.NET 10 SDK](https://dotnet.microsoft.com/download/dotnet/10.0)를 설치한 뒤 PowerShell에서 실행하세요.

```powershell
git clone https://github.com/jesssiieee/Farm.git
cd Farm
dotnet publish Windows/Farm.csproj -c Release -r win-x64 --self-contained true
.\Windows\bin\Release\net10.0-windows\win-x64\publish\Farm.exe
```

Windows용은 작업 표시줄 오른쪽의 시스템 트레이에서 새싹을 클릭해 엽니다. 새싹이 보이지 않으면 숨겨진 아이콘 메뉴를 확인하세요. 우클릭 메뉴나 창의 **Farm 종료**에서 종료할 수 있습니다. Windows 사용자 폴더의 `.codex` 기록을 사용하며, `CODEX_HOME`이 설정되어 있으면 해당 경로를 사용합니다.
