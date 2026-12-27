# viTek — Kiến trúc

viTek là bộ gõ tiếng Việt theo kiến trúc đích **Spec-Locked Dual-Core, Native Hosts**: 100% **Swift 6 Native** trên Apple (`macOS`, `iOS`, `iPadOS`) và lõi **Rust thuần `std` (`CoreRust/vitek-core`)** xuất cùng C11 ABI (`vitek_core.h`) cho **Linux, Windows và Android**, khoá tương đương 100% bằng `spec/test-vectors.json` ([MULTIPLATFORM-ROADMAP.md](MULTIPLATFORM-ROADMAP.md)).
Đọc kèm: [ENGINE.md](ENGINE.md) (đặc tả engine) · [UX.md](UX.md) (giao diện) · [ROADMAP.md](ROADMAP.md) · [MULTIPLATFORM-ROADMAP.md](MULTIPLATFORM-ROADMAP.md) · [SOURCES.md](../SOURCES.md).

---

## 1. Nguyên tắc

1. **Tự viết.** Không chép code, dữ liệu hay asset từ bộ gõ khác. Mọi hành vi được suy ra từ chính tả tiếng Việt và tài liệu công khai của Apple ([SOURCES.md](../SOURCES.md)).
2. **Engine là hàm thuần.** Engine không biết gì về macOS, iOS, sự kiện hay luồng. Nó nhận ký tự và trả lại chữ. Mọi quyết định "từ này là gì" nằm ở engine, nên kiểm thử được hoàn toàn bằng `swift test` mà không cần host.
3. **Logic soạn thảo nằm ở lõi/session, host thực thi lệnh.** Các quyết định từ vựng, chính tả, gõ tắt, `{{cursor}}`, chế độ ngôn ngữ (`LanguageModeResolver`) và các policy chạm (`TouchInputRouter`) nằm trong `VitekSession` để kiểm thử bằng `swift test`. Trên macOS `DocumentSession` sở hữu giao dịch sửa chữ và `HostCommand`; trên iOS `KeyboardViewController` áp `HostCommand` qua `UITextDocumentProxy` (kèm các panel chrome như emoji/clipboard của extension).
4. **Sửa văn bản có xác minh.** `DocumentSession` chèn chữ đã chốt bằng `insertText` khi đọc lại được vùng chọn và chữ đang sở hữu. Mỗi phím kiểm lại con trỏ, vùng chọn và văn bản; các ô tìm kiếm vì thế nhận chữ trước Space, không phải chờ hết composition. Ứng dụng không đọc được từ đầu dùng marked text làm đường tương thích. Không Backspace giả hay phát lại phím. Đường nhập chữ không cần quyền Trợ năng. Khi quyền hệ thống hiện có cho phép, một CGEventTap chỉ nhận `flagsChanged`, trả nguyên sự kiện và đếm lần nhấn Command trên luồng riêng; IMK dùng định danh này một lần để chốt trước shortcut, kể cả khi đã nhả nhanh, đồng thời bỏ callback trùng đến muộn. Tap không nhận phím chữ và không gọi client; nếu không tạo được tap, dùng đường an toàn chỉ chốt khi Command còn giữ. Quyền Trợ năng còn hỗ trợ vị trí thanh gợi ý (tap chạy ở chế độ `.listenOnly` và tự retry sau khi được cấp quyền). Không đoán vùng thay thế khi mất readback giữa từ.
5. **Một ngôn ngữ, một toolchain.** Swift 6 với strict concurrency, Swift Package Manager, XcodeGen. Host macOS (InputMethodKit) và host iOS/iPadOS (custom keyboard extension) đã cùng dùng `VitekEngine` và `VitekSession`.
6. **Kiểm thử trước khi tin.** Mỗi quy tắc chính tả có ca kiểm thử do chính dự án viết. Một hành vi chưa có test thì coi như chưa có.

## 2. Kiến trúc

