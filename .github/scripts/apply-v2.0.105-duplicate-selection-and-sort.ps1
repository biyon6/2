param([Parameter(Mandatory = $true)][string]$ProjectRoot)
$ErrorActionPreference = 'Stop'
function Read-TextLf([string]$Path) { return [regex]::Replace([System.IO.File]::ReadAllText($Path), "\r\n?", [string][char]10) }
function Write-TextLf([string]$Path, [string]$Content) { [System.IO.File]::WriteAllText($Path, $Content, [System.Text.UTF8Encoding]::new($false)) }
function Replace-ExactOnce([string]$Content, [string]$Old, [string]$New, [string]$Label) {
    $Content = [regex]::Replace($Content, "\r\n?", [string][char]10)
    $Old = [regex]::Replace($Old, "\r\n?", [string][char]10)
    $New = [regex]::Replace($New, "\r\n?", [string][char]10)
    $first = $Content.IndexOf($Old, [System.StringComparison]::Ordinal)
    if ($first -lt 0) { throw "Could not find expected source text for '$Label'." }
    if ($Content.IndexOf($Old, $first + [Math]::Max(1, $Old.Length), [System.StringComparison]::Ordinal) -ge 0) {
        throw "Expected exactly one occurrence for '$Label'; refusing broad replacement."
    }
    return $Content.Substring(0, $first) + $New + $Content.Substring($first + $Old.Length)
}
function Edit-Source([string]$RelativePath, [string]$Old, [string]$New, [string]$Label) {
    $path = Join-Path $ProjectRoot $RelativePath
    if (!(Test-Path -LiteralPath $path -PathType Leaf)) { throw "Required source file is missing: $RelativePath" }
    Write-TextLf $path (Replace-ExactOnce (Read-TextLf $path) $Old $New $Label)
}

# Product metadata.
Edit-Source "CMakeLists.txt" 'project(ImageRenamerNative VERSION 2.0.104 LANGUAGES CXX)' 'project(ImageRenamerNative VERSION 2.0.105 LANGUAGES CXX)' 'CMake product version'
Edit-Source "CMakeLists.txt" 'OUTPUT_NAME "ImageRenamer-Native-v2.0.104"' 'OUTPUT_NAME "ImageRenamer-Native-v2.0.105"' 'executable output name'
Edit-Source "src/main.cpp" 'constexpr wchar_t kAppTitle[] = L"Image Renamer Native v2.0.104";' 'constexpr wchar_t kAppTitle[] = L"Image Renamer Native v2.0.105";' 'application title'

# Shared filename predicate: Windows-style numbered duplicate suffix, immediately before the extension.
Edit-Source "src/app_core.hpp" 'bool IsSupportedImageExtension(std::wstring_view extension);' @'
bool IsSupportedImageExtension(std::wstring_view extension);
// True for a leaf filename whose stem ends in a parenthesized decimal suffix, e.g. "photo (1).jpg".
bool IsNumberedDuplicateSuffix(std::wstring_view fileName) noexcept;
'@ 'numbered duplicate filename API'
Edit-Source "src/app_core.cpp" 'std::wstring LowerInvariant(std::wstring_view value) {' @'
bool IsNumberedDuplicateSuffix(std::wstring_view fileName) noexcept {
    const auto dot = fileName.find_last_of(L'.');
    const std::size_t stemEnd = dot != std::wstring_view::npos && dot > 0 ? dot : fileName.size();
    if (stemEnd < 3 || fileName[stemEnd - 1] != L')') return false;
    std::size_t digits = stemEnd - 1;
    while (digits > 0 && fileName[digits - 1] >= L'0' && fileName[digits - 1] <= L'9') --digits;
    return digits < stemEnd - 1 && digits > 0 && fileName[digits - 1] == L'(';
}

