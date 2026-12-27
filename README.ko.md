# PotPlayer LM Studio 자막 번역 확장

[English](README.md) | 한국어

LM Studio의 OpenAI 호환 로컬 서버를 사용하는 PotPlayer 자막 번역 확장입니다.

## 주요 기능

- 로컬 LM Studio 서버의 `POST /v1/chat/completions`에 `"stream": false`로 요청하며, 서버가 스트리밍 응답을 반환하더라도 WHATWG SSE(`data: ...` / `[DONE]`) 폴백 파싱(다중 줄 `data:`, `event: error` 거부, 델타·요약 중복 제거)을 지원
- `http://localhost:1234`, `/v1`, `/v1/chat/completions` 형태의 URL 자동 정규화(URL 칸을 비우면 `DefaultBaseUrl` 사용)
- 자막 원문을 URL 인코딩하지 않고 JSON escape만 안전하게 적용
- 허용 목록 기반 자막 HTML/WebVTT 태그, ASS/SSA 제어코드, ASS `\N`·`\n`·`\h` 이스케이프를 최대 128개의 `ProtectionTokens` 임시 토큰으로 보호하며, 독립된 마크업 구간의 자연스러운 대상 언어 어순 재배치·열기/닫기 쌍 검증·교차/비-LIFO HTML 태그 쌍 거부·일반 `__POT_TAG_*__` 환각 토큰 감지를 지원합니다. 자막에 보호해야 할 마크업 조각이 `128`개를 초과하면(`>128`) 일부만 보호한 채 전송하지 않고 HTTP 요청 전에 안전하게 번역을 중단합니다.
- `<br>` 태그 변형(탭·여러 공백 포함)의 줄바꿈 정규화, 중첩 깊이까지 처리하는 `<think>` / `<thought>` 추론 블록 제거(주변 가시 텍스트는 보존하되 닫히지 않았거나 불일치하는 태그는 계속 거부), 비가시 콘텐츠 파트(`refusal`, `summary`, `summary_text`, `thinking`, `reasoning`, `thought`) 필터링, 영문 콜론 보호 장치가 포함된 고정점(fixed-point) 래퍼 정리, 마크업만 남거나 복구 불가능한 출력 거부(표시 및 캐시 제외)
- `finish_reason`(`error`, `content_filter`, `length`) 처리 및 접두 퍼센트(prefix-percent)·타이포그래피/비ASCII 문장부호(CJK 구분자, 수학·통화 기호, 유럽식 낮은 따옴표 포함) 오탐을 걸러내는 개선된 URL 인코딩 감지(`%20`, `%10-%20`, 따옴표/대시로 감싼 퍼센트 같은 일반 표현은 보존하면서 연결되거나 복합적으로 나타난 URL 인코딩 출력은 계속 감지) 기반 URL 인코딩 흔적(`%20`, `%0A`, `%2C`, `%2F`, `%3D`, `%3F`, `%5C`, `%7E` 등) 후처리
- 특정 언어에 종속되지 않는 프롬프트로 다양한 원본/대상 언어 지원
- 선택적 모델명과 Bearer API key(`key=`, `apiKey=`, `api_key=`) 지원
- 설명문·Markdown·URL 인코딩 토큰·손상된 보호 토큰 감지 시 선택적 자동 재시도
- 반복 자막 캐시로 중복 요청 감소
- 보안이 강화된 원자적 설치 스크립트와 릴리즈 zip 생성 스크립트 포함

## 요구 사항

- Windows용 PotPlayer
- 로컬 서버가 켜진 LM Studio
- LM Studio에 로드된 chat/instruct 모델(서버가 명시적 모델명을 요구하거나 허용하는 경우 제외)

## 설치

릴리즈 zip을 내려받았다면 zip 뷰어 안에서 직접 실행하지 말고 먼저 로컬 폴더에 압축을 푸세요. Windows에서 내려받은 파일이 차단된 경우 압축을 푼 폴더에서 차단을 해제할 수 있습니다.

```powershell
Get-ChildItem -LiteralPath . | Unblock-File
```

압축을 푼 폴더 또는 저장소 폴더에서 PowerShell을 관리자 권한으로 실행한 뒤:

```powershell
.\install_lmstudio_translator.ps1
```

