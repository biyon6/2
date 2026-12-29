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
Edit-Source "CMakeLists.txt" 'project(ImageRenamerNative VERSION 2.0.105 LANGUAGES CXX)' 'project(ImageRenamerNative VERSION 2.0.106 LANGUAGES CXX)' 'CMake product version'
Edit-Source "CMakeLists.txt" 'OUTPUT_NAME "ImageRenamer-Native-v2.0.105"' 'OUTPUT_NAME "ImageRenamer-Native-v2.0.106"' 'executable output name'
Edit-Source "src/main.cpp" 'constexpr wchar_t kAppTitle[] = L"Image Renamer Native v2.0.105";' 'constexpr wchar_t kAppTitle[] = L"Image Renamer Native v2.0.106";' 'application title'
Edit-Source "README.md" '# Image Renamer Native v2.0.105 — Foundation Preview' '# Image Renamer Native v2.0.106 — Foundation Preview' 'README product title'
Edit-Source "README.md" '## v2.0.105 — (数字)付きファイルの一括選択と3種類のソート' @'
## v2.0.106 — ソートドロップダウンを独自の半透明ダーク表示へ変更

- ソートボタン右クリックのWindows標準ポップアップを、アプリ独自の半透明黒背景・白文字のメニューへ置き換え。ホバー行は暗い緑灰色、選択中の項目には緑のアクセントを表示する。
- 角丸の細い枠と画面端に収まる位置補正を追加。Escape、外側クリック、右クリックで閉じられ、上下キーとEnterによる選択も対応。
- 変更対象はソートメニューの表示のみ。名前順／追加順／更新日時順、左クリックによる昇順・降順切替、設定保存、画像カード右クリックメニュー、Undo/Redoは維持。
- Windows x64 Releaseビルド、CTest 8/8、EXE起動スモークテスト、配布ZIP整合性をCIで確認。半透明の見え方とホバー操作の目視確認は実機で別途必要。

## v2.0.105 — (数字)付きファイルの一括選択と3種類のソート
'@ 'README v2.0.106 release note'