std::wstring LowerInvariant(std::wstring_view value) {
'@ 'numbered duplicate suffix predicate'

Edit-Source "src/app_core.hpp" 'bool IsNumberedDuplicateSuffix(std::wstring_view fileName) noexcept;' @'
enum class ImageSortCriterion : std::uint8_t { Name, Added, Modified };
// nameComparison must be the existing natural filename comparison (-1, 0, +1).
bool IsImageSortKeyLess(int nameComparison,
                        std::uint64_t leftAddedOrder, std::uint64_t rightAddedOrder,
                        std::filesystem::file_time_type leftModified,
                        std::filesystem::file_time_type rightModified,
                        ImageSortCriterion criterion, bool descending) noexcept;
bool IsNumberedDuplicateSuffix(std::wstring_view fileName) noexcept;
'@ 'testable shared image sort comparator'

# Test the filename parser independently of the Win32 UI.
Edit-Source "tests/core_tests.cpp" '    Check(IsSupportedImageExtension(L".JPG"), "JPG extension");' @'
    Check(IsNumberedDuplicateSuffix(L"photo (1).jpg") &&
          IsNumberedDuplicateSuffix(L"photo(2).png") &&
          IsNumberedDuplicateSuffix(L"(3).webp") &&
          IsNumberedDuplicateSuffix(L"archive.v2 (123).jpeg"),
          "numbered duplicate suffix is detected immediately before the image extension");
    Check(!IsNumberedDuplicateSuffix(L"photo (1).jpg.bak") &&
          !IsNumberedDuplicateSuffix(L"photo (x).jpg") &&
          !IsNumberedDuplicateSuffix(L"photo (1a).jpg") &&
          !IsNumberedDuplicateSuffix(L"photo 1.jpg"),
          "non-terminal, non-numeric, and ordinary numbered names are not duplicate candidates");
    Check(IsSupportedImageExtension(L".JPG"), "JPG extension");
'@ 'numbered duplicate predicate regression tests'

Edit-Source "src/app_core.cpp" @'
std::wstring LowerInvariant(std::wstring_view value) {
'@ @'
bool IsImageSortKeyLess(int nameComparison,
                        std::uint64_t leftAddedOrder, std::uint64_t rightAddedOrder,
                        std::filesystem::file_time_type leftModified,
                        std::filesystem::file_time_type rightModified,
                        ImageSortCriterion criterion, bool descending) noexcept {
    int comparison = 0;
    switch (criterion) {
    case ImageSortCriterion::Name:
        comparison = nameComparison;
        break;
    case ImageSortCriterion::Added:
        comparison = leftAddedOrder < rightAddedOrder ? -1 :
                     leftAddedOrder > rightAddedOrder ? 1 : 0;
        break;
    case ImageSortCriterion::Modified:
        comparison = leftModified < rightModified ? -1 :
                     leftModified > rightModified ? 1 : 0;
        break;
    }
    return descending ? comparison > 0 : comparison < 0;
}

std::wstring LowerInvariant(std::wstring_view value) {
'@ 'implement shared image sort comparator'

Edit-Source "tests/core_tests.cpp" '    Check(IsSupportedImageExtension(L".JPG"), "JPG extension");' @'
    const auto olderWriteTime = std::filesystem::file_time_type{
        std::filesystem::file_time_type::duration{100}};
    const auto newerWriteTime = std::filesystem::file_time_type{
        std::filesystem::file_time_type::duration{200}};
    Check(IsImageSortKeyLess(-1, 2, 1, olderWriteTime, newerWriteTime,
                             ImageSortCriterion::Name, false) &&
          IsImageSortKeyLess(1, 2, 1, olderWriteTime, newerWriteTime,
                             ImageSortCriterion::Name, true) &&
          !IsImageSortKeyLess(-1, 2, 1, olderWriteTime, newerWriteTime,
                              ImageSortCriterion::Name, true),
          "name sort preserves the natural-comparison result in both directions");
    Check(IsImageSortKeyLess(0, 1, 2, olderWriteTime, newerWriteTime,
                             ImageSortCriterion::Added, false) &&
          IsImageSortKeyLess(0, 2, 1, olderWriteTime, newerWriteTime,
                             ImageSortCriterion::Added, true) &&
          !IsImageSortKeyLess(0, 1, 2, olderWriteTime, newerWriteTime,
                              ImageSortCriterion::Added, true),
          "added-order sort is ascending and descending by the stable addition sequence");
    Check(IsImageSortKeyLess(0, 2, 1, olderWriteTime, newerWriteTime,
                             ImageSortCriterion::Modified, false) &&
          IsImageSortKeyLess(0, 2, 1, newerWriteTime, olderWriteTime,
                             ImageSortCriterion::Modified, true) &&
          !IsImageSortKeyLess(0, 2, 1, olderWriteTime, newerWriteTime,
                              ImageSortCriterion::Modified, true),
          "modified-time sort is ascending and descending by last-write time");
    Check(!IsImageSortKeyLess(0, 7, 7, olderWriteTime, olderWriteTime,
                              ImageSortCriterion::Name, false) &&
          !IsImageSortKeyLess(0, 7, 7, olderWriteTime, olderWriteTime,
                              ImageSortCriterion::Name, true) &&
          !IsImageSortKeyLess(0, 7, 7, olderWriteTime, olderWriteTime,
                              ImageSortCriterion::Added, false) &&
          !IsImageSortKeyLess(0, 7, 7, olderWriteTime, olderWriteTime,
                              ImageSortCriterion::Added, true) &&
          !IsImageSortKeyLess(0, 7, 7, olderWriteTime, olderWriteTime,
                              ImageSortCriterion::Modified, false) &&
          !IsImageSortKeyLess(0, 7, 7, olderWriteTime, olderWriteTime,
                              ImageSortCriterion::Modified, true),
          "sort comparators treat equal keys as equivalent so stable_sort preserves existing order");
    Check(IsSupportedImageExtension(L".JPG"), "JPG extension");
'@ 'automated sort criterion direction and stability tests'

# Add an independently configurable Ctrl+* binding. VK_MULTIPLY produces the literal '*' label.
Edit-Source "src/native_settings.hpp" '    MoveUp, MoveDown, FirstImage, LastImage, ThumbIncrease, ThumbDecrease, ExportPdf,
    Count' '    MoveUp, MoveDown, FirstImage, LastImage, ThumbIncrease, ThumbDecrease, ExportPdf, SelectNumberedDuplicates,
    Count' 'new duplicate-selection shortcut action'
Edit-Source "src/native_settings.cpp" '    {ShortcutAction::ThumbDecrease,L"thumbDecrease",L"サムネイルを縮小",L"サムネイルの表示サイズを1段階小さくします。",{ VK_OEM_MINUS,false,false,false }},
    {ShortcutAction::ExportPdf,L"exportPdf",L"選択画像をPDFに書き出す",L"選択した画像を一覧順で複数ページのPDFに書き出します。",{ VK_RETURN,true,false,true }}
}};' @'
    {ShortcutAction::ThumbDecrease,L"thumbDecrease",L"サムネイルを縮小",L"サムネイルの表示サイズを1段階小さくします。",{ VK_OEM_MINUS,false,false,false }},
    {ShortcutAction::ExportPdf,L"exportPdf",L"選択画像をPDFに書き出す",L"選択した画像を一覧順で複数ページのPDFに書き出します。",{ VK_RETURN,true,false,true }},
    {ShortcutAction::SelectNumberedDuplicates,L"selectNumberedDuplicates",L"(数字)付きファイルを選択",L"ファイル名の拡張子直前が(1)などの連番になっている画像だけを選択します。",{ VK_MULTIPLY,true,false,false }}
}};
'@ 'duplicate-selection shortcut definition'
Edit-Source "src/native_settings.cpp" 'std::wstring KeyName(UINT key) {
    if (key == VK_OEM_PLUS || key == VK_ADD) return L"+";' @'
