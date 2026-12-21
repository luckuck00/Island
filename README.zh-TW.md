# Island

[English](README.md) · **繁體中文**

Island 在 Mac 瀏海兩側顯示 CPU 與記憶體用量。滑鼠移到瀏海，或按 **⌃ ⇧ Space** 展開面板，就能切換音訊輸出、控制音樂、查看行程或開始倒數。

**v1.3.9** · Apple 晶片（arm64）· 最低建置目標 macOS 12 · Rust + Swift/AppKit · [MIT 授權](LICENSE)

<p align="center"><img src="docs/images/compact.png" width="309" alt="兔子和小貓分別站在 CPU 與記憶體指示環旁"></p>

| 主面板 | 計時器 | 行事曆 |
| --- | --- | --- |
| ![系統用量與音訊控制](docs/images/panel.png) | ![一小時倒數](docs/images/timer.png) | ![行事曆月覽](docs/images/calendar.png) |

目前 App 介面使用繁體中文。中英文說明涵蓋相同功能。

## 安裝與啟動

**下載編譯版** — [下載 Apple 晶片版 ZIP](https://github.com/luckuck00/Island/releases/download/v1.3.9/Island-1.3.9-AppleSilicon-Test.zip)，解壓縮後，將 `Island.app` 拖進「應用程式」。此版本採用 ad hoc 本機簽章，尚未經 Apple 公證。若 macOS 阻擋開啟，請先確認檔案來源可信，再依照 [Apple 官方說明](https://support.apple.com/zh-tw/102445) 操作。

**自行編譯** — 在配備 Apple 晶片的 Mac 上安裝 Xcode 和 [rustup](https://rustup.rs/)，確認開發工具指向 Xcode，再於專案根目錄執行下列指令。

```sh
rustup toolchain install stable
bash build.sh
open build/Island.app
```

首次建置可能需要下載相依套件。腳本會執行 Rust 測試、將 Rust 函式庫與 Swift 介面連結，最後為 App 簽章並驗證。

## 日常操作

點一下螢幕頂端中央即可展開面板。若是滑鼠移入後自動展開，點一下面板頂端即可保持開啟。按 **Esc** 返回上一頁或收合，點齒輪進入設定。

- **系統監控** — 查看最近 60 筆 CPU 與記憶體取樣、網路流量、磁碟空間，以及 CPU 或常駐記憶體用量最高的三個程序。單一程序的 CPU 用量達 100% 代表占滿一個核心。
- **音訊輸出** — 點 AirPods 那一列的輸出圖示選擇裝置，或按 **⌃ ⇧ A** 直接切換到可用的 AirPods。電量顯示取決於 macOS 提供的資料。
- **音樂控制** — 可選 Apple Music、Spotify 桌面版，或 Chrome、Safari 中的 YouTube、YouTube Music、KKBOX 與 Spotify 網頁版。也可使用系統播放控制。
- **剪貼簿與計算機** — 用 **↑**、**↓** 和 **Return** 選取最近五筆不重複的文字，或從工具列開啟計算機。
- **計時器** — 四組時間可自訂，預設為 1、5、10 分鐘和 1 小時，或自行輸入時、分、秒。提示音和提示視窗可分別開關。倒數無法喚醒睡眠中的 Mac，結束 Island 後計時會停止。
- **行事曆** — 瀏覽月份不需要授權，選取日期可查看當天行程。每週可從週日或週一開始。
- **桌面寵物** — 可從三隻內建角色中挑選，或匯入 32 MB 以內的 PNG、JPEG、靜態 WebP。瀏海左右可各放一隻，滑鼠移入時會揮手，收藏可用資料夾分類。macOS 14 以上可選用本機去背。

## 本機時間與倒數

打開計時器，右上角會以 24 小時制顯示 Mac 的本機時間，每秒更新一次。中央大字是倒數時間。

![收合時的本機時間，顯示時、分、秒](docs/images/local-clock.png)

若希望收合後也能看到時間，點齒輪 → **計時器 → 收合時顯示本機時間**。此選項預設關閉。倒數開始後，左側可以暫停或繼續，右側顯示剩餘時間，底部細線顯示進度。倒數結束或重設後，時鐘會自動回來。

## 全域快捷鍵

| 快捷鍵 | 功能 |
| --- | --- |
| ⌃ ⇧ Space | 展開或收合 Island |
| ⌃ ⇧ V | 剪貼簿歷史紀錄 |
| ⌃ ⇧ C | 開啟計算機 |
| ⌃ ⇧ M | 選擇音樂來源 |
| ⌃ ⇧ A | 切換至 AirPods |

到「**設定 → 快捷鍵**」可調整全部 13 項操作。系統監控、計時器、行事曆、設定、藍牙設定、上一首、播放／暫停與下一首預設未指定快捷鍵。錄製時至少搭配 Control、Option 或 Command 其中一鍵，可再加 Shift。按 **Delete** 清除，按 **Esc** 取消。

## 權限與隱私

- 控制網頁播放器可能需要 macOS「自動化」權限，以及瀏覽器開發人員選單中的「允許 Apple 事件的 JavaScript」。只需在想控制的瀏覽器開啟。
- Island 只讀取行事曆事件，不會修改。macOS 14 以上的 EventKit 需要「完整取用權」才能讀取行程。
- 剪貼簿歷史只保留在記憶體，清除紀錄或結束 App 後即消失。圖片和標記為機密的項目會略過，未標記的密碼仍可能出現在紀錄中。
- 貼上 [Petdex](https://petdex.dev/) 角色網址會連線取得預覽。匯入的角色存放在 `~/Library/Application Support/Island/Pets/`。公開版未附第三方 Petdex 圖像，分享匯入的素材前請確認作者授權。

## 開發與測試

[src/](src/) 包含 Rust 系統監控、快捷鍵與媒體邏輯。[ui/](ui/) 負責 AppKit 介面和 macOS 整合。[ui/bridge.h](ui/bridge.h) 宣告 Swift 與 Rust 之間的 C ABI。[scripts/player.js](scripts/player.js) 負責網頁播放器控制。

```sh
cargo +stable test --locked
build/Island.app/Contents/MacOS/Island --time-test
build/Island.app/Contents/MacOS/Island --pets-test
```

後兩項測試需先建置 App，執行後會在目前目錄產生 PNG 預覽圖。分享前請檢查圖片有無私人資訊。回報問題時，請附上 macOS 版本、Island 版本與重現步驟。

## 授權

Island 採用 [MIT 授權](LICENSE)。相依套件的授權條款請參閱[第三方授權聲明](THIRD_PARTY_NOTICES.txt)及 [Rust 標準函式庫授權](RUST-LIBRARY.html)。