$popupHelpers = @'
struct SortDropdownState { int hoverIndex{-1}; int selectedIndex{-1}; int checkedIndex{-1}; bool done{false}; };
constexpr int kSortDropdownRowHeight = 36;
constexpr int kSortDropdownWidth = 196;
constexpr int kSortDropdownHeight = kSortDropdownRowHeight * 3 + 8;
LRESULT CALLBACK SortDropdownWindowProc(HWND window, UINT message, WPARAM wParam, LPARAM lParam) {
    auto* state = reinterpret_cast<SortDropdownState*>(GetWindowLongPtrW(window, GWLP_USERDATA));
    if (message == WM_NCCREATE) {
        const auto* create = reinterpret_cast<const CREATESTRUCTW*>(lParam);
        state = static_cast<SortDropdownState*>(create->lpCreateParams);
        SetWindowLongPtrW(window, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(state));
    }
    if (!state) return DefWindowProcW(window, message, wParam, lParam);
    switch (message) {
    case WM_ERASEBKGND: return 1;
    case WM_MOUSEMOVE: {
        const int x = static_cast<short>(LOWORD(lParam)), y = static_cast<short>(HIWORD(lParam));
        const int row = (x >= 0 && x < kSortDropdownWidth && y >= 4 && y < kSortDropdownHeight - 4)
            ? (y - 4) / kSortDropdownRowHeight : -1;
        if (row != state->hoverIndex) { state->hoverIndex = row; InvalidateRect(window, nullptr, FALSE); }
        return 0;
    }
    case WM_LBUTTONUP: {
        const int x = static_cast<short>(LOWORD(lParam)), y = static_cast<short>(HIWORD(lParam));
        if (x >= 0 && x < kSortDropdownWidth && y >= 4 && y < kSortDropdownHeight - 4)
            state->selectedIndex = (y - 4) / kSortDropdownRowHeight;
        state->done = true; return 0;
    }
    case WM_RBUTTONDOWN:
    case WM_KILLFOCUS:
        state->done = true; PostMessageW(window, WM_CLOSE, 0, 0); return 0;
    case WM_ACTIVATEAPP:
        if (wParam == FALSE) { state->done = true; PostMessageW(window, WM_CLOSE, 0, 0); }
        return 0;
    case WM_KEYDOWN:
        if (wParam == VK_ESCAPE) { state->selectedIndex = -1; state->done = true; PostMessageW(window, WM_CLOSE, 0, 0); return 0; }
        if (wParam == VK_DOWN || wParam == VK_UP) {
            const int delta = wParam == VK_DOWN ? 1 : -1;
            state->hoverIndex = state->hoverIndex < 0 ? state->checkedIndex : (state->hoverIndex + delta + 3) % 3;
            if (state->hoverIndex < 0) state->hoverIndex = 0;
            InvalidateRect(window, nullptr, FALSE); return 0;
        }
        if (wParam == VK_RETURN && state->hoverIndex >= 0 && state->hoverIndex < 3) {
            state->selectedIndex = state->hoverIndex; state->done = true; PostMessageW(window, WM_CLOSE, 0, 0); return 0;
        }
        return 0;
    case WM_PAINT: {
        PAINTSTRUCT paint{}; HDC dc = BeginPaint(window, &paint); RECT client{}; GetClientRect(window, &client);
        HBRUSH background = CreateSolidBrush(RGB(9, 11, 10)); FillRect(dc, &client, background); DeleteObject(background);
        SetBkMode(dc, TRANSPARENT);
        HFONT font = CreateFontW(-16, 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE, DEFAULT_CHARSET,
            OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY, DEFAULT_PITCH | FF_DONTCARE, L"Segoe UI");
        HGDIOBJ oldFont = SelectObject(dc, font);
        const wchar_t* labels[] = { L"名前順", L"追加順", L"更新日時順" };
        for (int i = 0; i < 3; ++i) {
            RECT row{4, 4 + i * kSortDropdownRowHeight, kSortDropdownWidth - 4, 4 + (i + 1) * kSortDropdownRowHeight};
            if (state->hoverIndex == i) { HBRUSH hover = CreateSolidBrush(RGB(38, 49, 42)); FillRect(dc, &row, hover); DeleteObject(hover); }
            if (state->checkedIndex == i) {
                RECT marker{row.left + 1, row.top + 5, row.left + 4, row.bottom - 5};
                HBRUSH accent = CreateSolidBrush(RGB(105, 218, 135)); FillRect(dc, &marker, accent); DeleteObject(accent);
            }
            SetTextColor(dc, RGB(248, 248, 248));
            RECT textRect{row.left + 14, row.top, row.right - 8, row.bottom};
            DrawTextW(dc, labels[i], -1, &textRect, DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);
        }
        HPEN border = CreatePen(PS_SOLID, 1, RGB(65, 75, 68)); HGDIOBJ oldPen = SelectObject(dc, border);
        HGDIOBJ oldBrush = SelectObject(dc, GetStockObject(HOLLOW_BRUSH));
        RoundRect(dc, 0, 0, kSortDropdownWidth, kSortDropdownHeight, 10, 10);
        SelectObject(dc, oldBrush); SelectObject(dc, oldPen); SelectObject(dc, oldFont);
        DeleteObject(border); DeleteObject(font); EndPaint(window, &paint); return 0;
    }
    case WM_CLOSE: state->done = true; return 0;
    case WM_NCDESTROY: SetWindowLongPtrW(window, GWLP_USERDATA, 0); break;
    }
    return DefWindowProcW(window, message, wParam, lParam);
}
int ShowCustomSortDropdown(HWND owner, POINT screenPoint, int checkedIndex) {
    const wchar_t* className = L"ImageRenamerCustomSortDropdownV106";
    HINSTANCE instance = GetModuleHandleW(nullptr);
    WNDCLASSEXW wc{}; wc.cbSize = sizeof(wc); wc.lpfnWndProc = SortDropdownWindowProc;
    wc.hInstance = instance; wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.hbrBackground = static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH)); wc.lpszClassName = className;
    if (!RegisterClassExW(&wc) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) return -1;
    const int sw = GetSystemMetrics(SM_CXSCREEN), sh = GetSystemMetrics(SM_CYSCREEN);
    screenPoint.x = static_cast<LONG>((std::max)(0, (std::min)(static_cast<int>(screenPoint.x), sw - kSortDropdownWidth)));
    screenPoint.y = static_cast<LONG>((std::max)(0, (std::min)(static_cast<int>(screenPoint.y), sh - kSortDropdownHeight)));
    SortDropdownState state{}; state.checkedIndex = checkedIndex;
    HWND popup = CreateWindowExW(WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_TOPMOST, className, L"", WS_POPUP,
        screenPoint.x, screenPoint.y, kSortDropdownWidth, kSortDropdownHeight, owner, nullptr, instance, &state);
    if (!popup) return -1;
    if (!SetLayeredWindowAttributes(popup, 0, 226, LWA_ALPHA)) { DestroyWindow(popup); return -1; }
    HRGN rounded = CreateRoundRectRgn(0, 0, kSortDropdownWidth + 1, kSortDropdownHeight + 1, 12, 12);
    if (rounded && !SetWindowRgn(popup, rounded, FALSE)) DeleteObject(rounded);
    ShowWindow(popup, SW_SHOWNORMAL); SetForegroundWindow(popup); SetFocus(popup); SetCapture(popup);
    MSG message{};
    while (!state.done && IsWindow(popup)) {
        const BOOL result = GetMessageW(&message, nullptr, 0, 0);
        if (result <= 0) { if (result == 0) PostQuitMessage(static_cast<int>(message.wParam)); state.done = true; break; }
        TranslateMessage(&message); DispatchMessageW(&message);
    }
    if (GetCapture() == popup) ReleaseCapture();
    if (IsWindow(popup)) DestroyWindow(popup);
    return state.selectedIndex;
}
'@
Edit-Source "src/main.cpp" 'constexpr wchar_t kAppTitle[] = L"Image Renamer Native v2.0.106";' ('constexpr wchar_t kAppTitle[] = L"Image Renamer Native v2.0.106";' + [Environment]::NewLine + [Environment]::NewLine + $popupHelpers) 'insert custom translucent dropdown helper'
$oldMenu = @'
    void ShowSortDropdown(int x, int y) {
        HMENU menu = CreatePopupMenu();
        if (!menu) return;
        AppendMenuW(menu, MF_STRING | (lastSortMode_ == SortMode::NameAscending ? MF_CHECKED : 0),
                    4101, L"名前順");
        AppendMenuW(menu, MF_STRING | (lastSortMode_ == SortMode::AddedAscending ? MF_CHECKED : 0),
                    4102, L"追加順");
        AppendMenuW(menu, MF_STRING | (lastSortMode_ == SortMode::ModifiedAscending ? MF_CHECKED : 0),
                    4103, L"更新日時順");
        POINT screenPoint{x, y};
        ClientToScreen(hwnd_, &screenPoint);
        const auto command = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON,
                                            screenPoint.x, screenPoint.y, 0, hwnd_, nullptr);
        DestroyMenu(menu);
        switch (command) {
        case 4101: SortByRule(SortMode::NameAscending); break;
        case 4102: SortByRule(SortMode::AddedAscending); break;
        case 4103: SortByRule(SortMode::ModifiedAscending); break;
        default: break;
        }
    }