std::wstring KeyName(UINT key) {
    if (key == VK_MULTIPLY) return L"*";
    if (key == VK_OEM_PLUS || key == VK_ADD) return L"+";
'@ 'asterisk shortcut display'
$settingsTestPath = Join-Path $ProjectRoot "tests/native_settings_tests.cpp"
$settingsTest = Read-TextLf $settingsTestPath
$definitionCountMatches = [regex]::Matches($settingsTest, '(?m)definitions\.size\(\)\s*==\s*(19|20)\b')
$bindingCountMatches = [regex]::Matches($settingsTest, '(?m)settings\.shortcuts\.size\(\)\s*==\s*(19|20)\b')
if ($definitionCountMatches.Count -ne 1 -or $bindingCountMatches.Count -ne 1) {
    throw "Expected one configurable-shortcut count and one default-binding count in tests/native_settings_tests.cpp."
}
$settingsTest = [regex]::Replace($settingsTest, '(?m)(definitions\.size\(\)\s*==\s*)(19|20)\b', '${1}21')
$settingsTest = [regex]::Replace($settingsTest, '(?m)(settings\.shortcuts\.size\(\)\s*==\s*)(19|20)\b', '${1}21')
$settingsTest = $settingsTest.Replace('"19 configurable shortcut definitions"', '"21 configurable shortcut definitions"')
$settingsTest = $settingsTest.Replace('"20 configurable shortcut definitions"', '"21 configurable shortcut definitions"')
$settingsTest = $settingsTest.Replace('"19 default shortcut bindings"', '"21 default shortcut bindings"')
$settingsTest = $settingsTest.Replace('"20 default shortcut bindings"', '"21 default shortcut bindings"')
Write-TextLf $settingsTestPath $settingsTest
Edit-Source "tests/native_settings_tests.cpp" '    const auto ctrlZ=settings.shortcuts[static_cast<std::size_t>(ir::ShortcutAction::Undo)];' @'
    const auto duplicateSelect=settings.shortcuts[static_cast<std::size_t>(ir::ShortcutAction::SelectNumberedDuplicates)];
    Check(duplicateSelect.key==VK_MULTIPLY&&duplicateSelect.ctrl&&!duplicateSelect.alt&&!duplicateSelect.shift,
          "numbered duplicate selection defaults to Ctrl+*");
    Check(ir::ShortcutMatches(duplicateSelect,VK_MULTIPLY,true,false,false),
          "Ctrl+* matches numbered duplicate selection");
    Check(ir::FormatShortcut(duplicateSelect)==L"Ctrl + *",
          "Ctrl+* is displayed as an asterisk rather than a virtual-key name");
    const auto ctrlZ=settings.shortcuts[static_cast<std::size_t>(ir::ShortcutAction::Undo)];
'@ 'shortcut default and matching tests'

# Sorting now has independent rule and direction states. Manual order remains a distinct active state.
Edit-Source "src/main.cpp" 'enum class SortMode : std::uint8_t { Manual, NameAscending, NameDescending };' @'
enum class SortMode : std::uint8_t {
    Manual, NameAscending, NameDescending, AddedAscending, AddedDescending, ModifiedAscending, ModifiedDescending
};
bool IsDescendingSortMode(SortMode mode) noexcept {
    return mode == SortMode::NameDescending || mode == SortMode::AddedDescending ||
           mode == SortMode::ModifiedDescending;
}
SortMode AscendingSortMode(SortMode mode) noexcept {
    switch (mode) {
    case SortMode::AddedAscending: case SortMode::AddedDescending: return SortMode::AddedAscending;
    case SortMode::ModifiedAscending: case SortMode::ModifiedDescending: return SortMode::ModifiedAscending;
    default: return SortMode::NameAscending;
    }
}
SortMode OppositeSortMode(SortMode mode) noexcept {
    switch (AscendingSortMode(mode)) {
    case SortMode::AddedAscending: return IsDescendingSortMode(mode) ? SortMode::AddedAscending : SortMode::AddedDescending;
    case SortMode::ModifiedAscending: return IsDescendingSortMode(mode) ? SortMode::ModifiedAscending : SortMode::ModifiedDescending;
    default: return IsDescendingSortMode(mode) ? SortMode::NameAscending : SortMode::NameDescending;
    }
}
const wchar_t* SortModeLabel(SortMode mode) noexcept {
    switch (AscendingSortMode(mode)) {
    case SortMode::AddedAscending: return L"追加順";
    case SortMode::ModifiedAscending: return L"更新日時順";
    default: return L"名前順";
    }
}
'@ 'multi-rule sort modes and helpers'
Edit-Source "src/main.cpp" 'struct ImageItem {
    std::uint64_t id{};
    fs::path path;' 'struct ImageItem {
    std::uint64_t id{};
    std::uint64_t addedOrder{};
    fs::path path;' 'persistent addition sequence on image items'
Edit-Source "src/main.cpp" 'struct ReorderCommand { std::vector<std::uint64_t> beforeOrder; std::vector<std::uint64_t> afterOrder; SortMode beforeSortMode{SortMode::NameAscending}; SortMode afterSortMode{SortMode::NameAscending}; };' 'struct ReorderCommand { std::vector<std::uint64_t> beforeOrder; std::vector<std::uint64_t> afterOrder; SortMode beforeSortMode{SortMode::NameAscending}; SortMode afterSortMode{SortMode::NameAscending}; SortMode beforeLastSortMode{SortMode::NameAscending}; SortMode afterLastSortMode{SortMode::NameAscending}; };' 'remember sort rule across undo and redo'

# Assign addition sequence once. It survives moves, sorts, Undo/Redo, and session restoration.
Edit-Source "src/main.cpp" '            item.id=nextId_++;
            item.revision=item.id;
            item.path=std::move(path);' '            item.id=nextId_++;
            item.revision=item.id;
            item.addedOrder=nextAddedOrder_++;
            item.path=std::move(path);' 'assign file addition sequence'
Edit-Source "src/main.cpp" '            outputItem.id=nextId_++;
            outputItem.revision=outputItem.id;
            outputItem.path=result->output;' '            outputItem.id=nextId_++;
            outputItem.revision=outputItem.id;
            outputItem.addedOrder=nextAddedOrder_++;
            outputItem.path=result->output;' 'assign joined image addition sequence'
Edit-Source "src/main.cpp" '    std::uint64_t nextId_{1};' '    std::uint64_t nextId_{1};
    std::uint64_t nextAddedOrder_{1};' 'addition sequence counter'

# Selection only affects matching cards; the original source files are never renamed or modified.
Edit-Source "src/main.cpp" '    void ToggleSelectAll(){
        if(items_.empty())return;' @'
    void SelectNumberedDuplicates() {
        if (items_.empty()) return;
        auto before = CaptureSelectionSnapshot();
        std::size_t first = items_.size();
        std::size_t count = 0;
        for (std::size_t index = 0; index < items_.size(); ++index) {
            auto& item = items_[index];
            item.selected = ir::IsNumberedDuplicateSuffix(item.name);
            if (item.selected) {
                if (first == items_.size()) first = index;
                ++count;
            }
        }
        if (first < items_.size()) {
            selectedId_ = items_[first].id;
            anchorIndex_ = first;
            EnsureGridIndexVisible(first);
            ApplyPreviewPaneWidthForSelectedAspect();
        } else {
            selectedId_ = 0;
            anchorIndex_ = items_.size();
            activePreviewAspectKey_ = 0;
        }
        RecordSelectionTransition(std::move(before));
        statusMessage_ = count
            ? std::to_wstring(count) + L" 個の(数字)付きファイルを選択しました。"
            : L"(数字)付きのファイルはありません。";
        UpdateScrollBar();
        InvalidateRect(hwnd_, nullptr, FALSE);
    }
    void ToggleSelectAll(){
        if(items_.empty())return;
'@ 'select numbered duplicate image files'
Edit-Source "src/main.cpp" '            case ir::ShortcutAction::ThumbDecrease:
                if(previewMode_){
                    if(previewSpread_&&joinedPreviewPath_.empty())AdjustSpreadPreviewZoom(previewActiveSlot_,-0.1f,false);
                    else AdjustSinglePreviewZoom(-0.1f);
                }else SetThumbnailSize(thumbnailSize_-ir::kThumbnailSizeStep);
                break;
            case ir::ShortcutAction::ExportPdf: ExportSelectedImagesToPdf(); break;
            case ir::ShortcutAction::Count: break;' @'
            case ir::ShortcutAction::ThumbDecrease:
                if(previewMode_){
                    if(previewSpread_&&joinedPreviewPath_.empty())AdjustSpreadPreviewZoom(previewActiveSlot_,-0.1f,false);
                    else AdjustSinglePreviewZoom(-0.1f);
                }else SetThumbnailSize(thumbnailSize_-ir::kThumbnailSizeStep);
                break;
            case ir::ShortcutAction::ExportPdf: ExportSelectedImagesToPdf(); break;
            case ir::ShortcutAction::SelectNumberedDuplicates:
                if(!previewMode_)SelectNumberedDuplicates();
                break;
            case ir::ShortcutAction::Count: break;
'@ 'dispatch duplicate-selection shortcut'

# Right-clicking the sort button opens its own menu; card context menus remain unchanged.
Edit-Source "src/main.cpp" '    void RightClick(int x, int y) {
        const auto index = HitTest(x,y);
        if (!index) return;
        // Match left-click/double-click stale-card recovery before exposing
        // actions that would operate on a deleted source path.
        if(QueueMissingClickValidation(*index))return;
        if (!items_[*index].selected) SelectOnlyAndRecord(*index);
        HMENU menu = CreatePopupMenu();
        AppendMenuW(menu, MF_STRING, 2, L"ファイル名を変更");
        AppendMenuW(menu, MF_STRING, 3, L"ファイルの場所を開く");
        AppendMenuW(menu, MF_STRING, 4, L"比較マークを切り替え");
        AppendMenuW(menu, MF_STRING, 6, L"PDFに書き出す\tCtrl+Shift+Enter");
        AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
        AppendMenuW(menu, MF_STRING, 5, L"一覧から除外（元ファイルは削除しない）");
        POINT screenPoint{x, y};
        ClientToScreen(hwnd_, &screenPoint);
        const auto command = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON, screenPoint.x, screenPoint.y, 0, hwnd_, nullptr);
        DestroyMenu(menu);
        switch (command) {
        case 2: RenameSelectedWithDialog(); break;
        case 3: RevealSelected(); break;
        case 4: ToggleComparisonMark(); break;
        case 5: RemoveSelectedFromList(); break;
        case 6: ExportSelectedImagesToPdf(); break;
        }
    }' @'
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
    void RightClick(int x, int y) {
        if (ToolbarVisibleForPaint() && y >= kTitlebarHeight && y < kToolbarHeight) {
            const auto sortButton = std::find_if(buttons_.begin(), buttons_.end(), [&](const ButtonRect& button) {
                return button.id == ButtonId::Sort &&
                    static_cast<float>(x) >= button.rect.left && static_cast<float>(x) <= button.rect.right &&
                    static_cast<float>(y) >= button.rect.top && static_cast<float>(y) <= button.rect.bottom;
            });
            if (sortButton != buttons_.end()) {
                ShowSortDropdown(x, y);
                return;
            }
        }
        const auto index = HitTest(x,y);
        if (!index) return;
        // Match left-click/double-click stale-card recovery before exposing
        // actions that would operate on a deleted source path.
        if(QueueMissingClickValidation(*index))return;
        if (!items_[*index].selected) SelectOnlyAndRecord(*index);
        HMENU menu = CreatePopupMenu();
        AppendMenuW(menu, MF_STRING, 2, L"ファイル名を変更");
        AppendMenuW(menu, MF_STRING, 3, L"ファイルの場所を開く");
        AppendMenuW(menu, MF_STRING, 4, L"比較マークを切り替え");
        AppendMenuW(menu, MF_STRING, 6, L"PDFに書き出す\tCtrl+Shift+Enter");
        AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
        AppendMenuW(menu, MF_STRING, 5, L"一覧から除外（元ファイルは削除しない）");
        POINT screenPoint{x, y};
        ClientToScreen(hwnd_, &screenPoint);
        const auto command = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON, screenPoint.x, screenPoint.y, 0, hwnd_, nullptr);
        DestroyMenu(menu);
        switch (command) {
        case 2: RenameSelectedWithDialog(); break;
        case 3: RevealSelected(); break;
        case 4: ToggleComparisonMark(); break;
        case 5: RemoveSelectedFromList(); break;
        case 6: ExportSelectedImagesToPdf(); break;
        }
    }