```
 ┌──────────────────────── Ứng dụng đang gõ (TextEdit, Safari, Xcode…) ─────────────────────────┐
 │             setMarkedText (chữ đang soạn)            insertText (chữ đã chốt)                │
 └──────────────────────────────────────▲───────────────────────────────────────────────────────┘
                                        │ IMKTextInput
 ┌──────────────────────────────────────┴───────────────────────────────────────────────────────┐
 │ Apps/macOS — host InputMethodKit                                                             │
 │   VitekInputController   NSEvent → HostEvent (KeyMap), HostCommand → client                  │
 │   SettingsStore          UserDefaults ↔ EngineOptions, gõ tắt; đổi là áp dụng ngay           │
 │   menu()                 menu nguồn nhập: VI/EN, dấu, chính tả, gõ tắt, Clipboard              │
 │   SettingsWindow         cửa sổ cài đặt SwiftUI, thanh bên 5 mục (docs/UX.md)                │
 │   TypingHabits (VitekEngine) điểm ưu tiên lưu qua SettingsStore                             │
 └──────────────────────────────────────┬───────────────────────────────────────────────────────┘
                                        │ HostEvent ↓   ↑ SessionOutput { commands, passThrough }
 ┌──────────────────────────────────────┴───────────────────────────────────────────────────────┐
 │ Sources/VitekSession — giao thức soạn thảo, không phụ thuộc nền tảng                         │
 │   DocumentSession     xác minh vùng sửa, giữ quyền sở hữu, điều hướng và vòng đời giao dịch │
 │   InputSession        nối engine với host: khi nào mark, khi nào insert, khi nào cho phím qua│
 │   Shortcuts           gõ tắt khi hết từ, giữ kiểu hoa của người gõ                           │
 │   SimulatedTextField  host giả để test và CLI, đồng thời là tài liệu tham chiếu cho host     │
 └──────────────────────────────────────┬───────────────────────────────────────────────────────┘
                                        │ type(Character) / deleteBackward() / finish()
 ┌──────────────────────────────────────┴───────────────────────────────────────────────────────┐
 │ Sources/VitekEngine — chỉ dùng thư viện chuẩn Swift (không Foundation)                       │
 │   VitekEngine    API công khai: một engine cho mỗi ô nhập                                    │
 │   Composer       một từ: chữ + dấu phụ + một thanh, phím gốc, ba chế độ                      │
 │   Orthography    phụ âm đầu, bảng vần, kiểm tra chính tả, vị trí dấu thanh                   │
 │   Options        Telex/VNI, kiểu đặt dấu, các tuỳ chọn                                       │
 │   Glyphs         bảng ký tự dựng sẵn NFC và tra ngược                                        │
 │   EnglishWords   các từ tiếng Anh giữ nguyên khi gõ Telex (test, reset)                       │
 └──────────────────────────────────────────────────────────────────────────────────────────────┘
```

### Quy tắc phụ thuộc

| Module | Được phụ thuộc vào | Cấm |
|---|---|---|
| `VitekEngine` | thư viện chuẩn Swift | Foundation, AppKit/UIKit, mọi module khác của viTek |
| `VitekSession` | `VitekEngine` | Foundation, framework nền tảng |
| `Apps/macOS` | `VitekSession`, `VitekEngine`, AppKit, SwiftUI, InputMethodKit | gọi thẳng vào chi tiết `Composer`/`Orthography` |
| `vitek-cli` | `VitekSession`, Foundation | — |

Engine và Session không dùng Foundation nên chạy được trong iOS keyboard extension (giới hạn bộ nhớ chặt) và tương thích toolchain Linux ở tầng mã nguồn (CI Swift hiện chạy trên `macos-26`; `ubuntu-latest` trong `pages.yml` chỉ chạy test JS của `site/`).

## 3. Một phím đi qua hệ thống

1. macOS gọi `VitekInputController.handle(_:client:)` với `NSEvent`.
2. `KeyMap` đổi sự kiện thành `HostEvent`:
   * `.character(c)`: ký tự do layout bàn phím sinh ra, không giữ ⌘/⌃/⌥.
   * `.backspace`.
   * `.boundary`: Return, Tab, Esc, phím mũi tên, phím tắt có ⌘/⌃/⌥.
