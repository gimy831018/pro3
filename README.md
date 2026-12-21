# BudsControl（簡化版）

自己寫的簡化版 iOS App，用來在 iPhone 上控制 Samsung Galaxy Buds3 Pro。
SwiftUI + CoreBluetooth，繁體中文介面，支援 iOS 16 以上。

> **未經實機驗證**：本專案尚未在真實 Galaxy Buds3 Pro + iPhone 上測試過。
> 協定 frame 與 CRC 已用已知範例驗證（見下方），但藍牙連接、寫入通道與各設定
> 是否被耳機接受，都需要你實機確認。

## 功能

- 掃描/連接耳機：優先找系統已連接裝置，也會掃描含 Samsung data channel
  service 的裝置；裝置列表可手動選擇，會記住上次選的裝置並自動重連。
- 連接狀態顯示；左右耳/充電盒電量（讀得到才顯示，讀不到顯示「讀不到」）。
- 降噪四模式：關閉 / 降噪（ANC）/ 環境音 / Adaptive。
- ANC 強度、環境音量滑桿（0–4，鬆手時送出）。
- EQ preset 選擇（Preset 1–6；實際音效名稱需實機逐一確認，本 App 不捏造名稱）。
- 語音偵測、遊戲模式開關。
- 尋找耳機開始/停止（耳機會發出提示音，先確認耳機不在耳內）。
- 設定值以 `@AppStorage` 保存「上次送出」的值。

## 重要限制（先看這段）

1. **iOS 無法讀回耳機目前狀態**：耳機的降噪模式等狀態只透過傳統藍牙
   RFCOMM 回報，iOS 不開放第三方 App 存取。因此本 App 只能送出設定，
   畫面顯示的是上次從本 App 送出的值；若你用耳機捏合手勢或其他裝置改過
   設定，顯示值可能與耳機實際狀態不同。UI 內也有明說。
2. **Write characteristic 以 UUID 前綴比對**：Samsung data channel service
   UUID 為 `A7A473E9-19C6-491B-AEA6-7EA92B8F043A`；寫入通道只確認
   characteristic UUID 以 `A7A48311` 開頭且支援 writeWithoutResponse/write，
   不寫死猜測的完整 UUID。若你的韌體通道不同，App 會顯示找不到設定通道。
3. **電量分辨靠 descriptor**：Battery Service `180F` / characteristic `2A19`，
   以 descriptor `2904` 的 unit 區分左耳 `0x010D`、右耳 `0x010E`、
   充電盒 `0x0110`。descriptor 讀不到時，電量會以「未知」列出，不猜左右耳。
4. **第一次使用**：請先在 iPhone「設定 → 藍牙」完成耳機配對，再打開本 App
   連接。掃描不到時，確認耳機在充電盒外或打開盒蓋讓它處於可連接狀態。

## 協定摘要

Frame：`FD | size(2B LE) | id | payload | CRC16(LE) | DD`

- `size & 0x3FF = 1 + payload.count + 2`
- CRC-16/XMODEM（poly `0x1021`、init `0`），計算範圍為 `id + payload`
- 已知範例 ANC 開啟：`FD 04 00 78 01 D1 91 DD`，本專案 CRC 實作可重現此範例
  （`Tests/main.swift` 有檢查，CI 也會跑）

設定訊息：

| ID | 功能 | Payload |
| --- | --- | --- |
| `0x78` | 降噪模式 | 0 關閉、1 ANC、2 環境音、3 Adaptive |
| `0x83` | ANC 強度 | 0–4 |
| `0x84` | 環境音量 | 0–4 |
| `0x86` | EQ preset | 0–5 |
| `0x7A` | 語音偵測 | 0/1 |
| `0x85` | 遊戲模式 | 0/1 |
| `0xA0` / `0xA1` | 尋找耳機開始/停止 | 無 |

## 安裝方式

### 方法 A：Mac + Xcode（最直接）

需要 Mac 與 Xcode，並安裝 [XcodeGen](https://github.com/yonaskolb/XcodeGen)
（`brew install xcodegen`）：

```sh
xcodegen generate
open BudsControl.xcodeproj
```

在 Xcode 選你的 iPhone、設定自己的 Team 簽名後 Run 即可。
Bundle ID 預設 `com.example.BudsControl`，可在 `project.yml` 改成自己的。

### 方法 B：GitHub Actions 產 unsigned IPA + Windows Sideloadly 側載

沒有 Mac 時可用這條路：

1. 把本專案推到自己的 GitHub repo。
2. 到 repo 的 Actions 頁面手動執行 **Build unsigned IPA**
   （workflow 檔案在 `.github/workflows/build.yml`，push 到 `main` 也會觸發）。
3. 下載產出的 artifact，解壓得到 `BudsControl-unsigned.ipa`。
4. 在 Windows 安裝 [Sideloadly](https://sideloadly.io/)，iPhone 用 USB 連接電腦，
   把 IPA 拖進 Sideloadly，用你的 Apple ID 簽名安裝。
5. iPhone 上若提示未信任開發者，到「設定 → 一般 → VPN 與裝置管理」信任你的 Apple ID。

注意：免費 Apple ID 簽名的 App 約 **7 天**到期，需要重新用 Sideloadly 簽名安裝
（設定值通常會保留，但不保證）。付費 Apple Developer 帳號則為一年。

## 專案結構

```text
BudsControl/
  BudsControlApp.swift   App 入口
  ContentView.swift      繁中 SwiftUI 介面
  BudsManager.swift      CoreBluetooth 掃描/連接/電量/送指令
  Protocol.swift         Frame 編碼、CRC、設定訊息
  Info.plist             藍牙權限說明、背景藍牙模式（bluetooth-central）
Tests/main.swift         協定獨立檢查（swiftc 可直接編譯執行）
project.yml              XcodeGen 專案定義（iOS 16+）
.github/workflows/build.yml  GitHub Actions 產 unsigned IPA
```

協定檢查（Mac 或任何有 Swift 的環境）：

```sh
swiftc BudsControl/Protocol.swift Tests/main.swift -o /tmp/buds-protocol-tests
/tmp/buds-protocol-tests
```

## 未驗證事項清單

- 未在實機（Galaxy Buds3 Pro + iPhone）驗證連接與指令效果。
- Write characteristic 完整 UUID 未確認，僅以前綴 `A7A48311` 比對。
- EQ Preset 1–6 的實際名稱與效果未確認。
- 電量 descriptor 在你的韌體上是否可讀、unit 是否如上表，未確認；
  讀不到時會顯示未知，不影響送出設定。
- 掃描以 Samsung service UUID 過濾；若耳機廣播不含該 service，
  可能掃不到（此時先在系統藍牙配對並保持連線，App 會從已連接裝置找到它）。
