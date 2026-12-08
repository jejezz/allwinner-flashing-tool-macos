# 데스크톱 릴리즈 (로컬 패키징)

릴리즈 산출물은 [`scripts/package.sh`](../scripts/package.sh)로 각 OS의
컴퓨터에서 만들어 하나의 GitHub 릴리즈에 올린다 —
[application-release-templates](https://github.com/jejezz/application-release-templates)
`conventions/workflow.md`의 "로컬 방식"이다. 예전의 GitHub Actions 워크플로
(`.github/workflows/release.yml`)는 지웠고, 태그를 push하는 것만으로는 아무 것도
게시되지 않는다. (파일 이름은 예전 링크를 살리려고 그대로 두었다.)

템플릿과 달리 이 저장소는 GUI가 `gui/`에 있고 Rust CLI 헬퍼(`aw-tool`)를 각
플랫폼 패키지에 동봉해야 한다. 이 앱만의 설정은 `scripts/package.sh` 맨 위
"this app" 블록에만 있다.

| OS | 하는 일 |
|---|---|
| 공통 | 태그 = `gui/pubspec.yaml` 버전 = `Cargo.toml` 버전인지, `app_identity.dart`의 표시 이름이 `PRODUCT_NAME`과 같은지, README가 규약을 따르는지, 번역이 빠짐없는지 빌드 전에 확인. 체크아웃이 태그와 다르면 멈춘다 |
| macOS | `cargo build --release --features vendored` → `flutter build macos` → 헬퍼 동봉(arm64인지 확인, 따로 서명) → Developer ID 서명 → DMG(`AllwinnerFlasher-<버전>-macos-arm64.dmg`) → 공증·스테이플 |
| Windows | `cargo build --release --features vendored` → `flutter build windows` → 헬퍼 동봉 → Inno Setup(`installer/windows/app.iss`) → `AllwinnerFlasher-<버전>-windows-x64-setup.exe` |
| Linux | `cargo build --release`(vendored 아님 — [aw-tool.md](aw-tool.md) "Linux" 참고) → `flutter build linux` → 헬퍼·아이콘·`.desktop`·`install.sh` 동봉 → `AllwinnerFlasher-<버전>-linux-x64.tar.gz` |

Flutter 버전은 `package.sh`의 `FLUTTER_VERSION`(3.47.1)과 같아야 한다.

## 실행 방법

버전을 올린 PR을 병합하고 `main`의 병합 커밋에 태그를 단다.

```bash
git tag v0.1.2
git push origin v0.1.2
```

그다음 macOS, Windows(Git Bash), Linux 컴퓨터에서 각각 태그와 같은 커밋을
체크아웃하고 실행한다.

```bash
git switch --detach v0.1.2
scripts/package.sh --upload v0.1.2
```

릴리즈가 없으면 **초안**으로 만들고(자동 생성 노트 +
`.github/release-notes-header.md`), 이 OS의 파일을 올리고 `SHA256SUMS.txt`에서 이 OS의 줄만 갱신한다. 세 OS를
모두 올린 뒤 게시한다 — 일부 OS 자산만 붙은 릴리즈가 공개되지 않게 하기 위해서다.

```bash
gh release edit v0.1.2 --draft=false
```

`--upload` 없이 `scripts/package.sh`만 실행하면 `dist/`에 만들기만 한다 (태그 전
빌드 확인용). 로컬의 `scripts/build-app.sh` / `scripts/build-app-windows.ps1`은
개발 빌드용이다 (v1.1.3까지 있던 `scripts/release.sh` / `release-windows.ps1`은
다른 이름으로 릴리즈를 만들 수 있어 지웠다).

## 컴퓨터마다 한 번 필요한 준비

빠진 것은 설치 명령과 함께 한 번에 확인할 수 있다.

```bash
scripts/package.sh --check
```

| OS | 준비 |
|---|---|
| 공통 | Flutter 3.47.1, Rust(`cargo`, https://rustup.rs), `gh auth login` |
| macOS | Xcode, CocoaPods, `brew install create-dmg`, 키체인에 "Developer ID Application" 인증서, 공증 정보 저장: `xcrun notarytool store-credentials daylight-notary --apple-id <Apple ID> --team-id <Team ID>` (앱 암호를 물어본다 — [appleid.apple.com](https://appleid.apple.com)에서 발급, 계정 비밀번호 아님) |
| Windows | Git for Windows, Visual Studio(C++를 사용한 데스크톱 개발), Inno Setup 6 — 인스톨러는 서명하지 않으므로 SmartScreen이 "확인되지 않은 게시자" 경고를 띄우지만 "추가 정보 → 실행"으로 넘어갈 수 있다 |
| Linux | `clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev libusb-1.0-0-dev` |

GitHub 시크릿은 쓰지 않는다. 서명 인증서와 공증 정보는 Mac의 키체인에만 있다
(`SIGN_IDENTITY`, `NOTARY_PROFILE` 환경 변수로 기본값을 바꿀 수 있다).

## 트러블슈팅

| 증상 | 원인 | 대처 |
|---|---|---|
| `tag ... does not match pubspec.yaml version` | 체크아웃이 태그 커밋이 아니거나 버전을 안 올림 | `git switch --detach vX.Y.Z` 후 다시 실행. 버전을 안 올렸다면 `scripts/bump-version.sh`로 올려 새 태그를 단다 |
| `Cargo.toml version ... does not match` | `Cargo.toml`과 `gui/pubspec.yaml` 버전이 다름 | `scripts/bump-version.sh`는 둘을 함께 올린다 — 손으로 고쳤다면 맞춘다 |
| macOS에서 서명 인증서를 못 찾음 | 키체인에 "Developer ID Application" 인증서가 없거나 만료됨 | `security find-identity -v -p codesigning`으로 확인, 인증서를 다시 가져온다 |
| `notarytool submit`이 "Invalid credentials" | 저장한 앱 암호가 만료/폐기됨 | 앱 암호를 새로 발급해 `xcrun notarytool store-credentials daylight-notary ...`를 다시 실행 |
| 공증 상태가 `Accepted`가 아니라 `Invalid` | 서명은 됐지만 Apple이 내용을 거부함(하드닝/secure timestamp 등) | `xcrun notarytool log <id> --keychain-profile daylight-notary`로 사유 확인. 번들에 얹은 `aw-tool`은 `--deep` 서명만으로 secure timestamp가 안 붙을 수 있어 `app_after_build`에서 따로 서명한다 |
| `aw-tool is not arm64` | Intel Mac이나 Rosetta 셸에서 `cargo`가 x86_64로 빌드함 | Apple Silicon Mac의 네이티브 셸에서 실행 |
| Windows에서 Inno Setup을 못 찾음 | Inno Setup 6이 기본 위치에 없음 | `winget install JRSoftware.InnoSetup`, 또는 `ISCC` 환경 변수로 `ISCC.exe` 경로 지정 |
| Rust `vendored`(macOS/Windows) 또는 일반(Linux) 빌드 실패 | C 컴파일러/빌드 도구가 없음 | macOS는 Xcode Command Line Tools, Windows는 Visual Studio Build Tools, Linux는 `libusb-1.0-0-dev`가 있는지 확인 |

## 나중에 Windows 코드 서명이 필요해지면

코드 서명 인증서(EV 인증서 권장 — SmartScreen 평판이 즉시 쌓임)로
`signtool.exe`를 호출하는 단계를 `scripts/package.sh`에 추가해야 한다. 지금은
이게 필요해지는 시점에, 그때 쓸 인증서를 기준으로 다시 설계하는 편이 낫다.