3. `InputSession.handle` hỏi engine:
   * Engine nhận phím vào từ → `[.mark(chữ đang soạn)]`, nuốt phím.
   * Engine từ chối (dấu cách, dấu câu, chữ số không làm dấu) → `finish()` → gõ tắt → `[.insert(từ)]`, cho phím đi tiếp tới ứng dụng.
4. `DocumentSession` giữ giao dịch sửa chữ; host cung cấp `DocumentClient` (vùng chọn, marked range, đọc và ghi chữ). Khi đọc được vùng sửa chính xác, mỗi phím chèn chữ đã chốt, không giữ composition đến Space. Lần chèn đầu dùng vùng chọn mặc định; những lần sửa từ phía sau con trỏ dùng `insertText` với vùng UTF-16 đã xác minh. Chromium gửi lần thay vùng này đến renderer bất đồng bộ nhưng có thể vẫn trả snapshot cũ qua các truy vấn đồng bộ. Module giữ tối đa 32 snapshot giao dịch trước trong tối đa 500 ms, chỉ chấp nhận phản hồi khớp cả vùng, chữ và vùng chọn; phản hồi ngoài chuỗi đó làm mất quyền sửa. Xoá rồi gõ lại cùng giá trị không đủ chứng minh renderer đã xử lý hết các lần ghi. Không ghép `setMarkedText` rồi `insertText` trong cùng phím: Chromium có thể gộp hai lệnh khiến lặp chữ. Vùng và độ dài đều kiểm tra tràn UTF-16. Nếu từ trước kết thúc mà vẫn chưa được xác nhận, từ kế tiếp bắt đầu bằng native mark để host xác định vị trí. Ở lượt phím sau, khi đã đọc được đầy đủ mark và con trỏ, module chốt qua vùng composition hiện tại rồi tiếp tục đường committed; không mark/chốt trong cùng phím. Native fallback cũng đối chiếu các frame đã quan sát trong một khoảng chờ có giới hạn khi marked range hoặc vùng chọn chưa cập nhật, kể cả khi không đọc được chữ. Vị trí dự kiến tính từ lệnh đã gửi; chỉ nhận vị trí anchor được renderer sửa lại khi đọc được toàn bộ chữ đang sở hữu tại vị trí mới.
5. Phím điều hướng/phím tắt, mouse-down, commit và deactivate kết thúc giao dịch bằng chữ đang hiển thị, không chạy khôi phục phím hay gõ tắt. Đổi con trỏ hoặc văn bản ngoài dự kiến bỏ buffer mà không ghi lại từ cũ. Callback chốt tới sau khi client bỏ marked text không chèn lặp. Controller gắn giao dịch với đúng đối tượng client, cô lập trạng thái trên main actor và hoãn callback chốt tái nhập đến sau lần ghi hiện tại. Nếu readback mất giữa từ đã chèn trực tiếp, giữ nguyên chữ trên màn hình và cho các phím còn lại của token đi qua; bắt đầu nhận diện lại sau dấu phân cách. Các module lịch sử không nối vào host (`DirectEditor`, `DirectTypingProbe`, `NativeCompositionWriter`) đã được gỡ khỏi thư viện; đường marked text là chế độ `.marked` bên trong `DocumentSession` (được kiểm chứng bằng `NativeTextInputTests` trên `NSTextView` thật).
6. Giữa hai từ, controller đọc lại `SettingsStore` nếu cài đặt đã đổi, nên đổi kiểu gõ không làm hỏng từ đang soạn.
7. Sửa từ vừa gõ (tuỳ chọn `editPreviousWord`, mặc định bật trên cả hai nền tảng): nếu phím là phím dấu, không có từ đang soạn và con trỏ đứng ngay sau một từ, host đọc từ đó và `resume` nhận quyền sửa đúng vùng đã xác minh. Ứng dụng trả văn bản không khớp thì bỏ qua. Các thay thế thông minh (double-space, snap dấu câu trái, ứng viên `replacementUTF16Length`) đều đi qua `DocumentSession.replaceVerifiedSuffix` — chỉ chạy khi transaction đang `intact` và chữ đọc lại trùng đúng `expectedSuffix`.
8. Trước mỗi từ, host đọc điểm ưu tiên theo bundle ID. Engine nhận dấu chữ hoặc dấu số, dùng điểm ưu tiên để giải quyết cách đọc mơ hồ. Khi chốt từ có tín hiệu rõ, host cập nhật điểm trong UserDefaults. Hồ sơ chỉ chứa hai số nguyên giới hạn từ −3 đến 3.
9. Khi bật gợi ý và đang ở chế độ tiếng Việt, controller đọc tối đa 512 đơn vị UTF-16 trước con trỏ qua IMK sau khi xử lý phím (buffer dự phòng giới hạn 512 Character). `WordCompletions` chạy trên actor riêng. `WordPrediction` tra `PredictionLexicon` bất biến: chỉ mục tiền tố bỏ dấu để tìm nhóm, sau đó kiểm lại từng dấu đã gõ bằng `Spelling`; chỉ mục cụm ưu tiên ngữ cảnh dài hơn, rồi điểm biên tập và lĩnh vực. `BuiltinVocabulary` là dữ liệu khởi đầu tự soạn, không phải từ điển đầy đủ hay mô hình tần suất. Đường code chỉ dùng từ khóa/member đã khai báo và định danh trong ngữ cảnh hiện tại, bỏ string/comment, giữ nguyên hoa/thường và không thêm Space khi nhận. URL/email/đường dẫn hoặc phần đuôi token không thuộc composition bị loại. Dịch vụ macOS chỉ bổ sung khi văn bản có tiền tố và chưa đủ 5 kết quả cục bộ. `WordCandidate` giữ nguồn, điểm và cách chèn. `AccessibilityCaret` vẫn chạy riêng; `SuggestionRequest` vẫn xác minh revision/client/caret/context trước khi hiện và nhận. Định tuyến phím gợi ý nằm trong `SuggestionShortcutPolicy`: mặc định `Tab` 1 phím nhận gợi ý đang chọn (có thể đổi sang `Tab hoặc Space` hoặc `⌥Space`), `⌥Tab`/`⌃N`/`⌃P` chuyển gợi ý, `⌥1–⌥5` chọn trực tiếp, `Shift+Tab` luôn đi thẳng tới host và khi thanh gợi ý ẩn thì `Tab`/`Space` hoàn toàn thuộc ứng dụng. Xem [khung từ điển và QA](PREDICTION.md).

