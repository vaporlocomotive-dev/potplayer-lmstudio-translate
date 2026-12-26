# PotPlayer LM Studio Subtitle Translator

English | [한국어](README.ko.md)

PotPlayer subtitle translation extension for LM Studio's OpenAI-compatible local server.

## Features

- Uses `POST /v1/chat/completions` on a local LM Studio server with `"stream": false`, plus WHATWG SSE (`data: ...` / `[DONE]`) fallback parsing (multi-line `data:`, `event: error`, delta-vs-summary deduplication) if a server still streams responses.
- Accepts base URLs such as `http://localhost:1234`, `/v1`, or `/v1/chat/completions` (a blank URL field falls back to `DefaultBaseUrl`).
- Sends subtitle text without URL-encoding it first and escapes JSON safely before sending requests.
- Protects subtitle markup and control codes (allowlisted subtitle HTML/WebVTT tags, ASS/SSA override blocks, and ASS `\N`/`\n`/`\h` escapes) with up to 128 `ProtectionTokens` placeholders while allowing valid target-language reordering of independent markup spans, checking open/close pair integrity and rejecting crossed/non-LIFO HTML tag pairs, and catching hallucinated `__POT_TAG_*__` tokens. If a subtitle contains more than `128` markup fragments to protect (`>128`), translation aborts safely before sending an HTTP request rather than sending partially protected markup.
- Normalizes `<br>` tag variants (including tabs and multiple spaces) to newlines, strips `<think>` / `<thought>` reasoning blocks with nested block-depth handling (preserving surrounding visible text while still rejecting unclosed or mismatched tags), filters non-visible content parts (`refusal`, `summary`, `summary_text`, `thinking`, `reasoning`, `thought`), applies fixed-point wrapper cleanup with English colon safeguards, and rejects markup-only or unrecoverable output so it is neither displayed nor cached.
- Inspects `finish_reason` (`error`, `content_filter`, `length`) and strongly discourages/post-processes URL-encoded output tokens (such as `%20`, `%0A`, `%2C`, `%2F`, `%3D`, `%3F`, `%5C`, and `%7E`) using heuristics with improved prefix-percent and typographic-punctuation filtering (including expanded non-ASCII punctuation handling for CJK delimiters, math/currency symbols, and European low quotes) that preserve ordinary expressions such as `%20`, `%10-%20`, and quoted/dashed percentages while still detecting bridged or compound URL-encoded output.
- Keeps the prompt language-agnostic so it can be used for many source and target languages.
- Supports optional model selection and Bearer API keys (`key=`, `apiKey=`, `api_key=`).
- Can retry when the model returns wrappers, Markdown, URL-encoded tokens, or damaged placeholders.
- Caches repeated subtitles to reduce duplicate local model requests.
- Includes hardened atomic installer and release zip helper scripts.

## Requirements

- PotPlayer on Windows.
- LM Studio with the local server enabled.
- A loaded chat model in LM Studio, unless your server requires or accepts an explicit model name.

## Install

If you downloaded the release zip, extract the archive to a local folder first (do not run the script from inside the zip viewer). If Windows blocked downloaded files, unblock them in the extracted folder:

```powershell
Get-ChildItem -LiteralPath . | Unblock-File
```

Run PowerShell as administrator from the extracted or repository folder:

```powershell
.\install_lmstudio_translator.ps1
```

Optional installer parameters:

- `-SourcePath`: Path to the `.as` script to install (defaults to `SubtitleTranslate - LM Studio.as` in the script folder).
- `-DestinationPath`: Target `.as` file path (defaults to `C:\Program Files\DAUM\PotPlayer\Extension\Subtitle\Translate\SubtitleTranslate - LM Studio.as`; parent directory must already exist and extension must be `.as`).
- `-LogPath`: Path to the install log file (defaults to `install_lmstudio_translator.log` in the script folder).

Installer behavior and safety checks:

- Stages the copy to a unique sibling temporary file (`*.tmp-codex-*`), verifies SHA-256 hashes before and after placement, and performs an atomic replace; on post-install hash mismatch or verification failure, automatically rolls back (restoring from the backup on upgrades, including the original `ReadOnly` attribute when one was cleared, or removing the unverified file on fresh installs).
- Backs up any existing extension before replacing it:

```text
C:\Program Files\DAUM\PotPlayer\Extension\Subtitle\Translate\SubtitleTranslate - LM Studio.as.bak-codex-yyyyMMdd-HHmmssfff-<8hex>
```

- Rejects `Hidden`/`System` source and destination files, reparse points (symlinks/junctions), UNC/network paths (`\\server\share`), NTFS Alternate Data Streams (`:`), device/extended path prefixes (`\\?\`, `\\.\`, including unresolvable Win32 device-namespace aliases such as `Volume{...}`, `GLOBALROOT`, `DosDevices`, `GLOBAL`, and `HarddiskVolume*`, which fail closed without writing an error log), Windows reserved device names (`CON`, `PRN`, `AUX`, `NUL`, `CONIN$`, `CONOUT$`, `COM1`–`COM9`, `LPT1`–`LPT9`, and superscript `COM¹`–`COM³`/`LPT¹`–`LPT³`), trailing dot/space path segments, wildcards, and same-file collisions (including Windows 8.3 short-name aliases).

Restart PotPlayer after installation.

### Rollback / Uninstall

- **Rollback to a previous version**: In PotPlayer's `Extension\Subtitle\Translate\` folder, replace `SubtitleTranslate - LM Studio.as` with one of the `SubtitleTranslate - LM Studio.as.bak-codex-yyyyMMdd-HHmmssfff-<8hex>` backup files and restart PotPlayer.
- **Uninstall**: Delete `SubtitleTranslate - LM Studio.as` (and any `*.bak-codex-*` backups you no longer need) from PotPlayer's `Extension\Subtitle\Translate\` folder and restart PotPlayer.

## LM Studio Setup

1. Open LM Studio.
2. Load a chat/instruct model.
3. Start the local server.
4. In PotPlayer, select the `LM Studio translate` subtitle translation extension (Korean UI shows `LM Studio 번역`).
5. Enter your server URL in the login dialog (or leave it blank to use `DefaultBaseUrl`, `http://localhost:1234`).

Common URL values:

```text
http://localhost:1234
http://localhost:1234/v1
http://localhost:1234/v1/chat/completions
```

The extension normalizes these values internally with a single-pass trailing suffix strip: at most one trailing `/v1` or `/v1/chat/completions` suffix is removed once. For example, `http://localhost:1234/v1/chat/completions` becomes `http://localhost:1234/`, `http://localhost:1234/v1/v1` becomes `http://localhost:1234/v1/`, and `http://localhost:1234/v1/v1/v1` still leaves `/v1/v1/` because repeated `/v1` segments are not stripped iteratively.

## Login Options

The first login field is the server URL. Leaving it blank falls back to `DefaultBaseUrl` (`http://localhost:1234`).

The second login field is optional. It supports semicolon-separated (`;`) options whose names are case-insensitive:

```text
model=your-model-name
key=your-api-key
apiKey=your-api-key
api_key=your-api-key
model=your-model-name;key=your-api-key
```

- `key=`, `apiKey=`, and `api_key=` are accepted aliases for the Bearer API key.
- Because `;` is the option delimiter, values containing `;` are split at `;`.
- If the second field has text without a recognized option name, the extension treats it as an API key.

LM Studio usually does not require an API key. The `key=` / `apiKey=` / `api_key=` options are mainly useful for other OpenAI-compatible local or private servers.

Security note: testing against the real PotPlayer `PotPlayer64.dll` shows that `HostOpenHTTP` follows HTTP redirects and forwards the `Authorization` header. Only configure `key=` / `apiKey=` / `api_key=` (or a bare API key) for servers you trust.

## Configuration

User-editable defaults live near the top of `SubtitleTranslate - LM Studio.as`:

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

Notes:

- Leave `DefaultModel` empty to use the currently loaded LM Studio model.
- Set `DefaultModel` or use `model=...` in the login options when your server requires a model name.
- Server URLs must use `http://` or `https://` (`localhost`, dotted-decimal IPv4, bracketed IPv6, and LAN hostnames are supported) and are capped at `2048` characters. Embedded credentials (`@`), query strings (`?`), fragments (`#`), backslashes, whitespace/control characters, hex/mixed-radix IPv4 forms, non-RFC 3986 path characters, percent-encoded control/delimiter bytes, and path traversal segments are rejected; URL normalization uses a single-pass trailing suffix strip (at most one trailing `/v1` or `/v1/chat/completions` is removed, so `/v1/v1` becomes `/v1/` while `/v1/v1/v1` is not stripped iteratively).
- API keys and HTTP headers enforce RFC 9110 US-ASCII allowlists (`api_key <= 4096` characters after trimming, headers `<= 8192` characters); keys containing internal spaces or control characters are rejected.
- Numeric sampling settings are strictly validated before JSON serialization (`RequestTemperature` `0.0`–`2.0`, `RequestMaxTokens` `1`–`1000000`, `RequestTopP` `(0.0, 1.0]` where `0` / `0.0` falls back to `0.9`, `RequestFrequencyPenalty` and `RequestPresencePenalty` `-2.0`–`2.0`). Setting a sampling option to an empty string (`""`) omits that field from the JSON payload; invalid non-empty values fall back to safe defaults (for non-negative settings such as `RequestTemperature` and `RequestTopP`, a leading `-` falls back); signed penalty settings normalize `-0` / `-0.0` to `0`.
- Requests send `"stream": false`; if a server still replies with Server-Sent Events (`data: ...` / `[DONE]`), the extension falls back to WHATWG SSE parsing (supporting multi-line `data:` events, rejecting `event: error` streams, and deduplicating streamed deltas against final summary payloads). Responses with `finish_reason` set to `error`, `content_filter`, or `length` are handled explicitly so truncated or blocked replies are not silently accepted as complete translations.
- `ProtectSubtitleMarkup` replaces allowlisted subtitle HTML/WebVTT tags (such as `<i>`, `</font>`), ASS/SSA override blocks (such as `{\an8}`), and ASS `\N` / `\n` / `\h` escapes with temporary placeholders (`ProtectionTokens`, up to 128 tokens) before translation; if a subtitle contains more than `128` markup fragments to protect (`>128`), translation aborts safely before sending an HTTP request rather than sending partially protected markup. It allows valid target-language reordering of independent markup spans while checking open/close pair integrity and rejecting crossed/non-LIFO HTML tag pairs and hallucinated `__POT_TAG_*__` tokens, normalizes `<br>` tag variants (including tabs and multiple spaces) to newlines, strips `<think>` / `<thought>` blocks with nested block-depth handling (preserving surrounding visible text while still rejecting unclosed or mismatched tags), filters non-visible content parts (`refusal`, `summary`, `summary_text`, `thinking`, `reasoning`, `thought`), applies fixed-point wrapper cleanup with English colon safeguards, applies URL-encoding heuristics with improved prefix-percent and typographic-punctuation filtering (including expanded non-ASCII punctuation handling for CJK delimiters, math/currency symbols, and European low quotes) that preserve ordinary expressions such as `%20`, `%10-%20`, and quoted/dashed percentages while still detecting bridged or compound URL-encoded output, and rejects markup-only or unrecoverable output so it is not displayed or cached.
- `EnableQualityRetry` retries when output appears to include explanation wrappers, Markdown fences, URL-encoded tokens, or missing/damaged protected placeholders (`MaxQualityRetries` is clamped to `0`–`5`).
- `EnableSubtitleCache` reuses translations for repeated subtitle lines with the same URL, model, source language, and target language until logout or extension unload (`MaxCacheItems` is clamped to `0`–`4096`; `<= 0` disables caching). `OnFinalize()` clears cached translations and in-memory credentials on extension unload.
- Enable `DebugMode` only when troubleshooting. In debug mode, failures can be returned as visible diagnostic subtitle text (capped at `512` UTF-8 bytes) with sensitive data redacted as `[REDACTED]`, including active API keys, prefixed tokens (`sk-lm-`, `sk-or-`, `sk-proj-`, `sk-ant-`, `sk-svcacct-`, `gsk_`, `hf_`, `xai-`, `ghp_`, `gho_`, `github_pat_`, and generic `sk-` tokens with >= 16-character suffixes), full `Authorization` / `Proxy-Authorization` / `Cookie` / `Set-Cookie` header values, `Bearer` credentials (with `Bearer token="..."` ordering handled safely), URL userinfo (including `user:pa;ss@`, `'` in userinfo, and escaped `:\/\/`), quoted (double, single, or backtick) key/value credentials plus `cookie=` / `set-cookie=` and `bearer:` / `bearer=` forms, and JSON-escaped quotes / `api_key` fields.
- Increase `RequestTimeoutMs` if your model is slow (positive values are clamped to `1000`–`300000` ms; `<= 0` defaults to `30000`).

## Build Release Zip

Create a small distributable zip:

```powershell
.\build_release.ps1
```

Output:

```text
dist\potplayer-lmstudio-translate.zip
```

The zip is built atomically via a temporary archive, verified for exact flat entry count (5 entries), case-sensitive names, and SHA-256 digests of every entry, validates `-OutputDir` with path-safety checks (including rejecting UNC/network paths, reparse points, existing files at `-OutputDir`, and existing directories at the archive path), refuses `Hidden` or `System` output directories, source files, and existing release archives, and includes:

- `SubtitleTranslate - LM Studio.as`
- `install_lmstudio_translator.ps1`
- `README.md`
- `README.ko.md`
- `LICENSE`

## Local Verification

Run the local verification suites from the repository root:

```powershell
python tests/verify_angelscript.py
powershell -NoProfile -ExecutionPolicy Bypass -File tests/verify_powershell.ps1
```

## License

This project is licensed under the MIT License. See [LICENSE](LICENSE).

## Troubleshooting

### Nothing is translated

- Confirm LM Studio's local server is running.
- Confirm a model is loaded.
- Try `http://localhost:1234` as the URL (or leave it blank to use `DefaultBaseUrl`).
- Restart PotPlayer after replacing the extension file.
- Temporarily set `DebugMode = true` near the top of the script.

### The request fails when using another OpenAI-compatible server

- Add an API key in the second login field with `key=...` (or `apiKey=...` / `api_key=...`).
- Add a required model name with `model=...`.
- Confirm the server supports `/v1/chat/completions`.

### Output contains `%20` or other URL-encoded tokens

The extension already avoids URL-encoding subtitle input and post-processes common URL escape sequences. If a model still produces encoded text, try a different model or lower the temperature.

### Subtitle tags are changed or removed

Keep `ProtectSubtitleMarkup = true`. This protects HTML tags and ASS/SSA override blocks with up to 128 placeholders before sending text to the model, preserves valid reordering of independent markup spans, and rejects markup-only or unrecoverable output. Subtitles with more than `128` markup fragments to protect abort safely before any HTTP request is sent instead of sending partially protected markup.

### Translation is too slow

- Use a smaller/faster model.
- Reduce `RequestMaxTokens`.
- Keep `EnableSubtitleCache = true` for repeated subtitle lines.
- Increase `RequestTimeoutMs` if the model eventually responds but needs more time.
