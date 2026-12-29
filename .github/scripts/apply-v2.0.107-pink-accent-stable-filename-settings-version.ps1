param([Parameter(Mandatory = $true)][string]$ProjectRoot)
$ErrorActionPreference = 'Stop'
function Read-TextLf([string]$Path) { [regex]::Replace([System.IO.File]::ReadAllText($Path), "\r\n?", [string][char]10) }
function Write-TextLf([string]$Path, [string]$Content) { [System.IO.File]::WriteAllText($Path, $Content, [System.Text.UTF8Encoding]::new($false)) }
function Edit-Source([string]$RelativePath, [string]$Old, [string]$New, [string]$Label) {
    $path = Join-Path $ProjectRoot $RelativePath
    if (!(Test-Path -LiteralPath $path -PathType Leaf)) { throw "Required source file is missing: $RelativePath" }
    $content = Read-TextLf $path
    $Old = [regex]::Replace($Old, "\r\n?", [string][char]10)
    $New = [regex]::Replace($New, "\r\n?", [string][char]10)
    $first = $content.IndexOf($Old, [System.StringComparison]::Ordinal)
    if ($first -lt 0) { throw "Could not find expected source text for '$Label'." }
    if ($content.IndexOf($Old, $first + [Math]::Max(1, $Old.Length), [System.StringComparison]::Ordinal) -ge 0) {
        throw "Expected exactly one occurrence for '$Label'; refusing broad replacement."
    }
    Write-TextLf $path ($content.Substring(0, $first) + $New + $content.Substring($first + $Old.Length))
}

# Keep the executable path stable across versions so desktop shortcuts do not need to be recreated.
Edit-Source "CMakeLists.txt" 'project(ImageRenamerNative VERSION 2.0.106 LANGUAGES CXX)' 'project(ImageRenamerNative VERSION 2.0.107 LANGUAGES CXX)' 'CMake product version'
Edit-Source "CMakeLists.txt" 'set_target_properties(ImageRenamer PROPERTIES OUTPUT_NAME "ImageRenamer-Native-v2.0.106")' 'set_target_properties(ImageRenamer PROPERTIES OUTPUT_NAME "ImageRenamer")' 'stable executable filename'
Edit-Source "src/main.cpp" 'constexpr wchar_t kAppTitle[] = L"Image Renamer Native v2.0.106";' 'constexpr wchar_t kAppTitle[] = L"Image Renamer Native v2.0.107";' 'main window application version'
Edit-Source "src/main.cpp" 'HBRUSH hover = CreateSolidBrush(RGB(38, 49, 42));' 'HBRUSH hover = CreateSolidBrush(RGB(49, 35, 44));' 'pink-tinted sort menu hover color'
Edit-Source "src/main.cpp" 'HBRUSH accent = CreateSolidBrush(RGB(105, 218, 135));' 'HBRUSH accent = CreateSolidBrush(RGB(255, 105, 180));' 'pink sort menu accent'
Edit-Source "src/native_settings.cpp" 'L"設定・ショートカット",WS_CAPTION|WS_SYSMENU|WS_POPUP|WS_CLIPCHILDREN|WS_VSCROLL,' 'L"ImageRenamer.v2.0.107 -設定",WS_CAPTION|WS_SYSMENU|WS_POPUP|WS_CLIPCHILDREN|WS_VSCROLL,' 'settings window title includes app version'
Edit-Source "packaging/ImageRenamer-Native.iss" '#define AppVersion "2.0.105"' '#define AppVersion "2.0.107"' 'installer version metadata'
Edit-Source "packaging/ImageRenamer-Native.iss" '#define AppExe "ImageRenamer-Native-v2.0.105.exe"' '#define AppExe "ImageRenamer.exe"' 'installer uses stable executable filename'
Edit-Source "packaging/ImageRenamer-Native.iss" 'OutputBaseFilename=ImageRenamer-Native-v{#AppVersion}-Setup' 'OutputBaseFilename=ImageRenamer-Setup' 'stable installer filename'

# Keep the standalone source's own CI workflow aligned with the stable CMake output filename.
$buildWorkflowPath = Join-Path $ProjectRoot ".github/workflows/build-windows.yml"
if (!(Test-Path -LiteralPath $buildWorkflowPath -PathType Leaf)) { throw "Source Windows build workflow is missing." }
$buildWorkflow = Read-TextLf $buildWorkflowPath
$workflowReplacements = @(
    @{ Old = "build/Release/ImageRenamer-Native-v2.0.87.exe"; New = "build/Release/ImageRenamer.exe"; Count = 2 },
    @{ Old = "ImageRenamer-Native-v2.0.87-Windows-x64.zip"; New = "ImageRenamer-Windows-x64.zip"; Count = 2 },
    @{ Old = "ImageRenamer-Native-v2.0.87-Source.zip"; New = "ImageRenamer-Source.zip"; Count = 2 },
    @{ Old = "ImageRenamer-Native-v2.0.87-Windows-x64"; New = "ImageRenamer-Windows-x64"; Count = 1 },
    @{ Old = "ImageRenamer-Native-v2.0.87-Source"; New = "ImageRenamer-Source"; Count = 1 }
)
foreach ($replacement in $workflowReplacements) {
    $old = [string]$replacement.Old
    $new = [string]$replacement.New
    $expected = [int]$replacement.Count
    $count = [regex]::Matches($buildWorkflow, [regex]::Escape($old)).Count
    if ($count -ne $expected) {
        throw "Expected $expected occurrence(s) of '$old' in build-windows.yml; found $count."
    }
    $buildWorkflow = $buildWorkflow.Replace($old, $new)
}
Write-TextLf $buildWorkflowPath $buildWorkflow

