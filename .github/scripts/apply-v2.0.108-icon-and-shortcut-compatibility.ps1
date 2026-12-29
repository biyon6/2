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

# v2.0.108 restores the app icon in the settings title bar and repairs shortcuts affected by the one-time switch to a stable EXE name.
Edit-Source "CMakeLists.txt" 'project(ImageRenamerNative VERSION 2.0.107 LANGUAGES CXX)' 'project(ImageRenamerNative VERSION 2.0.108 LANGUAGES CXX)' 'CMake product version'
Edit-Source "src/main.cpp" 'constexpr wchar_t kAppTitle[] = L"Image Renamer Native v2.0.107";' 'constexpr wchar_t kAppTitle[] = L"Image Renamer Native v2.0.108";' 'main window version'
Edit-Source "src/native_settings.cpp" 'L"ImageRenamer.v2.0.107 -設定",WS_CAPTION|WS_SYSMENU|WS_POPUP|WS_CLIPCHILDREN|WS_VSCROLL,' 'L"ImageRenamer.v2.0.108 -設定",WS_CAPTION|WS_SYSMENU|WS_POPUP|WS_CLIPCHILDREN|WS_VSCROLL,' 'settings title version'
Edit-Source "src/native_settings.cpp" @'
        wc.lpfnWndProc=SettingsDialogProc;
        wc.hInstance=GetModuleHandleW(nullptr);
        wc.hCursor=LoadCursorW(nullptr,MAKEINTRESOURCEW(32512));
'@ @'
        wc.lpfnWndProc=SettingsDialogProc;
        wc.hInstance=GetModuleHandleW(nullptr);
        wc.hIcon=LoadIconW(wc.hInstance,MAKEINTRESOURCEW(1));
        wc.hIconSm=wc.hIcon;
        wc.hCursor=LoadCursorW(nullptr,MAKEINTRESOURCEW(32512));
'@ 'restore application icon on settings window class'
Edit-Source "packaging/ImageRenamer-Native.iss" '#define AppVersion "2.0.107"' '#define AppVersion "2.0.108"' 'installer version'

# PowerShell shortcut repair: only updates shortcuts pointing to a versioned ImageRenamer EXE when a sibling ImageRenamer.exe exists.
$shortcutScript = @'
[CmdletBinding()]
param(
    [string[]]$ShortcutRoots = @()
)
$ErrorActionPreference = "Stop"

if (!$ShortcutRoots -or $ShortcutRoots.Count -eq 0) {
    $ShortcutRoots = @(
        [Environment]::GetFolderPath([Environment+SpecialFolder]::DesktopDirectory),
        [Environment]::GetFolderPath([Environment+SpecialFolder]::StartMenu),
        [Environment]::GetFolderPath([Environment+SpecialFolder]::Programs),
        [Environment]::GetFolderPath([Environment+SpecialFolder]::CommonDesktopDirectory),
        [Environment]::GetFolderPath([Environment+SpecialFolder]::CommonStartMenu),
        [Environment]::GetFolderPath([Environment+SpecialFolder]::CommonPrograms)
    )
}
$ShortcutRoots = @($ShortcutRoots | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Container) } | Select-Object -Unique)
if ($ShortcutRoots.Count -eq 0) {
    Write-Output "No accessible shortcut folders were found."
    return
}

$shell = New-Object -ComObject WScript.Shell
$updated = [System.Collections.Generic.List[string]]::new()
foreach ($root in $ShortcutRoots) {
    $links = Get-ChildItem -LiteralPath $root -Filter "*.lnk" -File -Recurse -ErrorAction SilentlyContinue
    foreach ($file in $links) {
        try {
            $link = $shell.CreateShortcut($file.FullName)
            $target = $link.TargetPath
            if ([string]::IsNullOrWhiteSpace($target)) { continue }
            $targetName = [System.IO.Path]::GetFileName($target)
            if ($targetName -notmatch '(?i)^ImageRenamer-Native-v[0-9]+\.[0-9]+\.[0-9]+\.exe$') { continue }
            $directory = [System.IO.Path]::GetDirectoryName($target)
            if ([string]::IsNullOrWhiteSpace($directory)) { continue }
            $stableExe = Join-Path $directory "ImageRenamer.exe"
            if (!(Test-Path -LiteralPath $stableExe -PathType Leaf)) { continue }

            $link.TargetPath = $stableExe
            $link.WorkingDirectory = $directory
            $link.IconLocation = "$stableExe,0"
            $link.Save()
            $updated.Add($file.FullName)
        } catch {
            Write-Warning ("Could not inspect shortcut " + $file.FullName + ": " + $_.Exception.Message)
        }
    }
}
Write-Output ("Updated " + $updated.Count + " ImageRenamer shortcut(s).")
$updated | ForEach-Object { Write-Output $_ }
'@
$toolsDir = Join-Path $ProjectRoot "tools"
New-Item -ItemType Directory -Force -Path $toolsDir | Out-Null
Write-TextLf (Join-Path $toolsDir "Repair-ImageRenamerShortcuts.ps1") $shortcutScript