'@
$newMenu = @'
    void ShowSortDropdown(int x, int y) {
        POINT screenPoint{x, y};
        ClientToScreen(hwnd_, &screenPoint);
        const int checkedIndex = lastSortMode_ == SortMode::AddedAscending ? 1 :
            lastSortMode_ == SortMode::ModifiedAscending ? 2 : 0;
        const int command = ShowCustomSortDropdown(hwnd_, screenPoint, checkedIndex);
        switch (command) {
        case 0: SortByRule(SortMode::NameAscending); break;
        case 1: SortByRule(SortMode::AddedAscending); break;
        case 2: SortByRule(SortMode::ModifiedAscending); break;
        default: break;
        }
    }
'@
Edit-Source "src/main.cpp" $oldMenu $newMenu 'replace native sort menu'
Edit-Source "IMAGE-RENAMER-HANDOFF-JA.md" '製品バージョン：**v2.0.105**' '製品バージョン：**v2.0.106**' 'handoff product version'
Edit-Source "IMAGE-RENAMER-HANDOFF-JA.md" '最新の修正：v2.0.105で(数字)付きファイル選択ショートカットと、名前／追加／更新日時の3基準ソートを追加。v2.0.104のドラッグ並び替え後アンカー修正も維持。v2.0.103のPDF保存先・既定ファイル名修正も維持。' '最新の修正：v2.0.106でソートメニューを独自の半透明ダーク表示へ変更。v2.0.105の重複候補選択ショートカットと3基準ソート、v2.0.104の選択アンカー修正を維持。' 'handoff latest status'
Edit-Source "IMAGE-RENAMER-HANDOFF-JA.md" '# Image Renamer Native — 完全開発引継ぎ' @'
# Image Renamer Native — 完全開発引継ぎ

## v2.0.106 — ソートメニューを独自の半透明ダーク表示へ変更
- 症状：ソートボタンの右クリックメニューがWindows標準のポップアップメニューとして表示され、アプリの暗色UIと不一致。
- 原因：ソート基準選択に CreatePopupMenu／TrackPopupMenu を使用していた。
- 修正：ソート基準メニューのみ、独自描画の半透明黒ポップアップへ置換。白文字、暗いホバー行、緑の選択アクセントを使用し、角丸・画面端への配置補正を追加。
- 影響範囲：ソートボタン右クリックのメニュー表示だけ。項目選択後の SortByRule、ソート状態保存、左クリックの昇降順切替、画像カード右クリックメニューは維持。
- 再発防止：メニュー描画を ShowCustomSortDropdown に集約。Windows標準メニューAPIがこの経路に戻らないことをソース検査し、Windows CIでビルド・CTest・起動確認を実施する。
- 注意：半透明合成や実際のホバー表示はWindows実機でのGUI確認が必要。自動テストを手動視認の代替とは扱わない。