## 4. Bất biến

Khi native mark của Electron còn có anchor chưa xác nhận, một phím biến đổi không đổi độ dài (`d` → `đ`) có thể nhận caret tương đối sau caret document. `DocumentSession` chỉ giữ frame này trong lúc chờ nếu mark text khớp hoặc mark/caret đều từng quan sát; lưu tọa độ native tạm để qua khoảng dừng gõ. Không lấy tọa độ tạm làm vùng ghi tuyệt đối. Có regression dựng lại trace VS Code và kiểm dừng 550 ms trong `DocumentSessionTests`.

Gợi ý bất đồng bộ dùng `SuggestionRequest` để gắn kết quả với revision nhập liệu, client, con trỏ, tiền tố và ngữ cảnh đọc được. Bắt đầu yêu cầu mới, điều hướng, kích hoạt hoặc rời client đều vô hiệu hóa yêu cầu cũ. Host kiểm lại snapshot khi hiện thanh và khi nhận qua `SuggestionShortcutPolicy` (`Tab` / `Space` / `⌥Space` / `⌥1–⌥5` / `Return` sau khi chuyển chọn); chỉ khớp vị trí con trỏ chưa đủ. Ứng viên có `replacementUTF16Length` còn mang `expectedReplacedSuffix` và chỉ được thay khi `DocumentSession.replaceVerifiedSuffix` xác minh đúng chuỗi đó ngay trước con trỏ. Khi không hiện thanh gợi ý (hoặc khi `composingWithMarks` để `Esc` khôi phục phím thô), các phím điều hướng luôn thuộc ứng dụng.