'@ 'right-click sort dropdown without changing image context menu'
Edit-Source "src/main.cpp" '            case ButtonId::Sort:SortByName();break;' '            case ButtonId::Sort:SortByCurrentRule();break;' 'left-click current sort rule behavior'
Edit-Source "src/main.cpp" '        case ButtonId::Sort:return sortMode_==SortMode::NameDescending
            ?L"ファイル名順を降順（A↓）に並べ替え"
            :L"ファイル名順を昇順（A↑）に並べ替え";' @'
        case ButtonId::Sort: {
            const auto mode = sortMode_ == SortMode::Manual ? lastSortMode_ : sortMode_;
            return std::wstring(L"並び替え: ") + SortModeLabel(mode) +
                (IsDescendingSortMode(mode) ? L"（降順）" : L"（昇順）") +
                L"。左クリック: 現在ルールを適用／昇降順切替。右クリック: ルール選択。";
        }
'@ 'sort button tooltip reflects active rule'
$sortMethodsOld = @'
    void SortByName(){
        if(items_.empty())return;
        ReorderCommand command;
        command.beforeSortMode=sortMode_;
        command.afterSortMode=sortMode_==SortMode::NameAscending
            ?SortMode::NameDescending:SortMode::NameAscending;
        command.beforeOrder.reserve(items_.size());
        for(const auto& item:items_)command.beforeOrder.push_back(item.id);
        sortMode_=command.afterSortMode;
        SortItemsByCurrentMode();
        for(const auto& item:items_)command.afterOrder.push_back(item.id);
        if(command.beforeOrder!=command.afterOrder)
            CapturePendingOrderBaseline(command.beforeOrder);
        PushHistory(std::move(command));
        statusMessage_=sortMode_==SortMode::NameAscending
            ?L"ファイル名順（昇順）に並べ替えました。Undoで戻せます。"
            :L"ファイル名順（降順）に並べ替えました。Undoで戻せます。";
        UpdateScrollBar();InvalidateRect(hwnd_,nullptr,FALSE);
    }