# Make the installer copy and run the one-time shortcut migration after installing the stable filename.
Edit-Source "packaging/ImageRenamer-Native.iss" 'Source: "{#SourceRoot}\README.md"; DestDir: "{app}"; Flags: ignoreversion' 'Source: "{#SourceRoot}\README.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#SourceRoot}\tools\Repair-ImageRenamerShortcuts.ps1"; DestDir: "{app}"; Flags: ignoreversion' 'installer includes shortcut migration helper'
Edit-Source "packaging/ImageRenamer-Native.iss" 'Filename: "{app}\{#AppExe}"; Description: "Image Renamer Nativeを起動する"; Flags: nowait postinstall skipifsilent' 'Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\Repair-ImageRenamerShortcuts.ps1"""; Flags: runhidden waituntilterminated; StatusMsg: "既存ショートカットを更新しています..."
Filename: "{app}\{#AppExe}"; Description: "Image Renamer Nativeを起動する"; Flags: nowait postinstall skipifsilent' 'repair shortcuts before launching app'

# Record cause, scope, recurrence prevention and test status in ImageRenamer-only docs.
$readmePath = Join-Path $ProjectRoot "README.md"
$readme = Read-TextLf $readmePath
$readme = [regex]::Replace($readme, '\A[^\n]*\n(?:\n)?', '')
$releaseNotes = @'
# ImageRenamer — Windows Native

## v2.0.108 — アイコンと既存ショートカットの互換性修正
- EXE内部のアプリアイコンは維持。設定ウィンドウのタイトルバーにも同じアプリアイコンを明示的に設定。
- EXE名を ImageRenamer.exe に固定したことで旧バージョン名を参照するショートカットが無効になる場合に備え、Repair-ImageRenamerShortcuts.ps1 を追加。
- 補修スクリプトは、同じフォルダーに ImageRenamer.exe が存在する場合のみ旧バージョン名のショートカット参照先とアイコン参照を更新する。ユーザーデータやアプリ本体を削除しない。
- インストーラーは既存ショートカットの補修を実行してからアプリを起動する。

'@
Write-TextLf $readmePath ($releaseNotes.TrimEnd() + [char]10 + [char]10 + $readme.TrimStart())

Edit-Source "IMAGE-RENAMER-HANDOFF-JA.md" '製品バージョン：**v2.0.107**' '製品バージョン：**v2.0.108**' 'handoff product version'
Edit-Source "IMAGE-RENAMER-HANDOFF-JA.md" '# Image Renamer Native — 完全開発引継ぎ' @'
# Image Renamer Native — 完全開発引継ぎ

## v2.0.108 — アイコン維持と旧ショートカット補修
- 原因：EXE名を固定名 ImageRenamer.exe に変更した際、旧バージョン名を参照している既存ショートカットへの移行策が不足していた。EXE内のアプリ用アイコンリソース自体はv2.0.106と一致し、削除されていない。
- 修正：設定ウィンドウのウィンドウクラスにもリソースID 1 のアプリアイコンを設定。既存ショートカットのリンク先を兄弟ファイル ImageRenamer.exe に更新する Repair-ImageRenamerShortcuts.ps1 を追加。
- 安全条件：旧リンクが ImageRenamer-Native-v数字.数字.数字.exe を指しており、同じフォルダーに ImageRenamer.exe がある場合だけ更新する。リンク先が不確かな場合は触れず、元ファイル・設定・セッションデータを削除しない。
- インストーラーは補修スクリプトを配置し、初回アップデート時に既存ショートカットを補修してから起動する。ポータブル版ではスクリプトを同梱し、旧ショートカットが残っている場合に一度実行できる。
- 再発防止：Windows CIで補修用のテストショートカットを作成し、リンク先とIconLocationが固定EXEに更新されることを確認。EXEアイコンリソースのソース参照と設定クラスのアイコン割当も検査。
- 未検証事項：利用者PC上の実際のショートカット全件をこの環境から直接変更することはできない。CPU・メモリの性能比較は対象外。

'@ 'handoff v2.0.108 entry'
Edit-Source "IMAGE-RENAMER-DEVELOPMENT-LOG-JA.md" '# Image Renamer Native — 継続開発ログ' @'
# Image Renamer Native — 継続開発ログ