* Trạng thái soạn thảo không dùng chung giữa các ô nhập: mỗi `IMKInputController` (mỗi ô nhập) có một `DocumentSession`/`InputSession` riêng, `VitekEngine` là value type. Tầng ứng dụng có các đối tượng dùng chung có kiểm soát cho cài đặt và hạ tầng (`SettingsStore.shared`, `CommandModifierMonitor.shared`, `NeuralContextScorer.shared`, `AppModeMonitor.shared`) — các module `VitekEngine`/`VitekSession` bản thân không chứa biến toàn cục mutable.
* Đầu ra luôn là NFC dựng sẵn: mỗi chữ Việt đúng một Unicode scalar. Test `GlyphsTests` kiểm tra bảng ký tự với phân rã chuẩn.
* Có hai tầng chọn ngôn ngữ bổ trợ nhau: (1) chọn nguồn nhập macOS `viTek ↔ ABC` bằng 🌐/`⌃Space`; (2) khi đang ở nguồn `viTek`, chế độ nội bộ `InputSession.isVietnamese` (`setVietnamese`, đi qua `DocumentSession.setVietnamese` để áp đủ lệnh đang soạn) cho phép tạm chuyển sang gõ thô tiếng Anh bằng nhấn đúp `⌥` (HUD Liquid Glass), mục menu `VI/EN`, nhớ theo ứng dụng `perAppModes` (`rememberAppMode`) và Focus Filter. Thứ tự ưu tiên thống nhất trong `LanguageModeResolver`: Focus Filter/secure input/trường ASCII cấu trúc → danh sách loại trừ `excludedBundleIDs` (luôn thắng `perAppModes`) → override thủ công theo app/field → `vietnameseEnabled` toàn cục.
* Phím không thuộc từ luôn tới được ứng dụng (`passThrough`), sau khi từ đang soạn đã được chốt.
* Backspace trong lúc soạn xoá ký tự trên màn hình, không phải phím gốc (`việt` ⌫ → `việ`).

## 5. Cấu trúc repo