if ($buildWorkflow.Contains("ImageRenamer-Native-v2.0.87")) { throw "Stale versioned output name remains in build-windows.yml." }
if (!$buildWorkflow.Contains('build/Release/ImageRenamer.exe')) { throw "Standalone build workflow does not target ImageRenamer.exe." }
Write-TextLf $buildWorkflowPath $buildWorkflow


# Human-readable release notes in the source kit.
$readmePath = Join-Path $ProjectRoot "README.md"
$readme = Read-TextLf $readmePath
# Remove the old top heading regardless of the exact historical version label.
$readme = [regex]::Replace($readme, '\A[^\n]*\n(?:\n)?', '')
$releaseNotes = @'
# ImageRenamer — Windows Native

## v2.0.107 — EXE名を固定し、設定タイトルにバージョンを表示
- EXE出力名を全バージョン共通の ImageRenamer.exe に固定。更新のたびにショートカットを作り直す必要をなくす。
- 設定ウィンドウのタイトルバーを ImageRenamer.v2.0.107 -設定 に変更し、利用中のバージョンは設定画面で確認できる。
- ソートメニューの選択アクセントを緑からピンクへ変更。背景・白文字・ソート機能と既存の左クリック動作は維持。

## v2.0.106 — ソートメニューの独自ダーク描画
- Windows標準メニューをアプリ独自描画へ置換。半透明の黒背景、白文字、暗いホバー行、選択アクセントを使用。
- ソート基準、昇順／降順、ソート状態の保存は変更しない。
'@
Write-TextLf $readmePath ($releaseNotes.TrimEnd() + [char]10 + [char]10 + $readme.TrimStart())

Edit-Source "IMAGE-RENAMER-HANDOFF-JA.md" '製品バージョン：**v2.0.106**' '製品バージョン：**v2.0.107**' 'handoff product version'
Edit-Source "IMAGE-RENAMER-HANDOFF-JA.md" '# Image Renamer Native — 完全開発引継ぎ' @'
# Image Renamer Native — 完全開発引継ぎ

## v2.0.107 — 固定EXE名、設定ウィンドウの版表示、ピンクのソートアクセント
- EXEの出力名をバージョン番号なしの ImageRenamer.exe に統一。上書き更新で同じショートカット先を維持できる。
- 設定ウィンドウのタイトルバーを ImageRenamer.v2.0.107 -設定 に変更。メイン画面のアプリタイトルと各種通知の既存構造は維持し、設定画面で正確な製品バージョンを確認可能にする。
- ソートメニューの選択アクセントをピンク RGB(255,105,180) に変更し、ホバー色も暗いピンク系 RGB(49,35,44) に調整。半透明の黒背景・白文字・項目・ソート処理を維持。
- インストーラー定義の実行ファイル名も ImageRenamer.exe に合わせ、将来インストーラーをビルドしても別名EXEを作成しない。
- ソース同梱の .github/workflows/build-windows.yml も固定EXE名と固定ZIP名に同期し、古いv2.0.87への参照が残って別経路のビルドが失敗する回帰を防ぐ。
- 検証対象：CMakeバージョン、EXEの固定名、設定タイトルの文字列、ピンクのアクセント定数、v2.0.105/106のソート・選択機能、設定画面と既存データの互換性。
- 未確認事項：透過色・ホバー・実際のWindowsタイトルバーの目視確認はCIと区別する。Windows CIでビルド／CTest／起動／パッケージ検証を行う。

'@ 'handoff v2.0.107 entry'
Edit-Source "IMAGE-RENAMER-DEVELOPMENT-LOG-JA.md" '# Image Renamer Native — 継続開発ログ' @'
# Image Renamer Native — 継続開発ログ