'@
$sortMethodsNew = @'
    void SortByCurrentRule() {
        if (items_.empty()) return;
        const auto target = sortMode_ == SortMode::Manual ? lastSortMode_ : OppositeSortMode(sortMode_);
        ApplySortMode(target);
    }
    void SortByRule(SortMode rule) {
        if (items_.empty()) return;
        ApplySortMode(AscendingSortMode(rule));
    }
    void ApplySortMode(SortMode target) {
        if (items_.empty() || target == SortMode::Manual) return;
        if (sortMode_ == target && lastSortMode_ == AscendingSortMode(target)) return;
        ReorderCommand command;
        command.beforeSortMode = sortMode_;
        command.afterSortMode = target;
        command.beforeLastSortMode = lastSortMode_;
        command.afterLastSortMode = AscendingSortMode(target);
        command.beforeOrder.reserve(items_.size());
        for (const auto& item : items_) command.beforeOrder.push_back(item.id);
        sortMode_ = target;
        lastSortMode_ = command.afterLastSortMode;
        SortItemsByCurrentMode();
        for (const auto& item : items_) command.afterOrder.push_back(item.id);
        PushHistory(std::move(command));
        statusMessage_ = std::wstring(SortModeLabel(sortMode_)) +
            (IsDescendingSortMode(sortMode_) ? L"（降順）" : L"（昇順）") +
            L"に並べ替えました。Undoで戻せます。";
        SaveSettings();
        UpdateScrollBar();
        InvalidateRect(hwnd_, nullptr, FALSE);
    }
'@
Edit-Source "src/main.cpp" $sortMethodsOld $sortMethodsNew "sort rule selection and direction toggle logic"
$sortComparatorOld = @'
        const bool descending=sortMode_==SortMode::NameDescending;
        std::stable_sort(items_.begin(),items_.end(),[&](const auto& left,const auto& right){
            const int order=CompareFileNamesNatural(left.name,right.name);
            return descending?order>0:order<0;
        });
'@
$sortComparatorNew = @'
        const bool descending = IsDescendingSortMode(sortMode_);
        const auto rule = AscendingSortMode(sortMode_);
        std::stable_sort(items_.begin(), items_.end(), [&](const auto& left, const auto& right) {
            int order = 0;
            if (rule == SortMode::NameAscending) {
                order = CompareFileNamesNatural(left.name, right.name);
            } else if (rule == SortMode::AddedAscending) {
                order = left.addedOrder < right.addedOrder ? -1 :
                        left.addedOrder > right.addedOrder ? 1 : 0;
            } else {
                order = left.modified < right.modified ? -1 :
                        left.modified > right.modified ? 1 : 0;
            }
            return descending ? order > 0 : order < 0;
        });
'@
Edit-Source "src/main.cpp" $sortComparatorOld $sortComparatorNew "sort by name addition sequence and last-write time"
Edit-Source "src/main.cpp" '    bool ApplyHistory(ReorderCommand& c,bool forward){
        if(!ApplyOrder(forward?c.afterOrder:c.beforeOrder))return false;
        sortMode_=forward?c.afterSortMode:c.beforeSortMode;
        return true;
    }' @'
    bool ApplyHistory(ReorderCommand& c,bool forward){
        if(!ApplyOrder(forward?c.afterOrder:c.beforeOrder))return false;
        sortMode_=forward?c.afterSortMode:c.beforeSortMode;
        lastSortMode_=forward?c.afterLastSortMode:c.beforeLastSortMode;
        return true;
    }
'@ 'undo and redo restore selected sort rule'
Edit-Source "src/main.cpp" '                ReorderCommand command;
                command.beforeSortMode=sortMode_;
                command.afterSortMode=SortMode::Manual;' '                ReorderCommand command;
                command.beforeSortMode=sortMode_;
                command.afterSortMode=SortMode::Manual;
                command.beforeLastSortMode=lastSortMode_;
                command.afterLastSortMode=lastSortMode_;' 'manual drag history preserves sort rule'

