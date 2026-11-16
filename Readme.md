# SeoulSpace-Extension-Manager

> 팀 내 Custom SketchUp Extension의 설치 · 업데이트 · 삭제를 중앙에서 관리하는 SketchUp Ruby Extension

![Version](https://img.shields.io/badge/version-2.0.1-blue)
![SketchUp](https://img.shields.io/badge/SketchUp-2026-brightgreen)
![Ruby](https://img.shields.io/badge/Ruby-3.x-red)
![License](https://img.shields.io/badge/license-MIT-lightgrey)

![SeoulSpace-Extension-Manager UI](docs/images/preview.png)

---

## 목차

- [개요](#개요)
- [아키텍처](#아키텍처)
- [설치](#설치)
- [사용법 — 팀원](#사용법--팀원)
- [사용법 — 관리자 (Extension 배포)](#사용법--관리자-extension-배포)
  - [deploy-extension.yml 구성](#deploy-extensionyml-구성)
  - [배포 파이프라인 상세](#배포-파이프라인-상세)
  - [distribution 옵션](#distribution-옵션)
  - [visibility 옵션](#visibility-옵션)
- [manifest.json 스키마](#manifestjson-스키마)
- [파일 구조](#파일-구조)
- [개발 가이드](#개발-가이드)
  - [아키텍처 원칙](#아키텍처-원칙)
  - [Ruby ↔ JS 콜백 구조](#ruby--js-콜백-구조)
  - [새 Extension 등록 체크리스트](#새-extension-등록-체크리스트)
- [이미지 에셋 구성](#이미지-에셋-구성)

---

## 개요

기능 업데이트가 발생할 때마다 `.rbz` 파일을 직접 공유하고 팀 전체에 공지하는 반복 작업은 누락과 버전 혼재를 유발함.

SeoulSpace-Extension-Manager는 이 문제를 해소하기 위해 설계됨.

- **관리자**: GitHub Actions workflow를 실행하면 패키지 메타데이터를 포함한 `.rbz` 패키징 → `manifest.json` 갱신 → 배포 저장소 main 브랜치 반영까지 자동으로 처리됨.
- **팀원**: Manager UI에서 온라인 설치·업데이트하거나, 동일한 `.rbz` 파일이 담긴 오프라인 폴더를 선택하여 설치 가능. SketchUp 시작 시 업데이트 가능 항목이 있으면 Manager가 자동으로 팝업됨.

---

## 아키텍처

```
┌─────────────────────────────────────┐
│         각 Extension 레포            │
│  .github/workflows/                 │
│    deploy-extension.yml             │
│  (workflow_dispatch 수동 실행)       │
└────────────────┬────────────────────┘
                 │ GitHub Actions
                 ▼
┌─────────────────────────────────────┐
│    ULOL-Extension-Repository        │
│  manifest.json  ← 버전/메타 정보      │
│  rbz/           ← 패키징된 rbz       │
│  (GitHub Raw로 서빙)                 │
└────────────────┬────────────────────┘
                 │ HTTPS fetch (manifest + rbz)
                 ▼
┌─────────────────────────────────────┐
│      SeoulSpace-Extension-Manager         │
│      (SketchUp Ruby Extension)      │
│                                     │
│  UpdateService  ← 버전 비교, 설치     │
│  ManagerDialog  ← HtmlDialog UI     │
└─────────────────────────────────────┘
```

---

## 설치

최초 1회만 수동 설치가 필요함. 이후 업데이트는 Manager UI 내에서 처리 가능.

1. [Releases](https://github.com/UlolSkpProject/ULOL-Extension-Manager/releases) 페이지에서 `SeoulSpace-Extension-Manager-x.x.x.rbz` 다운로드
2. SketchUp → **확장 프로그램 관리자** → **확장 프로그램 설치** → `.rbz` 선택
3. SketchUp 재시작
4. 툴바 아이콘 또는 **Extensions → SeoulSpace-Extension-Manager** 실행

> **Note** 이후 Manager 자체 업데이트는 UI 내 **Update Available** 버튼으로 처리됨. rbz를 다시 수동 설치할 필요 없음.

---

## 사용법 — 팀원

| 상태 | Current 컬럼 | Runtime 컬럼 | Action 컬럼 |
|---|---|---|---|
| 미설치 | `Not Installed` (빨간색) | — | **Install** |
| 기존 Plugins 설치 | 현재 버전 표시 | — | **Migrate** + **Delete** |
| 업데이트 가능 | 현재 버전 표시 | **Load** / **Reload** | **Update** + **Delete** |
| 최신 | `Latest` (파란색) | **Load** / **Reload** | **Delete** |
| Disabled | — | — | 버튼 비활성화 |

1. SketchUp 시작 — 업데이트 가능 항목이 있으면 Manager 자동 팝업
2. 또는 툴바 아이콘 / Extensions 메뉴로 수동 실행
3. 목록에서 원하는 Extension의 Action 버튼 클릭
4. 확인 모달에서 최종 확인
5. 설치 후 **Load**로 즉시 실행하거나 **Load On Start**를 켜서 다음 SketchUp 시작 시 자동 실행
6. 업데이트는 **Reload**로 반영할 수 있으며, 실행 중인 Extension 삭제 또는 기존 Plugins 설치의 마이그레이션은 SketchUp 재시작 시 완전히 반영

### 오프라인 설치

1. 온라인 배포에 사용하는 것과 동일한 `.rbz` 파일을 한 폴더에 저장
2. Manager 하단의 **Offline Folder** 클릭
3. 해당 폴더 선택
4. 목록에서 `Offline` 표시가 붙은 Extension을 온라인 항목과 같은 방식으로 설치·업데이트·삭제

Manager는 선택한 폴더의 최상위 `.rbz` 파일만 검색하며 하위 폴더는 검색하지 않음. 각 RBZ 루트의 `seoul_space_package.json`을 읽어 패키지를 식별하고, loader와 source directory가 실제로 존재하는지 검증함. 온라인 설치는 이 파일을 읽지 않고 기존 `manifest.json` 정보만 사용함.

좌측 하단의 **Online / Offline** 스위치로 표시할 카탈로그를 선택할 수 있음. 온라인 manifest에 접속할 수 없으면 Manager가 자동으로 Offline 모드로 전환하고 스위치를 잠금. 다음에 Manager를 열었을 때 연결이 복구되어 있으면 스위치가 다시 활성화됨.

### Extension 설치 위치

Manager가 관리하는 Extension은 SketchUp 기본 RBZ 설치 API를 사용하지 않고 다음 전용 폴더에 압축 해제됨.

```ruby
plugins_dir = Sketchup.find_support_file('Plugins')
managed_root = File.join(plugins_dir, 'SeoulSpaceTools')
```

각 Extension은 충돌 없는 설치·업데이트·삭제를 위해 `SeoulSpaceTools/<extension_id>/` 아래에 분리하여 저장됨. Manager 자체는 SketchUp 시작 시 Manager를 불러올 루트 로더가 필요하므로 기존 Plugins 위치에서 자체 업데이트됨.

Manager 로드 0.5초 후 manifest 목록과 기존 Plugins 루트 설치를 대조함. 기존 Extension은 전용 폴더로 복사한 뒤 루트 로더를 제거하고, 실행 중인 기존 소스는 현재 세션 동안 유지했다가 다음 SketchUp 시작 시 정리함. 이 마이그레이션 확인이 끝난 후 자동 로드와 업데이트 확인을 시작함.

### 행 상세 펼치기

각 행 우측 `›` 버튼 클릭 시 Extension 설명과 Release Note를 인라인으로 확인 가능.

---

## 사용법 — 관리자 (Extension 배포)

### deploy-extension.yml 구성

각 Extension 레포의 `.github/workflows/deploy-extension.yml`에 아래와 같이 작성.

```yaml
name: Deploy Extension

on:
  workflow_dispatch:
    inputs:
      visibility:
        type: choice
        required: true
        default: visible
        options: [visible, hidden]

      distribution:
        type: choice
        required: true
        default: active
        options: [active, preview, deprecated, disabled]

permissions:
  contents: write

jobs:
  deploy:
    uses: UlolSkpProject/ULOL-Extension-Repository/.github/workflows/deploy-extension.yml@main
    with:
      extension_id: your_extension_id   # ← 수정
      loader_file: your_extension.rb    # ← 수정
  visibility: ${{ github.event_name == 'workflow_dispatch' && github.event.inputs.visibility || '' }}
  distribution: ${{ github.event_name == 'workflow_dispatch' && github.event.inputs.distribution || '' }}
    secrets:
      DEPLOY_TOKEN: ${{ secrets.DEPLOY_TOKEN }}
```

> **DEPLOY_TOKEN**: `ULOL-Extension-Repository`에 push 권한이 있는 PAT. 각 레포의 **Settings → Secrets → Actions**에 등록.

### 배포 파이프라인 상세

workflow 실행 시 아래 순서로 자동 처리됨.

```
1. Extension 레포 checkout
2. ULOL-Extension-Repository checkout (DEPLOY_TOKEN 사용)
3. extract_metadata.py
   └─ loader .rb 파일에서 상수 파싱
      EXTENSION_NAME, EXTENSION_VERSION,
      EXTENSION_CREATOR, EXTENSION_DESCRIPTION
4. build_rbz.sh
   └─ {loader_file} + {source_dir}/ + seoul_space_package.json
      → {ExtensionName}-{version}.rbz
5. update_manifest.py
   └─ manifest.json에 Extension 항목 upsert
      download_url 메타데이터 자동 생성
6. deploy_repo에 commit & push
   └─ 배포 저장소 main 브랜치 갱신
```

팀원이 다음 Manager 실행 시 갱신된 manifest를 fetch하여 최신 버전 감지.

### RBZ 내부 패키지 메타데이터

모든 배포 RBZ의 루트에는 `seoul_space_package.json`을 포함해야 함. 온라인 설치는 기존 manifest만 사용하며 이 파일을 무시하고, 오프라인 설치에서만 사용함. 따라서 온라인 배포 파일을 별도로 다시 패키징하지 않고 그대로 오프라인 배포할 수 있음.

```json
{
  "schema_version": 1,
  "id": "rm_helper",
  "name": "RM Color Helper",
  "version": "1.0.0",
  "loader": "rm_helper.rb",
  "source_dir": "rm_helper",
  "description": "공간별 SketchUp 재질 생성 및 적용 도구입니다.",
  "category": "SeoulSpace"
}
```

| 필드 | 필수 | 설명 |
|---|---|---|
| `schema_version` | ✅ | 현재 스키마 버전 `1` |
| `id` | ✅ | Extension 고유 식별자 |
| `name` | ✅ | Manager UI 표시 이름 |
| `version` | ✅ | `Gem::Version`으로 해석 가능한 버전 |
| `loader` | ✅ | RBZ 루트의 단일 `.rb` 로더 파일명 |
| `source_dir` | ✅ | RBZ 루트의 소스 디렉토리명 |
| `description` | ❌ | Manager UI 설명 |
| `category` | ❌ | Manager UI 카테고리. 생략하면 ID별 기본값 또는 `Etc` 사용 |

오프라인 폴더에서는 Manager 자체 패키지(`ulol_extension_manager`)를 설치할 수 없음.

### distribution 옵션

| 값 | UI 표시 | 설치 가능 | 비고 |
|---|---|---|---|
| `active` | 🟢 Active | ✅ | 정식 배포 |
| `preview` | 🔵 Preview | ✅ (경고 모달) | 테스트·베타 버전 |
| `deprecated` | 🟡 Deprecated | ✅ (경고 모달) | 신규 사용 비권장 |
| `disabled` | ⚫ Disabled | ❌ | 버튼 비활성화 |

### visibility 옵션

| 값 | 설명 |
|---|---|
| `visible` | Manager UI 목록에 표시됨 |
| `hidden` | manifest에는 존재하나 UI에 노출되지 않음 |

---

## manifest.json 스키마

`ULOL-Extension-Repository/manifest.json`에서 관리됨. 직접 편집하지 않고 배포 workflow를 통해 자동 갱신하는 것을 권장.

```json
{
  "schema_version": 1,
  "extensions": [
    {
      "id": "rm_helper",
      "name": "RM Color Helper",
      "version": "1.0.0",
      "creator": "DKIM",
      "description": "공간별 SketchUp 재질 생성 및 적용 도구입니다.",
      "loader": "rm_helper.rb",
      "source_dir": "rm_helper",
      "download_url": "https://raw.githubusercontent.com/UlolSkpProject/ULOL-Extension-Repository/refs/heads/main/rbz/rm_helper/RM_Color_Helper-1.0.0.rbz",
      "release_note": "RM Color Helper 1.0.0",
      "visibility": "visible",
      "distribution": "active"
    }
  ]
}
```

| 필드 | 필수 | 설명 |
|---|---|---|
| `id` | ✅ | Extension 고유 식별자. loader 파일명과 일치 권장. |
| `name` | ✅ | UI에 표시되는 이름. Ruby 상수 `EXTENSION_NAME`에서 자동 추출. |
| `version` | ✅ | `EXTENSION_VERSION`에서 자동 추출. `Gem::Version` 비교 사용. |
| `creator` | ✅ | `EXTENSION_CREATOR`에서 자동 추출. |
| `description` | ✅ | `EXTENSION_DESCRIPTION`에서 자동 추출. |
| `loader` | ✅ | SketchUp Plugins 폴더에 설치되는 `.rb` 파일명. |
| `source_dir` | ✅ | loader와 함께 설치되는 소스 디렉토리명. 삭제 시 사용. |
| `download_url` | ✅ | RBZ 파일명 메타데이터. Manager가 호스트를 무시하고 GitHub Raw 주소로 변환하여 다운로드. |
| `release_note` | ❌ | 행 상세에서 표시되는 릴리즈 노트. 문자열 또는 배열. |
| `visibility` | ✅ | `visible` / `hidden` |
| `distribution` | ✅ | `active` / `preview` / `deprecated` / `disabled` |

---

## 파일 구조

```
ulol_extension_manager.rb              ← Extension 등록 (loader)
ulol_extension_manager/
├── core.rb                            ← 진입점, 메뉴·툴바 등록
│                                         SketchUp 시작 1초 후 업데이트 감지 타이머
├── update_service.rb                  ← manifest fetch, 버전 비교
│                                         온라인/오프라인 rbz 설치·삭제
└── ui/
    ├── manager_dialog.rb              ← HtmlDialog 생명주기
    │                                     Ruby ↔ JS 콜백 처리
    ├── manager.html                   ← UI 진입점
    ├── manager.css                    ← 다크 테마 (DM Sans / DM Mono)
    ├── manager.js                     ← Extension 목록 렌더링, 액션 핸들러
    ├── modal.css                      ← 확인·알림 모달 스타일
    ├── modal.js                       ← 모달 로직 (showModal / showConfirmModal)
    ├── icons/
│   └── extension_manager.svg          ← 32×32 공용 Command 아이콘
└── seoul_space_toolbar.rb             ← SeoulSpace 공용 툴바 등록
```

---

## 개발 가이드

### 아키텍처 원칙

**1. 관심사 분리**

- `UpdateService`: 네트워크(manifest fetch, rbz 다운로드), RBZ 압축 해제, 파일시스템(설치·삭제), Load/Reload와 버전 비교.
- `ManagerDialog`: HtmlDialog 생명주기와 Ruby ↔ JS 콜백 연결만 담당. 비즈니스 로직은 `UpdateService`에 위임.
- `core.rb`: SketchUp 메뉴·툴바 등록, 시작 타이머. 최소한의 진입점 역할.

**2. 버전 비교**

`Gem::Version`을 사용하여 시맨틱 버전 비교를 수행함. 문자열 단순 비교(`"1.0.9" > "1.0.10"` 오류)를 방지.

```ruby
Gem::Version.new(remote_version) > Gem::Version.new(local_version)
```

**3. 설치된 버전 탐지**

전용 설치 폴더의 `.seoul_space_extension.json`을 기준으로 설치 여부와 버전을 판별함. 시작 시 기존 Plugins 위치의 Extension은 `Sketchup.extensions`의 **name**과 실제 `extension_path`를 확인한 뒤 자동으로 마이그레이션함.

```ruby
metadata_path = File.join(
  Sketchup.find_support_file('Plugins'),
  'SeoulSpaceTools',
  extension_id,
  '.seoul_space_extension.json'
)
```

**4. 시작 시 자동 감지**

`core.rb`에서 Manager 로드 완료 후 0.5초 타이머로 기존 설치 마이그레이션을 먼저 수행함. 마이그레이션과 이전 파일 정리가 끝난 뒤 Load On Start 항목을 로드하고 업데이트를 확인함.

```ruby
::UI.start_timer(0.5, false) do
  UpdateService.initialize_managed_extensions
  ManagerDialog.show_if_update_available
end
```

### Ruby ↔ JS 콜백 구조

```
JS → Ruby (sketchup.*)          Ruby → JS (execute_script)
─────────────────────────        ──────────────────────────
sketchup.ready()             →   renderExtensions(rows_json)
sketchup.install_extension() →   setManagerName(name_json)
sketchup.uninstall_extension →   setManagerVersion(version_json)
sketchup.open_release_note() →   setManagerDescription(desc_json)
sketchup.open_developer_page →   setManagerUpdateStatus(status_json)
sketchup.update_manager()    →   showModal(title, message, type)
```

**콜백 등록 예시**

```ruby
@dialog.add_action_callback('install_extension') do |_ctx, id, mode|
  install_extension(id, mode)
end
```

**JS에서 호출**

```javascript
sketchup.install_extension(id, mode);
```

### 새 Extension 등록 체크리스트

새 Extension을 Manager에 등록하려면 아래 순서를 따름.

- [ ] Extension 레포에 `.github/workflows/deploy-extension.yml` 추가
- [ ] loader `.rb` 파일에 아래 4개 상수 정의 확인
  - `EXTENSION_NAME`
  - `EXTENSION_VERSION`
  - `EXTENSION_CREATOR`
  - `EXTENSION_DESCRIPTION`
- [ ] `ULOL-Extension-Repository` 레포에 `DEPLOY_TOKEN` Secret 등록
- [ ] GitHub Actions → workflow 수동 실행 (`visibility: visible`, `distribution: active` 또는 `preview`)
- [ ] Manager UI에서 목록 및 Install 버튼 확인

---

## License

MIT License