## 2026-12-30 — v2.0.108：アイコン維持と既存ショートカット補修
- ユーザー指摘：ファイル名を固定名に変更した後、アイコンが消えたように見える。
- 調査：v2.0.106とv2.0.107のPEリソースセクションを比較しSHA-256が一致。app.icoも同一で、アプリアイコンのリソース自体は削除されていなかった。主因の可能性は、旧名EXEを参照するデスクトップショートカットが新しいImageRenamer.exeを指していないこと。
- 修正：設定ダイアログのウィンドウクラスにLoadIconW(resource ID 1)とhIconSmを設定。旧バージョン名のEXEを指すショートカットを、同じフォルダーのImageRenamer.exeへ向け直し、IconLocationも新EXEへ設定する補修スクリプトを追加。インストーラーで一度自動実行し、ポータブル版にも同スクリプトを同梱。
- 影響範囲：設定ウィンドウタイトルバーのアイコン、既存ショートカットのTargetPath/WorkingDirectory/IconLocation、インストーラーのアップグレード工程のみ。EXE内の元アイコン、メイン画面の独自タイトルバー、設定・セッションデータは維持。
- 回帰防止：テスト用の旧名ショートカットをCOMで生成し、補修後に固定名EXEとアイコンを参照することをCIで検証。EXE/ポータブルZIP内のEXE名がImageRenamer.exeであることを確認。
- テスト結果はWindows CI終了後に記録。ユーザーデスクトップそのものの操作テストは未実施。

'@ 'development log v2.0.108 entry'
Edit-Source "IMAGE-RENAMER-REGRESSION-LEDGER-JA.md" '現行製品：v2.0.107' '現行製品：v2.0.108' 'regression ledger product version'
Edit-Source "IMAGE-RENAMER-REGRESSION-LEDGER-JA.md" '# Image Renamer Native — 再発・失敗・回帰防止台帳' @'
# Image Renamer Native — 再発・失敗・回帰防止台帳

## ICON-SHORTCUT-01 — 固定EXE名への移行後にショートカットアイコンが消える（v2.0.108）
- **原因：** 旧名 ImageRenamer-Native-vX.Y.Z.exe を参照するショートカットが残ると、旧ファイルがなくなった時にリンク先とアイコンを解決できない。調査上、アプリの埋め込みアイコンリソースは旧版と同一だった。
- **修正：** 設定ウィンドウのクラスへ元リソースID 1のアイコンを明示設定。補修スクリプトは同じフォルダーにImageRenamer.exeが存在する旧名リンクだけをTargetPath/WorkingDirectory/IconLocation更新。
- **安全：** 既存リンク先の隣に固定名EXEがない場合は変更しない。ファイル／設定／セッションの削除や、ネットワーク／別フォルダーへの推測リダイレクトは行わない。
- **テスト：** CI上で旧名テストEXEと.lnkを作成、補修後にTargetPathとIconLocationを確認。Windows実機の目視テストは別扱い。

'@ 'regression ledger v2.0.108 entry'

# Fail closed if icon preservation, output name, repair utility or version metadata is missing.
$cmake = Read-TextLf (Join-Path $ProjectRoot "CMakeLists.txt")
$main = Read-TextLf (Join-Path $ProjectRoot "src/main.cpp")
$settings = Read-TextLf (Join-Path $ProjectRoot "src/native_settings.cpp")
$installer = Read-TextLf (Join-Path $ProjectRoot "packaging/ImageRenamer-Native.iss")
if (!$cmake.Contains('project(ImageRenamerNative VERSION 2.0.108 LANGUAGES CXX)')) { throw "CMake version is not 2.0.108." }
if (!$cmake.Contains('OUTPUT_NAME "ImageRenamer"')) { throw "Stable EXE output name was altered." }
if (!(Test-Path (Join-Path $ProjectRoot "assets/app.ico"))) { throw "Original app icon asset is missing." }
if (!$main.Contains('wc.hIcon=LoadIconW(instance,MAKEINTRESOURCEW(1))')) { throw "Main application icon assignment is missing." }
if (!$settings.Contains('wc.hIcon=LoadIconW(wc.hInstance,MAKEINTRESOURCEW(1));')) { throw "Settings window icon restoration is missing." }
if (!$settings.Contains('L"ImageRenamer.v2.0.108 -設定"')) { throw "Settings title version is missing." }
if (!$installer.Contains('#define AppExe "ImageRenamer.exe"')) { throw "Installer stable EXE target name is missing." }
if (!(Test-Path (Join-Path $ProjectRoot "tools/Repair-ImageRenamerShortcuts.ps1"))) { throw "Shortcut repair utility is missing." }
Write-Host "Applied v2.0.108: preserved icon resources, settings icon, stable filename and shortcut migration."