# Persist the chosen rule in settings and session data. Session v1 remains readable.
Edit-Source "src/main.cpp" '    void LoadSettings(){
        const auto path=SettingsPath();' @'
    void LoadSettings(){
        const auto path=SettingsPath();
        const int savedSortRule=GetPrivateProfileIntW(L"sorting",L"rule",
            static_cast<int>(SortMode::NameAscending),path.c_str());
        lastSortMode_=(savedSortRule==static_cast<int>(SortMode::AddedAscending))?SortMode::AddedAscending:
            (savedSortRule==static_cast<int>(SortMode::ModifiedAscending))?SortMode::ModifiedAscending:
            SortMode::NameAscending;
'@ 'load last sort rule setting'
Edit-Source "src/main.cpp" '    void SaveSettings(){
        const auto path=SettingsPath();' @'
    void SaveSettings(){
        const auto path=SettingsPath();
        WritePrivateProfileStringW(L"sorting",L"rule",
            std::to_wstring(static_cast<unsigned int>(lastSortMode_)).c_str(),path.c_str());
'@ 'save last sort rule setting'
Edit-Source "src/main.cpp" '        const std::uint32_t version=1;
        const std::uint32_t itemCount=static_cast<std::uint32_t>(items_.size());
        const std::uint32_t savedSortMode=static_cast<std::uint32_t>(sortMode_);' @'
        const std::uint32_t version=2;
        const std::uint32_t itemCount=static_cast<std::uint32_t>(items_.size());
        const std::uint32_t savedSortMode=static_cast<std::uint32_t>(sortMode_);
        const std::uint32_t savedLastSortMode=static_cast<std::uint32_t>(lastSortMode_);
'@ 'session v2 sort rule fields'
Edit-Source "src/main.cpp" '        if(!output.good()||!writeValue(version)||!writeValue(itemCount)||
           !writeValue(savedSortMode)||!writeValue(sessionFlags)||!writeValue(spreadOffset)||' '        if(!output.good()||!writeValue(version)||!writeValue(itemCount)||
           !writeValue(savedSortMode)||!writeValue(savedLastSortMode)||!writeValue(sessionFlags)||!writeValue(spreadOffset)||' 'write session last sort rule'
Edit-Source "src/main.cpp" '            if(pathText.empty()||!writeString(pathText,32767U))return fail();
            auto flags=static_cast<std::uint8_t>' '            if(pathText.empty()||!writeString(pathText,32767U)||!writeValue(item.addedOrder))return fail();
            auto flags=static_cast<std::uint8_t>' 'write persistent addition sequence'
Edit-Source "src/main.cpp" '            std::wstring renameDisplayName;
        };' '            std::wstring renameDisplayName;
            std::uint64_t addedOrder{};
        };' 'saved item addition sequence'
Edit-Source "src/main.cpp" '        std::uint32_t version{},itemCount{},savedSortMode{},sessionFlags{};
        std::int32_t spreadOffset{};
        double savedScroll{};
        std::uint8_t renameActive{};
        std::uint32_t renameConflicts{};
        if(!input.read(magic,sizeof(magic))||std::memcmp(magic,expectedMagic,sizeof(magic))!=0||
           !readValue(version)||version!=1||!readValue(itemCount)||itemCount>ir::kMaxImages||
           !readValue(savedSortMode)||savedSortMode>static_cast<std::uint32_t>(SortMode::NameDescending)||
           !readValue(sessionFlags)||(sessionFlags&~1U)!=0||
           !readValue(spreadOffset)||spreadOffset<0||spreadOffset>1||
           !readValue(savedScroll)||!std::isfinite(savedScroll)||savedScroll<0.0||
           !readValue(renameActive)||renameActive>1||
           !readValue(renameConflicts)||renameConflicts>itemCount)return invalid();' @'
        std::uint32_t version{},itemCount{},savedSortMode{},savedLastSortMode{},sessionFlags{};
        std::int32_t spreadOffset{};
        double savedScroll{};
        std::uint8_t renameActive{};
        std::uint32_t renameConflicts{};
        if(!input.read(magic,sizeof(magic))||std::memcmp(magic,expectedMagic,sizeof(magic))!=0||
           !readValue(version)||(version!=1&&version!=2)||!readValue(itemCount)||itemCount>ir::kMaxImages||
           !readValue(savedSortMode)||savedSortMode>static_cast<std::uint32_t>(SortMode::ModifiedDescending))
            return invalid();
        if(version>=2){
            if(!readValue(savedLastSortMode))return invalid();
        }else{
            const auto legacyMode=static_cast<SortMode>(savedSortMode);
            savedLastSortMode=static_cast<std::uint32_t>(
                legacyMode==SortMode::Manual?SortMode::NameAscending:AscendingSortMode(legacyMode));
        }
        if(savedLastSortMode!=static_cast<std::uint32_t>(SortMode::NameAscending)&&
           savedLastSortMode!=static_cast<std::uint32_t>(SortMode::AddedAscending)&&
           savedLastSortMode!=static_cast<std::uint32_t>(SortMode::ModifiedAscending))return invalid();
        if(!readValue(sessionFlags)||(sessionFlags&~1U)!=0||
           !readValue(spreadOffset)||spreadOffset<0||spreadOffset>1||
           !readValue(savedScroll)||!std::isfinite(savedScroll)||savedScroll<0.0||
           !readValue(renameActive)||renameActive>1||
           !readValue(renameConflicts)||renameConflicts>itemCount)return invalid();
'@ 'backward-compatible session sort rule reader'
Edit-Source "src/main.cpp" '        std::size_t totalPathCharacters=0;
        std::size_t primaryCount=0;
        for(std::uint32_t i=0;i<itemCount;++i){' '        std::size_t totalPathCharacters=0;
        std::size_t primaryCount=0;
        std::unordered_set<std::uint64_t> seenAddedOrders;
        seenAddedOrders.reserve(itemCount);
        for(std::uint32_t i=0;i<itemCount;++i){' 'validate persisted addition sequences'
Edit-Source "src/main.cpp" '            SavedItem saved;
            saved.path=fs::path(pathText);' @'
            SavedItem saved;
            saved.path=fs::path(pathText);
            saved.addedOrder=static_cast<std::uint64_t>(i)+1U;
            if(version>=2&&!readValue(saved.addedOrder))return invalid();
            if(saved.addedOrder==0||saved.addedOrder==std::numeric_limits<std::uint64_t>::max()||
               !seenAddedOrders.insert(saved.addedOrder).second)return invalid();
'@ 'read and validate persisted addition sequence'
Edit-Source "src/main.cpp" '            const auto& record=*saved->second;
            item.compareMark=(record.flags&1U)!=0;' '            const auto& record=*saved->second;
            item.addedOrder=record.addedOrder;
            nextAddedOrder_=std::max(nextAddedOrder_,record.addedOrder+1U);
            item.compareMark=(record.flags&1U)!=0;' 'restore original addition order'
Edit-Source "src/main.cpp" '        sortMode_=static_cast<SortMode>(savedSortMode);
        sidePreviewSpreadPairingOffset_=spreadOffset;' '        sortMode_=static_cast<SortMode>(savedSortMode);
        lastSortMode_=static_cast<SortMode>(savedLastSortMode);
        sidePreviewSpreadPairingOffset_=spreadOffset;' 'restore current sort rule'

$sortComparatorOld = @'
        const bool descending = IsDescendingSortMode(sortMode_);
        const auto rule = AscendingSortMode(sortMode_);
        std::stable_sort(items_.begin(), items_.end(), [&](const auto& left, const auto& right) {
            int order = 0;
            if (rule == SortMode::NameAscending) {
                order = CompareFileNamesNatural(left.name, right.name);
            } else if (rule == SortMode::AddedAscending) {
                order = left.addedOrder < right.addedOrder ? -1 :
                        left.addedOrder > right.addedOrder ? 1 : 0;
            } else {
                order = left.modified < right.modified ? -1 :
                        left.modified > right.modified ? 1 : 0;
            }
            return descending ? order > 0 : order < 0;
        });
'@
$sortComparatorNew = @'
        const bool descending = IsDescendingSortMode(sortMode_);
        const auto rule = AscendingSortMode(sortMode_);
        const auto criterion = rule == SortMode::NameAscending ? ir::ImageSortCriterion::Name :
            rule == SortMode::AddedAscending ? ir::ImageSortCriterion::Added : ir::ImageSortCriterion::Modified;
        std::stable_sort(items_.begin(), items_.end(), [&](const auto& left, const auto& right) {
            const int nameComparison = criterion == ir::ImageSortCriterion::Name
                ? CompareFileNamesNatural(left.name, right.name) : 0;
            return ir::IsImageSortKeyLess(nameComparison,
                left.addedOrder, right.addedOrder, left.modified, right.modified, criterion, descending);
        });
'@
Edit-Source "src/main.cpp" $sortComparatorOld $sortComparatorNew "use the tested sort comparator without changing natural filename ordering"

# Add current sort rule state beside the active sorted/manual state.
Edit-Source "src/main.cpp" '    SortMode sortMode_{SortMode::NameAscending};
    ir::NativeSettings nativeSettings_' '    SortMode sortMode_{SortMode::NameAscending};
    SortMode lastSortMode_{SortMode::NameAscending};
    ir::NativeSettings nativeSettings_' 'last sort mode member'

# Installer metadata and app-specific handoff/history names.
$installerPath = Join-Path $ProjectRoot "packaging/ImageRenamer-Native.iss"
if (Test-Path -LiteralPath $installerPath -PathType Leaf) {
    Edit-Source "packaging/ImageRenamer-Native.iss" '#define AppVersion "2.0.104"
#define AppExe "ImageRenamer-Native-v2.0.104.exe"' '#define AppVersion "2.0.105"
#define AppExe "ImageRenamer-Native-v2.0.105.exe"' 'installer version metadata'
}

Edit-Source "README.md" '# Image Renamer Native v2.0.104 — Foundation Preview' '# Image Renamer Native v2.0.105 — Foundation Preview' 'README product title'
Edit-Source "README.md" '## v2.0.104 — 並び替え後のShift範囲選択アンカーを移動先へ追従' @'
## v2.0.105 — (数字)付きファイルの一括選択と3種類のソート

- 設定可能な「(数字)付きファイルを選択」ショートカットを追加。初期割り当てはテンキーの * を使う Ctrl + *。設定画面から変更できる。
- 判定は拡張子直前のファイル名末尾が (1) などの数字だけで構成される場合に限定。通常の連番名や途中にある数字は誤選択しない。
- ソートボタンを右クリックすると「名前順」「追加順」「更新日時順」を選択できる。左クリックは現在のルールを手動順から適用し、適用中は昇順／降順を切り替える。
- 追加順のキーは画像の登録時に採番し、ドラッグ・Undo/Redo・セッション保存／復元後も維持。更新日時は各画像の最終更新時刻を利用する。
- 既存の画像右クリックメニュー、ファイル実体、比較マーク、選択アンカー、Undo/Redoの順序履歴は維持する。

## v2.0.104 — 並び替え後のShift範囲選択アンカーを移動先へ追従
'@ 'README v2.0.105 release notes'
Edit-Source "DEVELOPMENT-HANDOFF-JA.md" '製品バージョン：**v2.0.104**' '製品バージョン：**v2.0.105**' 'handoff current version'
Edit-Source "DEVELOPMENT-HANDOFF-JA.md" '最新の修正：v2.0.104でドラッグ並び替え後のShift範囲選択アンカーをファイルIDで新しい位置へ再対応付け。' '最新の修正：v2.0.105で(数字)付きファイル選択ショートカットと、名前／追加／更新日時の3基準ソートを追加。v2.0.104のドラッグ並び替え後アンカー修正も維持。' 'handoff latest summary'
Edit-Source "DEVELOPMENT-HANDOFF-JA.md" '## v2.0.104 — 並び替え後のShift範囲選択アンカーを移動先へ追従' @'
## v2.0.105 — (数字)付きファイル選択と3種類のソート

- 要求：重複画像候補をすぐ選択できるショートカットを追加。初期割り当てはCtrl+*、設定から変更可能。ソート基準に名前順／追加順／更新日時順を追加し、ソートボタン右クリックで選択する。
- 選択処理：ファイル名の拡張子直前にある末尾パターン (数字) のみを候補とする。候補以外は選択解除し、最初の候補を主選択およびShift範囲選択アンカーにする。元ファイルの変更・移動・削除は行わない。
- ソート：右クリックメニューで基準を選択して昇順を適用。左クリックは手動順なら保存済みの基準を昇順で適用し、適用中は同じ基準の昇順／降順を切り替える。手動ドラッグ、追加、結合、ファイル移動後も最後に選んだ基準を維持する。
- 追加順：画像追加時に採番した addedOrder を保持。ドラッグ、Undo/Redo、セッション保存／復元をまたいで値を維持する。セッション形式をv2へ更新し、v1形式も読み込み可能にして既存ユーザーデータとの互換性を維持。
- 更新日時：既存の ImageItem::modified を使用。既存の外部変更検出／再読み込みで更新される値を並べ替えに反映する。
- 影響範囲：キーボードショートカット設定、選択状態・主選択・アンカー、SortMode、ReorderCommand、セッション保存、ツールバー右クリック、既存画像用右クリックメニュー。
- 回帰防止：番号パターンの境界テスト、初期Ctrl+*および表示文字のショートカットテスト、既存の自然順比較・範囲選択アンカー・Undo/Redoテストを実行する。追加順のセッションv1後方互換とv2の採番復元を検証する。
- 未検証事項：Windows実機上のマウス操作／設定画面の視認性はCIの単体テストと分けて記録する。

## v2.0.104 — 並び替え後のShift範囲選択アンカーを移動先へ追従
'@ 'handoff v2.0.105 detail'
Edit-Source "DEVELOPMENT-LOG-JA.md" '## 2026-11-26 — v2.0.104：並び替え後のShift範囲選択アンカーを修正' @'
## 2026-12-30 — v2.0.105：重複候補選択ショートカットと複数ソート基準

### 要求と修正
- (1) などの番号サフィックスを持つ画像だけを選択する設定可能なショートカットを追加。初期割り当てはCtrl+*（VK_MULTIPLY）。
- ソートボタン右クリックに名前順／追加順／更新日時順のメニューを追加。左クリックは現在のルールを適用し、適用中は昇降順を切り替える。
- addedOrder を永続化し、セッション保存形式をv2へ拡張。従来のv1セッションも読み込み可能にして既存ユーザーデータとの互換性を維持。

### 影響範囲・再発防止
- 選択ID・主選択・Shiftアンカーを既存のSelectionSnapshotに沿って更新。画像ファイル本体には触れない。
- SortMode／ReorderCommand／設定INI／セッション形式／画像追加履歴に変更があるため、並び替え・手動順・Undo/Redo・再起動後復元を回帰対象にする。
- 番号サフィックスは拡張子直前の末尾だけを判定し、途中の数字や非数字を候補にしない。

### 検証
- CTestの全件結果、Windows x64 Releaseビルド、EXE起動スモークテスト、ソース／配布ZIPの検証結果をビルド後に追記する。GUI実機操作は自動テストと区別する。

---

## 2026-11-26 — v2.0.104：並び替え後のShift範囲選択アンカーを修正
'@ 'development log v2.0.105 entry'
Edit-Source "REGRESSION-LEDGER-JA.md" '現行製品：v2.0.104' '現行製品：v2.0.105' 'regression ledger version'
Edit-Source "REGRESSION-LEDGER-JA.md" '# A. UI・操作の再発記録' @'
# A. UI・操作の再発記録

## A-25. 重複候補ショートカットと複数ソート基準の状態不整合（v2.0.105）

- **症状：** (1) などの重複候補が多数ある場合に手作業で探す必要がある。ソート基準が名前順だけで、追加順・更新日時順を選べない。
- **原因：** 既存のショートカット定義に番号付き候補の選択アクションがなく、SortModeが手動／名前昇順／名前降順だけを表現していた。SortModeをManualへ戻す操作では直前のソート基準も失われる設計だった。
- **対策：** 末尾の (数字) と拡張子の境界を共通関数で判定し、専用ショートカットで一致項目のみ選択。SortModeに追加順・更新日時順を追加し、手動状態とは別に最後の基準を保存する。
- **データ保全：** 追加順は採番値で保持し、セッションv2へ保存。v1セッションは読み込み時に当時の表示順を追加順として扱う。画像本体・ファイル名・比較マークは変更しない。
- **必須テスト：** photo (1).jpg、photo(2).png、複数桁、途中の数字、非数字、別拡張子が続くケース。Ctrl+*の既定値・競合・表示。名前／追加／更新日時の昇順降順、手動順からの再適用、ソートUndo/Redo、追加順のセッションv1/v2互換。
- **回帰禁止：** 画像右クリックメニューをソートメニューで置き換えない。ドラッグ並び替え・挿入先判定・選択アンカー・Undo/Redoを壊さない。追加順や更新日時ソートを理由にファイル本体を変更しない。

# B. ファイル処理・Undo/Redo・非同期処理の失敗記録
'@ 'regression ledger v2.0.105 record'
Edit-Source "START-HERE-JA.md" '製品バージョン：**v2.0.103**' '製品バージョン：**v2.0.105**' 'start page version'
Edit-Source "START-HERE-JA.md" '## v2.0.104の直近変更' @'
## v2.0.105の直近変更

- Ctrl+*で拡張子直前が(数字)の画像だけを選択。設定でショートカット変更可能。
- ソートボタン右クリックで名前順／追加順／更新日時順を選択。左クリックは選択中の基準を適用し、適用中は昇降順を切り替える。

## v2.0.104の直近変更
'@ 'start page v2.0.105 entry'

# Give ImageRenamer its own persistent handoff, log, and regression ledger filenames.
$renames = @(
    @("DEVELOPMENT-HANDOFF-JA.md","IMAGE-RENAMER-HANDOFF-JA.md"),
    @("DEVELOPMENT-LOG-JA.md","IMAGE-RENAMER-DEVELOPMENT-LOG-JA.md"),
    @("REGRESSION-LEDGER-JA.md","IMAGE-RENAMER-REGRESSION-LEDGER-JA.md")
)
foreach($pair in $renames){
    $oldPath=Join-Path $ProjectRoot $pair[0]
    $newPath=Join-Path $ProjectRoot $pair[1]
    if(!(Test-Path -LiteralPath $newPath -PathType Leaf)){
        if(!(Test-Path -LiteralPath $oldPath -PathType Leaf)){throw "Expected ImageRenamer document is missing: $($pair[0])"}
        Move-Item -LiteralPath $oldPath -Destination $newPath
    }
}
Edit-Source "IMAGE-RENAMER-HANDOFF-JA.md" '最終更新：2026-11-11  
製品バージョン：**v2.0.105**  
開発ブランチ：`main`' '最終更新：2026-12-30  
製品バージョン：**v2.0.105**  
作業ブランチ：`work/image-renamer-selection-sort`（レビュー待ち。mainは未変更）' 'ImageRenamer handoff branch/date metadata'
Edit-Source "IMAGE-RENAMER-REGRESSION-LEDGER-JA.md" '最終更新：2026-11-11  
現行製品：v2.0.105  
対象ブランチ：main' '最終更新：2026-12-30  
現行製品：v2.0.105  
作業ブランチ：work/image-renamer-selection-sort（レビュー待ち。mainは未変更）' 'ImageRenamer regression ledger branch/date metadata'

Get-ChildItem -LiteralPath $ProjectRoot -Recurse -File |
    Where-Object { $_.Extension -in @(".md",".yml") } |
    ForEach-Object {
        $text=Read-TextLf $_.FullName
        $updated=$text.Replace("DEVELOPMENT-HANDOFF-JA.md","IMAGE-RENAMER-HANDOFF-JA.md")
        $updated=$updated.Replace("DEVELOPMENT-LOG-JA.md","IMAGE-RENAMER-DEVELOPMENT-LOG-JA.md")
        $updated=$updated.Replace("REGRESSION-LEDGER-JA.md","IMAGE-RENAMER-REGRESSION-LEDGER-JA.md")
        if($updated -cne $text){Write-TextLf $_.FullName $updated}
    }

# Verify the exact feature wiring before a build is allowed.
$cmake=Read-TextLf (Join-Path $ProjectRoot "CMakeLists.txt")
$main=Read-TextLf (Join-Path $ProjectRoot "src/main.cpp")
$core=Read-TextLf (Join-Path $ProjectRoot "src/app_core.cpp")
$settings=Read-TextLf (Join-Path $ProjectRoot "src/native_settings.cpp")
$settingsTests=Read-TextLf (Join-Path $ProjectRoot "tests/native_settings_tests.cpp")
$coreTests=Read-TextLf (Join-Path $ProjectRoot "tests/core_tests.cpp")
$checks=@(
    @{Name="CMake v2.0.105";Passed=$cmake.Contains("VERSION 2.0.105")},
    @{Name="v2.0.105 executable output";Passed=$cmake.Contains('OUTPUT_NAME "ImageRenamer-Native-v2.0.105"')},
    @{Name="duplicate suffix predicate";Passed=$core.Contains("bool IsNumberedDuplicateSuffix(std::wstring_view fileName) noexcept")},
    @{Name="duplicate selection action";Passed=$main.Contains("case ir::ShortcutAction::SelectNumberedDuplicates:")},
    @{Name="Ctrl+* default";Passed=$settings.Contains("VK_MULTIPLY,true,false,false")},
    @{Name="numbered selection tests";Passed=$coreTests.Contains("numbered duplicate suffix is detected immediately before the image extension")},
    @{Name="sort dropdown";Passed=$main.Contains("void ShowSortDropdown(int x, int y)")},
    @{Name="added order persisted";Passed=$main.Contains("writeValue(item.addedOrder)") -and $main.Contains("item.addedOrder=record.addedOrder;")},
    @{Name="shared sort comparator";Passed=$core.Contains("bool IsImageSortKeyLess(") -and $main.Contains("ir::IsImageSortKeyLess(")},
    @{Name="updated time sort";Passed=$core.Contains("leftModified < rightModified") -and $coreTests.Contains("modified-time sort is ascending and descending by last-write time")},
    @{Name="sort direction and stable ties tests";Passed=$coreTests.Contains("sort comparators treat equal keys as equivalent so stable_sort preserves existing order")},
    @{Name="session v1/v2 compatibility";Passed=$main.Contains("(version!=1&&version!=2)")},
    @{Name="ImageRenamer-specific handoff";Passed=(Test-Path (Join-Path $ProjectRoot "IMAGE-RENAMER-HANDOFF-JA.md"))},
    @{Name="ImageRenamer-specific log";Passed=(Test-Path (Join-Path $ProjectRoot "IMAGE-RENAMER-DEVELOPMENT-LOG-JA.md"))},
    @{Name="ImageRenamer-specific regression ledger";Passed=(Test-Path (Join-Path $ProjectRoot "IMAGE-RENAMER-REGRESSION-LEDGER-JA.md"))},
    @{Name="shortcut defaults test";Passed=$settingsTests.Contains("Ctrl+* is displayed as an asterisk rather than a virtual-key name")}
)
$failed=@($checks|Where-Object{-not $_.Passed})
if($failed.Count -gt 0){foreach($check in $failed){Write-Host ("FAILED CHECK: "+$check.Name)};throw "v2.0.105 verification failed; refusing to build."}
Write-Host "v2.0.105 feature checks passed. Source version, selection shortcut, sort rules, session compatibility, and app-specific notes are present."