선택적 설치 파라미터:

- `-SourcePath`: 설치할 `.as` 스크립트 경로(기본값: 스크립트 폴더의 `SubtitleTranslate - LM Studio.as`)
- `-DestinationPath`: 대상 `.as` 파일 경로(기본값: `C:\Program Files\DAUM\PotPlayer\Extension\Subtitle\Translate\SubtitleTranslate - LM Studio.as`, 상위 디렉터리가 이미 존재해야 하며 확장자는 `.as`여야 함)
- `-LogPath`: 설치 로그 파일 경로(기본값: 스크립트 폴더의 `install_lmstudio_translator.log`)

설치 동작 및 안전 검사:

- 같은 폴더의 고유 임시 파일(`*.tmp-codex-*`)로 먼저 스테이징한 뒤 설치 전후 SHA-256 해시를 검증하고 원자적으로 교체합니다. 교체 후 해시 불일치 또는 검증 실패 시 자동 롤백합니다(업그레이드 시 원래 `ReadOnly` 속성을 포함해 백업에서 복원, 신규 설치 시 검증되지 않은 대상 파일 삭제).
- 기존 PotPlayer 확장 파일이 있으면 교체 전에 자동 백업합니다.

```text
C:\Program Files\DAUM\PotPlayer\Extension\Subtitle\Translate\SubtitleTranslate - LM Studio.as.bak-codex-yyyyMMdd-HHmmssfff-<8hex>
```