## 2026-12-30 — v2.0.107：ピンクアクセント、固定EXE名、設定タイトルの版表示
- 要望：ソートメニューのアクセントを緑からピンクへ変更。EXEの名前からバージョン表記を外して ImageRenamer.exe に固定し、バージョンは設定ウィンドウのタイトルバーに表示する。
- 原因／理由：バージョン付きEXE名ではアップデートごとにショートカットのリンク先が変わる。選択状態のアクセントは旧実装で緑だった。
- 修正：CMakeのOUTPUT_NAMEを ImageRenamer に固定。製品バージョンは2.0.107のまま維持。設定タイトルを ImageRenamer.v2.0.107 -設定 にし、ソートのアクセントをRGB(255,105,180)、ホバーをRGB(49,35,44)へ変更。Inno Setup定義のAppExeも固定名へ同期。
- ソース同梱の build-windows.yml に残っていたv2.0.87のEXE／ZIP名を固定名へ更新し、別経路のCIが旧ファイルを参照して失敗しないようにした。
- 影響範囲：出力EXEのファイル名、設定ウィンドウタイトル文字列、ソートメニューの色だけ。ソート基準・左クリックでの昇降順切替・選択ショートカット・セッション保存形式・設定データの保存先は変更しない。
- 回帰防止：Windows CIにバージョンと出力名の検査、設定タイトル・ピンク色定数のソースガード、ビルド、CTest、起動スモーク、ZIP内EXE名検査を追加。
- 未検証事項：Windowsデスクトップ上で既存ショートカットから更新後の同名EXEが起動すること、半透明・ホバー色を実際の画面で見ること。CPU・メモリ実測は行わない。
- ビルド結果はCI完了後に記録し、失敗した検証を成功として扱わない。

'@ 'development log v2.0.107 entry'
Edit-Source "IMAGE-RENAMER-REGRESSION-LEDGER-JA.md" '現行製品：v2.0.106' '現行製品：v2.0.107' 'regression ledger product version'
Edit-Source "IMAGE-RENAMER-REGRESSION-LEDGER-JA.md" '# Image Renamer Native — 再発・失敗・回帰防止台帳' @'
# Image Renamer Native — 再発・失敗・回帰防止台帳

## RELEASE-01 — バージョン付きEXE名でショートカットが更新ごとに切れる（v2.0.107）
- **症状：** EXE名にバージョン番号が含まれるため、更新するたびにショートカットのリンク先が古いファイル名になる。
- **対策：** CMake OUTPUT_NAMEとInno SetupのAppExeを ImageRenamer.exe に固定。アプリの内部バージョンはCMakeの VERSION 2.0.107、設定ウィンドウのタイトル ImageRenamer.v2.0.107 -設定 で識別する。
- **必須テスト：** Release成果物とポータブルZIP内のEXE名がともに ImageRenamer.exe であること、古いバージョン付きEXE名を新規配布物に含めないこと。設定タイトルにv2.0.107が入っていること。
- **影響範囲：** EXEの出力名、将来のインストーラーの実行ファイル参照、設定ウィンドウのタイトル。保存先や既存ショートカットの設定ファイルは変更しない。

## UI-SORT-02 — ソートメニューの選択アクセントをピンクへ統一（v2.0.107）
- **症状：** 選択中のアクセント色が緑で、希望するピンク系デザインと合わない。
- **対策：** 選択マーカーをRGB(255,105,180)（ピンク）へ、ホバー背景をRGB(49,35,44)（暗いピンク系）へ変更。半透明黒背景、白文字、項目ラベル、ソート処理は維持。
- **必須テスト：** ソース色定数、3項目選択、右クリックメニューがネイティブHMENUに戻っていないこと、CTest全件を確認。実際の半透明表示とホバーの目視確認はCIと区別する。

'@ 'regression ledger v2.0.107 entries'

# Guard the exact requested contract before any build runs.
$cmake = Read-TextLf (Join-Path $ProjectRoot "CMakeLists.txt")
$main = Read-TextLf (Join-Path $ProjectRoot "src/main.cpp")
$settings = Read-TextLf (Join-Path $ProjectRoot "src/native_settings.cpp")
$installer = Read-TextLf (Join-Path $ProjectRoot "packaging/ImageRenamer-Native.iss")
if (!$cmake.Contains('project(ImageRenamerNative VERSION 2.0.107 LANGUAGES CXX)')) { throw "CMake version is not 2.0.107." }
if (!$cmake.Contains('OUTPUT_NAME "ImageRenamer"')) { throw "Executable output name is not fixed to ImageRenamer." }
if (!$settings.Contains('L"ImageRenamer.v2.0.107 -設定"')) { throw "Settings title does not show ImageRenamer.v2.0.107 -設定." }
if (!$main.Contains('RGB(255, 105, 180)')) { throw "Pink sort accent is missing." }
if (!$main.Contains('RGB(49, 35, 44)')) { throw "Pink-toned hover color is missing." }
if ($main.Contains('RGB(105, 218, 135)')) { throw "Old green sort accent remains." }
if (!$installer.Contains('#define AppExe "ImageRenamer.exe"')) { throw "Installer does not reference the stable executable filename." }
$buildWorkflow = Read-TextLf (Join-Path $ProjectRoot ".github/workflows/build-windows.yml")
if ($buildWorkflow.Contains("ImageRenamer-Native-v2.0.87")) { throw "Legacy versioned executable paths remain in build-windows.yml." }
if (!$buildWorkflow.Contains("build/Release/ImageRenamer.exe")) { throw "build-windows.yml must use the stable EXE filename." }
if (!$main.Contains('ShowCustomSortDropdown(hwnd_, screenPoint, checkedIndex)')) { throw "The custom sort dropdown call is missing." }
Write-Host "Applied v2.0.107 pink sort accent, stable ImageRenamer.exe, and versioned settings title."