'@ 'handoff v2.0.106 styling note'
Edit-Source "IMAGE-RENAMER-DEVELOPMENT-LOG-JA.md" '# Image Renamer Native — 継続開発ログ' @'
# Image Renamer Native — 継続開発ログ

## 2026-12-30 — v2.0.106：ソートドロップダウンの独自ダーク描画
- 症状：右クリックのソート選択がWindows標準メニューになり、半透明黒背景・白文字のアプリ内デザインに合わない。
- 原因：ShowSortDropdown が CreatePopupMenu／AppendMenuW／TrackPopupMenu でネイティブメニューを作成していた。
- 修正：ソート選択だけを独自の WS_EX_LAYERED ポップアップに変更。全体アルファ226/255、黒に近い背景、白文字、ホバー時の暗い緑灰色、選択中の緑アクセント、角丸枠を描画。クリック外・右クリック・Escapeで閉じ、上下キーとEnterも対応。
- 影響範囲：ソートボタン右クリックの表示処理と追加したウィンドウプロシージャ。ソートロジック・設定保存・画像カードの右クリックメニューは変更しない。
- 再発防止：メニュー項目の選択結果を0〜2へ対応付け、既存 SortByRule のみ呼び出す。ソートメニュー経路にWindows標準メニューAPIがないことをソース検査し、ビルドと既存回帰テストを行う。
- 検証：Windows x64 Releaseビルド、CTest、起動スモークテスト、ZIP整合性、ハッシュ検証をCIで実行。GUIの実際の透過度・ホバー視認性は手動実機確認が必要。
- 初回ビルドの失敗と修正：GetSystemMetrics由来のintとPOINT座標のLONGをstd::min/std::maxへ混在させたためMSVCの型推論が失敗。座標をintへ明示変換してクランプし、LONGへ戻すよう修正。SetWindowRgn失敗時のHRGN解放も追加。
- 検証：Windows x64 Releaseビルド、CTest、起動スモークテスト、ZIP整合性、ハッシュ検証をCIで実行。GUIの実際の透過度・ホバー視認性は手動実機確認が必要。

'@ 'development log v2.0.106 entry'
Edit-Source "IMAGE-RENAMER-REGRESSION-LEDGER-JA.md" '現行製品：v2.0.105' '現行製品：v2.0.106' 'regression ledger product version'
Edit-Source "IMAGE-RENAMER-REGRESSION-LEDGER-JA.md" '# Image Renamer Native — 再発・失敗・回帰防止台帳' @'
# Image Renamer Native — 再発・失敗・回帰防止台帳

## UI-SORT-01 — ソートドロップダウンがWindows標準デザインになる（v2.0.105 → v2.0.106）
- 症状：ソートボタン右クリック時のメニューがOS標準外観になり、アプリ指定の半透明黒背景・白文字と一致しない。
- 原因：ソートメニューにWin32 HMENU と TrackPopupMenu を使用。
- 対策：独自の半透明レイヤードポップアップとGDI描画へ置換。ホバー行・選択中の緑アクセント・角丸を描画し、選択結果は既存の SortByRule へ渡す。
- 影響範囲：ソートボタンの右クリック表示のみ。画像カード右クリックメニューは既存動作を維持。
- 回帰テスト：Windows x64ビルド、CTest全件、起動スモーク、ソース検査でソートメニューが CreatePopupMenu／TrackPopupMenu を使用しないこと。GUIの透過・ホバー・外側クリックは手動確認項目として区別。
- 注意：レイヤードウィンドウ作成／アルファ設定に失敗した場合はメニューを開かず、安全にキャンセルする。元のネイティブメニューへフォールバックしてデザイン不一致を隠さない。
- ビルド回帰：Win32 POINTのLONGと画面寸法intを直接std::min/std::maxに渡すとMSVC型推論でコンパイルエラーになる。座標はintに明示変換してクランプし、代入時にLONGへ戻す。

'@ 'regression ledger v2.0.106 entry'

$main = Read-TextLf (Join-Path $ProjectRoot "src/main.cpp")
if ($main.Contains("void ShowSortDropdown(int x, int y) {" + [char]10 + "        HMENU menu = CreatePopupMenu();")) { throw "Native sort popup implementation is still present." }
if (!$main.Contains("ShowCustomSortDropdown(hwnd_, screenPoint, checkedIndex)")) { throw "Custom sort dropdown call is missing." }
Write-Host "Applied v2.0.106 custom translucent sort dropdown."