- `Hidden`/`System` 속성의 원본·대상 파일, 리파스 포인트(심볼릭 링크/정션), UNC/네트워크 경로(`\\server\share`), NTFS 대체 데이터 스트림(`:`), 장치/확장 경로 접두사(`\\?\`, `\\.\`, 해석할 수 없는 Win32 장치 네임스페이스 별칭 `Volume{...}`·`GLOBALROOT`·`DosDevices`·`GLOBAL`·`HarddiskVolume*` 등은 오류 로그를 쓰지 않고 안전하게 실패), Windows 예약 장치 이름(`CON`, `PRN`, `AUX`, `NUL`, `CONIN$`, `CONOUT$`, `COM1`–`COM9`, `LPT1`–`LPT9`, 위첨자 `COM¹`–`COM³`·`LPT¹`–`LPT³`), 끝 점/공백 경로 세그먼트, 와일드카드, 동일 파일 충돌(Windows 8.3 짧은 이름 별칭 포함)을 거부합니다.

설치 후 PotPlayer를 재시작하세요.

### 롤백 / 제거

- **이전 버전으로 롤백**: PotPlayer의 `Extension\Subtitle\Translate\` 폴더에서 `SubtitleTranslate - LM Studio.as`를 `SubtitleTranslate - LM Studio.as.bak-codex-yyyyMMdd-HHmmssfff-<8hex>` 백업 파일로 되돌린 뒤 PotPlayer를 재시작하세요.
- **제거**: PotPlayer의 `Extension\Subtitle\Translate\` 폴더에서 `SubtitleTranslate - LM Studio.as`(및 더 이상 필요 없는 `*.bak-codex-*` 백업 파일)를 삭제한 뒤 PotPlayer를 재시작하세요.

## LM Studio 설정

1. LM Studio를 엽니다.
2. 사용할 chat/instruct 모델을 로드합니다.
3. Local Server를 시작합니다.
4. PotPlayer에서 `LM Studio 번역` 자막 번역 확장을 선택합니다(영문 UI에서는 `LM Studio translate`).
5. 로그인 창의 URL 칸에 서버 주소를 입력합니다(비워 두면 `DefaultBaseUrl`인 `http://localhost:1234`를 사용합니다).

자주 쓰는 URL:

```text
http://localhost:1234
http://localhost:1234/v1
http://localhost:1234/v1/chat/completions
```

확장은 위 URL 형태를 내부에서 단일 패스 접미사 제거 방식으로 정규화합니다. 끝에 붙은 `/v1` 또는 `/v1/chat/completions` 접미사를 한 번만 제거하므로, `http://localhost:1234/v1/chat/completions`는 `http://localhost:1234/`로, `http://localhost:1234/v1/v1`은 `http://localhost:1234/v1/`로 정규화되며, `http://localhost:1234/v1/v1/v1`은 반복 `/v1` 구간을 계속 제거하지 않으므로 `/v1/v1/`이 그대로 남습니다.

## 로그인 옵션

첫 번째 입력 칸은 서버 URL입니다. 비워 두면 `DefaultBaseUrl`(`http://localhost:1234`)로 자동 대체됩니다.

두 번째 입력 칸은 선택 사항이며 세미콜론(`;`)으로 구분한 옵션을 받을 수 있습니다. 옵션 이름은 대소문자를 구분하지 않습니다.

```text
model=your-model-name
key=your-api-key
apiKey=your-api-key
api_key=your-api-key
model=your-model-name;key=your-api-key
```

- Bearer API key 옵션은 `key=`, `apiKey=`, `api_key=` 별칭을 모두 지원합니다.
- `;`가 옵션 구분자이므로 값 안에 `;`가 포함되면 `;` 위치에서 분리됩니다.
- 인식되는 옵션 이름 없이 텍스트만 입력하면 API key로 처리합니다.

LM Studio는 보통 API key가 필요 없습니다. `key=` / `apiKey=` / `api_key=` 옵션은 다른 OpenAI 호환 서버를 사용할 때 유용합니다.

보안 참고: 실제 PotPlayer `PotPlayer64.dll` 테스트에서 `HostOpenHTTP`가 HTTP 리디렉션을 따라가며 `Authorization` 헤더를 전달하는 것이 확인되었습니다. `key=` / `apiKey=` / `api_key=`(또는 API key만 입력)는 신뢰할 수 있는 서버에만 설정하세요.

## 주요 설정

`SubtitleTranslate - LM Studio.as` 상단에서 기본값을 수정할 수 있습니다.

```angelscript
string DefaultBaseUrl = "http://localhost:1234";
string DefaultModel = "";
string RequestTemperature = "0.2";
string RequestMaxTokens = "4096";
string RequestTopP = "0.9";
string RequestFrequencyPenalty = "0";
string RequestPresencePenalty = "0";
bool EnableRequestTimeout = true;
int RequestTimeoutMs = 30000;
bool DebugMode = false;
bool ProtectSubtitleMarkup = true;
bool EnableQualityRetry = true;
int MaxQualityRetries = 1;
bool EnableSubtitleCache = true;
int MaxCacheItems = 256;
```

설정 메모:

- `DefaultModel`을 비워두면 LM Studio에서 현재 로드된 모델을 사용합니다.
- 서버가 모델명을 요구하면 `DefaultModel`을 설정하거나 로그인 옵션에 `model=...`을 입력하세요.
- 서버 URL은 `http://` 또는 `https://`만 허용되며 최대 `2048`자까지 지원합니다(`localhost`, 점 표기 10진 IPv4, 대괄호 IPv6, LAN 호스트명 지원). 자격 증명(`@`), 쿼리 문자열(`?`), 프래그먼트(`#`), 백슬래시, 공백/제어 문자, 16진수/혼합 기수 IPv4 표기, RFC 3986 경로 허용 목록 외 문자, 퍼센트 인코딩된 제어/구분자 바이트, 경로 탐색 세그먼트는 거부되며, URL 정규화는 단일 패스 접미사 제거 방식으로 끝에 붙은 `/v1` 또는 `/v1/chat/completions`를 최대 한 번만 제거합니다(`/v1/v1`은 `/v1/`이 되지만 `/v1/v1/v1`은 반복 제거되지 않습니다).
- API key와 HTTP 헤더는 RFC 9110 US-ASCII 허용 목록을 적용합니다(앞뒤 공백 제거 후 `api_key <= 4096`자, 헤더 `<= 8192`자). 내부 공백이나 제어 문자가 포함된 키는 거부됩니다.
- 숫자 샘플링 설정은 JSON 직렬화 전에 엄격하게 검증됩니다(`RequestTemperature` `0.0`–`2.0`, `RequestMaxTokens` `1`–`1000000`, `RequestTopP` `(0.0, 1.0]`이며 `0` / `0.0`은 `0.9`로 대체, `RequestFrequencyPenalty`·`RequestPresencePenalty` `-2.0`–`2.0`). 빈 문자열(`""`)로 설정하면 해당 필드를 JSON 요청에서 생략하며, 비어 있지 않은 잘못된 값은 안전한 기본값으로 대체됩니다(`RequestTemperature`, `RequestTopP` 같은 비음수 설정은 `-`로 시작하면 기본값으로 대체). 부호가 있는 페널티 설정은 `-0` / `-0.0`을 `0`으로 정규화합니다.
- 요청 본문에는 `"stream": false`가 포함되며, 서버가 여전히 SSE(`data: ...` / `[DONE]`) 형식으로 응답해도 WHATWG SSE 폴백 파싱(다중 줄 `data:` 이벤트 지원, `event: error` 스트림 거부, 스트리밍 델타와 최종 요약 페이로드 중복 제거)을 수행합니다. `finish_reason`이 `error`, `content_filter`, `length`인 응답은 명시적으로 처리하여 잘리거나 차단된 출력이 정상 번역으로 통과하지 않도록 합니다.
- `ProtectSubtitleMarkup`은 허용 목록 기반 자막 HTML/WebVTT 태그(`<i>`, `</font>` 등), ASS/SSA 제어코드(`{\an8}` 등), ASS `\N`·`\n`·`\h` 이스케이프를 최대 128개의 `ProtectionTokens` 임시 토큰으로 보호합니다. 자막에 보호해야 할 마크업 조각이 `128`개를 초과하면(`>128`) 일부만 보호한 채 전송하지 않고 HTTP 요청 전에 안전하게 번역을 중단합니다. 열기/닫기 쌍 검증·교차/비-LIFO HTML 태그 쌍 거부와 일반 `__POT_TAG_*__` 환각 토큰 감지를 유지한 채 독립 마크업 구간의 자연스러운 대상 언어 어순 재배치를 허용하며, `<br>` 태그 변형(탭·여러 공백 포함)을 줄바꿈으로 정규화하고, 중첩 깊이까지 처리하는 `<think>` / `<thought>` 블록 제거(주변 가시 텍스트는 보존하되 닫히지 않았거나 불일치하는 태그는 계속 거부)를 수행하며, 비가시 콘텐츠 파트(`refusal`, `summary`, `summary_text`, `thinking`, `reasoning`, `thought`)를 걸러내고, 영문 콜론 보호 장치가 적용된 고정점(fixed-point) 래퍼 정리와 접두 퍼센트(prefix-percent)·타이포그래피/비ASCII 문장부호(CJK 구분자, 수학·통화 기호, 유럽식 낮은 따옴표 포함) 오탐을 걸러내는 URL 인코딩 휴리스틱(`%20`, `%10-%20`, 따옴표/대시로 감싼 퍼센트 같은 일반 표현은 보존하면서 연결되거나 복합적으로 나타난 URL 인코딩 출력은 계속 감지)을 적용하며, 마크업만 남거나 복구 불가능한 출력은 표시하거나 캐시하지 않고 거부합니다.
- `EnableQualityRetry`는 `%20`, 설명문, Markdown, 보호 토큰 누락/손상 같은 이상 출력이 감지될 때 다시 요청합니다(`MaxQualityRetries`는 `0`–`5` 범위로 제한).
- `EnableSubtitleCache`는 같은 URL·모델·원본/대상 언어에서 반복되는 자막에 대해 로그아웃 또는 확장 언로드 전까지 이전 번역을 재사용합니다(`MaxCacheItems`는 `0`–`4096` 범위로 제한되며 `<= 0`이면 캐시를 끕니다). 확장 언로드 시 `OnFinalize()`가 메모리 내 자격 증명과 캐시를 비웁니다.
- `DebugMode`는 문제를 찾을 때만 켜세요. 실패 메시지가 자막으로 보일 수 있으며(최대 `512` UTF-8 바이트), 활성 API 키·접두사 토큰(`sk-lm-`, `sk-or-`, `sk-proj-`, `sk-ant-`, `sk-svcacct-`, `gsk_`, `hf_`, `xai-`, `ghp_`, `gho_`, `github_pat_` 및 접미사가 16자 이상인 일반 `sk-` 토큰)·`Authorization` / `Proxy-Authorization` / `Cookie` / `Set-Cookie` 전체 값·`Bearer` 인증 정보(`Bearer token="..."` 순서 처리 포함)·URL 사용자 정보(`user:pa;ss@`, 사용자 정보 내 `'`, 이스케이프된 `:\/\/` 포함)·큰따옴표/작은따옴표/백틱으로 감싼 키-값 인증 정보 및 `cookie=` / `set-cookie=`·`bearer:` / `bearer=` 형식·JSON 이스케이프 따옴표/`api_key` 필드는 `[REDACTED]`로 가립니다.
- 모델 응답이 느리지만 결국 성공한다면 `RequestTimeoutMs`를 늘려 보세요(양수일 때 `1000`–`300000` ms 범위로 제한되며 `<= 0`이면 `30000`을 사용합니다).

## 릴리즈 zip 만들기

```powershell
.\build_release.ps1
```

출력:

```text
dist\potplayer-lmstudio-translate.zip
```

zip은 임시 아카이브를 통해 원자적으로 생성되며 정확한 평면 항목 수(5개), 대소문자 구분 파일명, 모든 항목의 SHA-256 다이제스트를 검증합니다. 또한 `-OutputDir`에 경로 안전 검사(UNC/네트워크 경로, 리파스 포인트, `-OutputDir` 위치의 기존 파일, 아카이브 경로의 기존 디렉터리 거부 포함)를 적용하며, `Hidden`/`System` 속성의 출력 디렉터리·원본 파일·기존 릴리즈 아카이브를 거부합니다. 포함되는 파일은 다음과 같습니다.

- `SubtitleTranslate - LM Studio.as`
- `install_lmstudio_translator.ps1`
- `README.md`
- `README.ko.md`
- `LICENSE`

## 로컬 검증

저장소 루트에서 다음 검증 스크립트를 실행할 수 있습니다.

```powershell
python tests/verify_angelscript.py
powershell -NoProfile -ExecutionPolicy Bypass -File tests/verify_powershell.ps1
```

## 라이선스

이 프로젝트는 MIT 라이선스로 배포됩니다. 자세한 내용은 [LICENSE](LICENSE)를 확인하세요.

## 문제 해결

### 번역이 나오지 않을 때

- LM Studio Local Server가 켜져 있는지 확인하세요.
- 모델이 로드되어 있는지 확인하세요.
- URL은 우선 `http://localhost:1234`로 시도하거나 비워 두고 `DefaultBaseUrl`을 사용해 보세요.
- 확장 파일 교체 후 PotPlayer를 재시작하세요.
- 필요하면 `DebugMode = true`로 바꿔 원인을 확인하세요.

### 다른 OpenAI 호환 서버를 사용할 때 실패하는 경우

- 두 번째 입력 칸에 `key=...`(또는 `apiKey=...`, `api_key=...`)를 입력하세요.
- 서버가 모델명을 요구하면 `model=...`을 입력하세요.
- 서버가 `/v1/chat/completions`를 지원하는지 확인하세요.

### `%20` 같은 문자가 계속 보일 때

이 확장은 원문 URL 인코딩을 하지 않고, 흔한 URL escape를 후처리합니다. 그래도 모델이 인코딩된 출력을 계속 만들면 더 낮은 temperature나 다른 모델을 사용해 보세요.

### 자막 태그가 변경되거나 사라짐

`ProtectSubtitleMarkup = true`를 유지하세요. 모델에 보내기 전에 HTML 태그와 ASS/SSA 제어코드를 최대 128개의 임시 토큰으로 보호하고, 독립된 마크업 구간의 어순 재배치를 허용하며, 마크업만 남거나 복구 불가능한 출력은 표시하거나 캐시하지 않고 거부합니다. 보호해야 할 마크업 조각이 `128`개를 초과하는 자막은 일부만 보호한 채 전송하지 않고 HTTP 요청 전에 안전하게 번역을 중단합니다.

### 번역이 너무 느림

- 더 작고 빠른 모델을 사용해 보세요.
- `RequestMaxTokens` 값을 줄여 보세요.
- 반복 자막에 대해 `EnableSubtitleCache = true`를 유지하세요.
- 모델이 응답은 하지만 시간이 오래 걸린다면 `RequestTimeoutMs`를 늘려 보세요.
