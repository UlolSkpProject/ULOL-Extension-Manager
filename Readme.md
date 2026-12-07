# SeoulSpace Extension Manager

> 2026년 서울시 디지털도시국 AI활용 공간 정보 구축 사업용 SketchUp Plugin

SketchUp 확장 프로그램을 설치하고 업데이트하는 도구입니다. 팀에 `.rbz` 파일을 매번 전달하지 않아도 배포 목록에서 필요한 확장을 찾을 수 있고, 인터넷이 없는 환경에서는 로컬 패키지 폴더를 사용할 수 있습니다.

## 주요 기능

- **온라인:** [배포 저장소](https://github.com/UlolSkpProject/ULOL-Extension-Repository)의 목록을 읽어 설치·업데이트 가능 상태를 표시합니다.
- **오프라인:** 지정한 폴더의 `.rbz` 안에 있는 패키지 정보를 읽어 배포 목록을 만듭니다. 온라인 목록을 불러오지 못하면 오프라인 모드로 전환합니다.
- **호환 패키지 선택:** 배포 목록에 여러 빌드(`artifacts`)가 있으면 현재 SketchUp의 Ruby ABI와 플랫폼에 맞는 파일을 선택합니다. Native 확장을 같은 버전의 호환 패키지로 교체해야 할 때도 파일 차이를 확인합니다.
- **설치 상태 관리:** 관리 대상 확장을 삭제하거나 SketchUp 시작 시 자동으로 불러올지 설정할 수 있습니다.

## Manager 화면

![온라인 카탈로그의 확장 상태와 작업 버튼을 보여 주는 Manager 화면 예시](docs/images/manager-catalog-640w.png)

현재 HTML에 예시 카탈로그를 넣어 렌더링한 화면입니다. `Running`, `Update available`, `Not installed`, `Not loaded` 상태에 따라 작업 버튼이 달라집니다.

확장 목록은 이름·버전·현재 상태와 가능한 작업을 보여 줍니다. 목록에서 설치 또는 업데이트를 실행하고, 설치된 확장의 자동 로드 설정을 바꾸거나 관리 대상 확장을 삭제할 수 있습니다. 하단의 **Online / Offline** 전환과 **Offline Folder** 선택으로 패키지 공급원을 바꿉니다. 목록의 항목과 작업 버튼은 선택한 모드, 설치 상태, 호환 패키지 유무에 따라 달라집니다.

하단의 **User Manual**은 배포 저장소의 최신 사용 설명서 PDF를 엽니다.

오프라인 목록은 지정 폴더의 모든 RBZ를 임의로 설치하지 않습니다. RBZ 내부에 Manager가 읽을 수 있는 `seoul_space_package.json`이 있어야 합니다. 온라인 목록을 읽지 못하면 오프라인 모드로 전환되므로, 오프라인 폴더를 미리 지정해 두면 연결이 없는 환경에서도 패키지를 찾을 수 있습니다.

```mermaid
flowchart LR
  A[Manager] --> B{카탈로그 모드}
  B -->|Online| C[manifest.json]
  B -->|Offline| D[지정 폴더의 RBZ]
  C --> E[Ruby ABI·플랫폼 호환 파일 선택]
  D --> F[RBZ 내부 패키지 정보 확인]
  E --> G[상태 표시·설치·업데이트]
  F --> G
```
