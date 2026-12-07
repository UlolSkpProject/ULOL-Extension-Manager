# SeoulSpace Extension Manager

> 2026년 서울시 디지털도시국 AI활용 공간 정보 구축 사업용 SketchUp Plugin

SketchUp 확장 프로그램을 설치하고 업데이트하는 도구입니다. 팀에 `.rbz` 파일을 매번 전달하지 않아도 배포 목록에서 필요한 확장을 찾을 수 있고, 인터넷이 없는 환경에서는 로컬 패키지 폴더를 사용할 수 있습니다.

## 주요 기능

- **온라인:** [배포 저장소](https://github.com/UlolSkpProject/ULOL-Extension-Repository)의 목록을 읽어 설치·업데이트 가능 상태를 표시합니다.
- **오프라인:** 지정한 폴더의 `.rbz` 안에 있는 패키지 정보를 읽어 배포 목록을 만듭니다. 온라인 목록을 불러오지 못하면 오프라인 모드로 전환합니다.
- **호환 패키지 선택:** 배포 목록에 여러 빌드(`artifacts`)가 있으면 현재 SketchUp의 Ruby ABI와 플랫폼에 맞는 파일을 선택합니다. Native 확장을 같은 버전의 호환 패키지로 교체해야 할 때도 파일 차이를 확인합니다.
- **설치 상태 관리:** 관리 대상 확장을 삭제하거나 SketchUp 시작 시 자동으로 불러올지 설정할 수 있습니다.

## 시작하기

1. [배포 저장소의 Manager 패키지](https://github.com/UlolSkpProject/ULOL-Extension-Repository/tree/main/rbz/ulol_extension_manager)에서 `.rbz` 파일을 받아 SketchUp **확장 프로그램 관리자 → 확장 프로그램 설치**로 설치합니다.
2. SketchUp을 다시 열고 **SeoulSpace 툴바**에서 **SeoulSpace Extension Manager**를 실행합니다.
3. 온라인 목록에서 확장을 선택하거나, 오프라인 모드에서 배포용 `.rbz`가 있는 폴더를 지정합니다. 임의의 RBZ가 아니라 Manager 패키지 메타데이터가 포함된 파일이 필요합니다.

## 배포 담당자 참고

각 확장의 배포 워크플로가 패키지와 메타데이터를 만들고, 배포 저장소의 `manifest.json`을 갱신합니다. 온라인 설치는 manifest를, 오프라인 설치는 RBZ 내부의 `seoul_space_package.json`을 기준으로 합니다. 호환 빌드가 있다면 manifest의 `artifacts`에 각 빌드의 플랫폼, Ruby ABI, 다운로드 경로와 체크섬을 기록합니다.

- [설치·업데이트 구현](ulol_extension_manager/update_service.rb) · [배포 워크플로](.github/workflows/deploy-extension.yml)
- [패키지 형식과 배포 규칙](https://github.com/UlolSkpProject/ULOL-Extension-Repository#rbz-패키지-규칙)
- [이전 README의 상세 설정·개발 참고](https://github.com/UlolSkpProject/ULOL-Extension-Manager/blob/306bb262945dfe5c72b712d0dad2f3d449d6b869/Readme.md) (해당 커밋 기준)