```text
viTek/
├── Package.swift            # VitekEngine, VitekSession, VitekCore (dynamic C ABI), vitek (CLI), vitek-spec, vitek-bench, vitek-eval, vitek-prediction-bench, vitek-wordlist, test targets
├── VERSION                  # nguồn duy nhất của số phiên bản (YYYYMMDD.X.YYY)
├── spec/
│   └── test-vectors.json    # 1.057 test vector vàng đa nền tảng (sinh & kiểm bằng `vitek-spec`)
├── CoreRust/
│   └── vitek-core/          # lõi Rust thuần `std` (0 dep) xuất C11 ABI v1 cho Linux, Windows, Android (`scripts/verify_rust_c_abi.sh`)
├── Sources/
│   ├── VitekEngine/         # engine thuần Swift
│   ├── VitekSession/        # giao thức host-agnostic
│   ├── CVitekCoreHeaders/   # header C11 chuẩn (`include/vitek_core.h`) cho Linux/Windows/Android
│   ├── CVitekCore/          # thư viện động thuần Swift 6 xuất ABI `vitek_*`
│   ├── vitek-spec/          # sinh & đối chiếu `spec/test-vectors.json` qua cả Swift và C ABI
│   ├── vitek-cli/           # `swift run vitek "vieetj nam"` → việt nam
│   ├── vitek-bench/         # đo CPU-thread time mỗi phím, cổng p99 < 50 µs có exit(1) (hỗ trợ Darwin/Glibc/Musl)
│   ├── vitek-eval/          # bộ đánh giá chất lượng bộ gõ
│   ├── vitek-prediction-bench/ # đo hiệu năng dự đoán từ
│   └── vitek-wordlist/      # sinh lại EnglishWordList.swift (công cụ, không phải sản phẩm)
├── Tests/
│   ├── VitekEngineTests/    # chính tả, Telex, VNI, khôi phục, chỉnh sửa, property test
│   ├── VitekSessionTests/   # lệnh host, gõ tắt, phím nhận gợi ý
│   ├── CVitekCoreTests/     # kiểm thử Swift đối chiếu đầy đủ API C11 `CVitekCore`
│   ├── CVitekCoreSmoke/     # chương trình C11 độc lập liên kết động `-lVitekCore` (`scripts/verify_c_abi.sh`)
│   ├── RepositoryTests/     # VERSION, xcconfig, Cask SHA-256 & kiểm kê SOURCES.md
│   ├── InstallerSmoke/      # smoke test cài nguyên tử + handshake (`Check.swift` chạy trong CI)
│   └── macOSCompatibility/  # các bài QA `@main` chạy qua `scripts/run_macos_compatibility_checks.sh`
├── Apps/
│   ├── Shared/              # thành phần dùng chung macOS & iOS (App Intents, ANE models, WritingView)
│   ├── macOS/
│   │   ├── project.yml      # XcodeGen (không commit .xcodeproj)
│   │   ├── Config/Version.xcconfig
│   │   └── viTek/           # VitekInputController, KeyMap, SettingsStore, SettingsWindow, icon PDF
│   ├── iOS/                 # viTekMobile, viTekKeyboard, viTekWidgets, KeyboardLab
│   ├── linux/               # fcitx5-vitek addon (C++20 + CMake) liên kết CoreRust/vitek-core + Arch/Nix packaging
│   ├── windows/             # vitek-tsf COM TIP (C++20 UTF-16 ITfRange) + Winget/Scoop manifests
│   └── android/             # Kotlin InputMethodService + Canvas 120Hz + C11 JNI bridge (16 KB aligned) + F-Droid
├── site/                    # trang giới thiệu GitHub Pages
├── docs/                    # ARCHITECTURE, ENGINE, UX, ROADMAP
├── .github/, scripts/       # CI, cài đặt dev, phát hành
├── SOURCES.md
└── LICENSE
```

## 6. Build, chạy, cài

```sh
swift test                                   # toàn bộ test engine/session/repo
swift run vitek "Tooi yeeu tieengs Vieetj"   # → Tôi yêu tiếng Việt
swift run vitek --vni "Tie6ng1 Vie65t"       # → Tiếng Việt

xcodegen generate --spec Apps/macOS/project.yml
xcodebuild -project Apps/macOS/viTek.xcodeproj -scheme viTek -configuration Debug \
  -derivedDataPath build/DerivedData.noindex build

scripts/install_dev.sh            # build Debug, cài vào ~/Library/Input Methods, dừng tiến trình đang chạy
# Lần đầu: đăng xuất/đăng nhập lại, rồi System Settings → Keyboard → Input Sources → + → Vietnamese → viTek
scripts/version.sh bump build     # 20261125.1.001 → 20261125.1.002, ghi VERSION và Version.xcconfig
```

Cài đặt: menu nguồn nhập trên thanh menu → "Cài đặt viTek…". Thay đổi có hiệu lực từ từ tiếp theo, không cần chuyển nguồn nhập.
Icon nguồn nhập là PDF vector dạng template (giống icon nguồn nhập của chính macOS), vẽ bằng `swift scripts/make_input_icon.swift Apps/macOS/viTek/InputIconTemplate.pdf`. Không dùng ảnh bitmap: macOS co giãn icon theo từng chỗ hiển thị, bitmap sẽ nhoè.
Logo ứng dụng (`CFBundleIconFile = AppIcon`), iOS AppIcon (`viTek.png`), linh vật Cú Lạc (`BrandMascot.png`) và nền DMG Retina (`dmg-background.tiff`) được tạo bằng `swift scripts/make_brand_assets.swift <logo-source> <mascot-source>`.
Danh sách từ tiếng Anh sinh lại bằng `swift run vitek-wordlist /usr/share/dict/web2 > /tmp/list && mv /tmp/list Sources/VitekEngine/EnglishWordList.swift` (ghi ra tệp tạm trước, vì công cụ cần chính tệp đó để build).

## 7. Cổng chất lượng

| Cổng | Tiêu chí |
|---|---|
| Test | `swift test -Xswiftc -warnings-as-errors` xanh trong CI; mỗi PR thêm hành vi phải thêm test (Swift Testing) |
| Concurrency | Swift 6, `SWIFT_STRICT_CONCURRENCY: complete`, không warning |
| Đầu ra | NFC dựng sẵn; property test 8.000 chuỗi ngẫu nhiên không crash, Backspace luôn về rỗng |
| Hiệu năng | < 50 µs/phím p99 (CPU thread time) qua `InputSession` đường `.character` thật, `automaticallyDetectsMethod: true`, có/không teencode; đo bằng `swift run -c release vitek-bench` (52.400 phím, `exit(1)` khi vượt ngưỡng, chạy trong CI) |
| Nguồn gốc | checklist trong [SOURCES.md](../SOURCES.md) + `ProvenanceAndReleaseTests` trong `RepositoryTests` kiểm các file bảng dữ liệu đều có mặt trong `SOURCES.md` |
| Phiên bản | `VERSION` đúng `YYYYMMDD.X.YYY` và khớp `Version.xcconfig` + `Casks/vitek.rb` (`RepositoryTests`) |

## 8. Phiên bản

Mọi bản phát hành được đánh số theo chuẩn **`YYYYMMDD.X.YYY`**:

| Phần | Ý nghĩa |
|---|---|
| `YYYYMMDD` | ngày phát hành (năm, tháng, ngày) |
| `X` | dòng phát hành chính (`1`, `2`, …) |
| `YYY` | số thứ tự build trong ngày/đợt, từ `001`, về `001` khi sang ngày mới hoặc tăng `X` |

Ví dụ: `20261125.1.001` → `20261125.1.002` (sửa lỗi cùng ngày) → `20261201.1.001` (bản mới) → `20261201.2.001` (dòng mới).

* Nguồn duy nhất là tệp `VERSION`; `Apps/macOS/Config/Version.xcconfig` giữ nguyên `YYYYMMDD.X.YYY`, còn `Apps/iOS/Config/Version.xcconfig` tự động bỏ số `0` đệm đầu (`20261125.1.1`) để tuân thủ App Store Connect. Đổi bằng `scripts/version.sh` (đồng bộ cả dòng `version` trong `Casks/vitek.rb`; phần `sha256` được `release.yml` cập nhật tự động khi phát hành DMG thật). `release.yml` từ chối publish khi tag git khác `VERSION` hoặc khi release đã tồn tại (cấm `--clobber`).
* Tag git là đúng chuỗi phiên bản `YYYYMMDD.X.YYY`, không tiền tố.

## 9. Chẩn đoán

`defaults write io.github.luongbinhf.inputmethod.viTek diagnostics -bool YES` bật nhật ký `~/Library/Logs/viTek/diagnostics.log`: ứng dụng nào kích hoạt viTek, có dùng marked text không, loại và độ dài lệnh gửi đi, vị trí con trỏ. Không ghi ký tự người dùng gõ. Tắt bằng `defaults delete io.github.luongbinhf.inputmethod.viTek diagnostics`.

Gợi ý cần ngữ cảnh: văn bản trước con trỏ khi ứng dụng đọc lại được, nếu không thì `typedContext`, những gì viTek đã gõ vào ô này kể từ lần con trỏ nhảy gần nhất. Vị trí con trỏ: `firstRect` ở con trỏ, rồi khung của ký tự ngay trước nó, chỉ nhận khung nằm trên màn hình. Chromium và Electron (nhận ra qua `chrome_crashpad_handler` trong framework, `AppCompatibility.isChromium`) chỉ báo vị trí khi có marked text; khi gõ trực tiếp, `firstRect` trả rác và khung dòng chỉ một chỗ bất kỳ (có thể trả về vị trí lúc mới bấm vào ô hoặc góc màn hình). Với các ứng dụng này viTek hỏi vị trí qua Trợ năng (`AccessibilityCaret`: bật `AXManualAccessibility`, đọc `AXSelectedTextMarkerRange` → `AXBoundsForTextMarkerRange`, hoặc `AXBoundsForRange` của ký tự trước con trỏ), chờ 0,12 giây sau phím cuối để cây trợ năng kịp cập nhật. Nếu ứng dụng trả `kAXErrorNoValue` khi hỏi ô đang nhập, viTek chờ thêm 0,12 giây rồi hỏi lại một lần. Phím mới hoặc việc rời ô nhập sẽ huỷ lượt hẹn cũ. Chưa có quyền Trợ năng thì không hiện thanh gợi ý trong Chromium/Electron (dùng đường IMK thông thường cho ứng dụng khác).

Điều đã biết về Chromium/Electron (Chrome, Slack, VS Code): mỗi cửa sổ giữ nguồn nhập riêng, nên phải chọn viTek **trong chính cửa sổ đó** (⌃ Space hoặc menu nguồn nhập); sau khi viTek khởi động lại, cửa sổ đó cần chọn lại viTek. Chữ đang soạn có lúc hiện chậm một nhịp khi độ dài không đổi (`viêt` → `việt`), chữ được chốt vẫn đúng.

## 10. Tệp gõ tắt

Nhập và xuất trong tab Gõ tắt của cửa sổ cài đặt (`ShortcutFile` trong `VitekSession`, có test riêng). Hỗ trợ định dạng gốc của viTek (`chữ tắt<TAB>cụm thay thế` hoặc dấu cách), định dạng dấu hai chấm (`chữ:thay bằng`) và CSV.

* Văn bản UTF-8, mỗi dòng một gõ tắt.
* Trong cụm thay thế, `\n`, `\r`, `\t`, `\\` là LF, CR, Tab và dấu `\`; CRLF xuất thành `\r\n` để giữ nguyên mẫu nhiều dòng.
* Dòng trống và dòng bắt đầu bằng `#` hoặc `;` bị bỏ qua; dòng thiếu một trong hai phần được báo lại theo số dòng.
* Nhập là gộp: chữ tắt đã có thì cập nhật cụm thay thế, chữ tắt mới thì thêm vào cuối danh sách.

## 11. Cập nhật và kết nối nguồn nhập

Bộ cài GUI và `scripts/install_dev.sh` dùng chung `Installation.update`: kiểm payload trước, chuyển sang nguồn ASCII nếu cần, yêu cầu tiến trình cũ dừng bình thường, chờ dừng thành công rồi thay bundle nguyên tử. Không force-kill bộ gõ hoặc `TextInputMenuAgent`, không xóa bundle đang chạy trước khi bản mới sẵn sàng. Công cụ cài dòng lệnh báo lỗi với exit code, không để lỗi Swift thoát lên thành crash.

Đăng ký/bật/chọn nguồn nhập phải kiểm OSStatus. Sau chọn, `InputMethodConnection` dùng nonce mới, phiên bản và đường dẫn bundle để kiểm server đang trả lời, có giới hạn thời gian và hủy được. Phản hồi đi qua distributed notifications; công cụ CLI phải phục vụ run loop để nhận chúng. Đây là xác nhận tiến trình server, không thay thế kiểm phím trong từng ứng dụng. Ô mật khẩu/ô hạn chế nguồn nhập và client bên thứ ba giữ kết nối cũ vẫn cần kiểm riêng; không tuyên bố đã sửa mọi nguyên nhân viTek bị xám.
