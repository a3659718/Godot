# Tunnel Breach 2.5D

一款在**高速行駛的列車車廂內**進行的 2.5D 俯視角戰術射擊遊戲。
列車每 15 秒進出隧道一次：白天看得清楚，進了隧道整節車廂一片漆黑，只剩你槍管上的手電筒照出座椅與敵人的即時陰影。

以 **Godot 4.3** 製作，主要目標平台是 **Android（觸控雙搖桿）**，同時提供可直接在瀏覽器遊玩的**網頁版**。

### ▶ 立即遊玩：**https://a3659718.github.io/Godot/**

| 白天（Daylight） | 隧道內（Inside Tunnel） |
|---|---|
| ![Daylight](docs/screenshot-daylight.jpg) | ![Tunnel](docs/screenshot-tunnel.jpg) |

---

## 目錄

1. [快速開始](#1-快速開始)
2. [操作方式](#2-操作方式)
3. [遊戲玩法與技巧](#3-遊戲玩法與技巧)
4. [平台支援（含 MacBook Apple Silicon）](#4-平台支援含-macbook-apple-silicon)
5. [專案結構](#5-專案結構)
6. [系統設計說明](#6-系統設計說明)
7. [調整遊戲參數](#7-調整遊戲參數)
8. [建置與發佈](#8-建置與發佈)
9. [效能設計（Android 60fps）](#9-效能設計android-60fps)
10. [疑難排解 FAQ](#10-疑難排解-faq)
11. [已知限制與後續方向](#11-已知限制與後續方向)

---

## 1. 快速開始

### 方式 A：直接在瀏覽器玩（最簡單）

打開 **https://a3659718.github.io/Godot/** 即可。手機、平板、Windows、Mac 都可以。
第一次載入約 35 MB，需要幾秒鐘；之後瀏覽器會快取。

### 方式 B：用 Godot 編輯器開啟原始碼（要修改遊戲時）

1. 下載 **Godot 4.3 或更新版本**（標準版，不是 .NET 版）：https://godotengine.org/download
   - Windows：解壓後直接執行 `Godot_v4.x-stable_win64.exe`
   - macOS：下載 `.zip`，把 `Godot.app` 拖到「應用程式」（原生支援 Apple Silicon）
2. 取得專案：
   ```bash
   git clone https://github.com/a3659718/Godot.git
   ```
   或在 GitHub 頁面按 **Code → Download ZIP** 後解壓。
3. 開啟 Godot → **Import（匯入）** → 選擇資料夾內的 `project.godot` → **Import & Edit**。
   第一次開啟會花幾秒建立 `.godot/` 快取資料夾（不會上傳到 Git）。
4. 按 **F5**（Mac：**⌘B**）或右上角 ▶ 執行遊戲。

### 方式 C：安裝到 Android 手機

請見 [8.2 Android](#82-android-apk)。

---

## 2. 操作方式

遊戲採用**雙搖桿射擊（Twin-Stick）**：左手移動、右手瞄準＋射擊。

| 動作 | 手機 / 平板（觸控） | 電腦（滑鼠 / 觸控板） | 電腦（鍵盤） |
|---|---|---|---|
| 移動 | 在**螢幕左半邊**任意處按住拖曳 | 在左半邊按住滑鼠拖曳 | `W` `A` `S` `D` |
| 瞄準 | 在**螢幕右半邊**按住拖曳 | 在右半邊按住滑鼠拖曳 | 方向鍵 `↑` `↓` `←` `→` |
| 開火 | 右搖桿推超過**紅色圓圈（75%）**自動連射 | 同左（拖過紅圈） | 按住方向鍵即自動開火 |

- 搖桿是**浮動式**：手指按在哪裡，搖桿就出現在哪裡，放開後回到原位。
- 右搖桿輕推（未過紅圈）＝**只轉向不開槍**，可以先瞄好再開火。
- 沒有瞄準時，角色會自動面向移動方向。
- 手機上開火與受傷會**震動回饋**（Android 原生版與 Android Chrome 網頁版支援；iPhone Safari 不支援震動）。
- 滑鼠一次只能拖一個搖桿，所以電腦上建議**鍵盤移動＋鍵盤瞄準**一起用。

---

## 3. 遊戲玩法與技巧

### 目標
消滅車廂內所有敵人（右上角 `HOSTILES` 歸零）即顯示 **CAR CLEARED**，3 秒後重新開始。
你的血量（左上角血條）歸零則顯示 **YOU'RE DOWN**，3 秒後重來。

| 數值 | 你 | 敵人 |
|---|---|---|
| 血量 | 100 | 75 |
| 子彈傷害 | 25（3 發擊倒一名敵人） | 10（10 發擊倒你） |
| 射速 | 每秒 8 發 | 每次 3 連發 |

### 白天 / 隧道循環
- 畫面上方顯示 `DAYLIGHT 15s` 或 `IN TUNNEL 15s` 倒數。
- 剩 3 秒時出現紅字警告 `ENTERING TUNNEL IN 3` / `EXITING TUNNEL IN 3`。
- **進入隧道**：燈光在約 1 秒內轉暗，窗外出現一閃一閃的橘色隧道燈，你的**手電筒自動開啟**。
- **離開隧道**：恢復日光，手電筒關閉。

### 黑暗中的偵測規則（核心戰術）
- 白天敵人可在 **16 公尺**外發現你。
- 隧道內敵人只能看到 **3.5 公尺**內。**但是**：
  - 被你的**手電筒照到**的敵人，會立刻看到你（光源暴露位置）。
  - 你**開槍後 0.6 秒內**，槍口火光會暴露你的位置。
  - 在黑暗中敵人射擊會**更不準**（除非你照到他或剛開過槍）。
- 👉 **技巧**：隧道裡先別亂開槍，摸黑靠近再開火；手電筒掃到誰，誰就會發現你。

### 掩體規則
- 座椅高 **1.0 m**，子彈在**胸口高度 1.3 m** 平飛，所以座椅**不會擋子彈**。
- 敵人**蹲在座椅後面**（身高縮成 0.9 m）時低於彈道，**打不到**。
- 敵人要射擊時必須**站起來探頭**，這時就能打中。
- 👉 **技巧**：
  1. **等它探頭**：看到敵人站起來瞄準（約 0.45 秒）時立刻開火。
  2. **繞側面（Flank）**：當座椅不再擋在你和敵人之間，掩體就失效，敵人會起身換位置，這時最好打。
- 車廂中央有一道**自動滑門**，關閉時會擋住子彈與視線，靠近才會打開，適合當作突破口。

### 敵人行為
- **巡邏（PATROL）**：在原地附近前後走動，只看得到前方 140° 範圍。
- **找掩體（TAKE_COVER）**：發現你或被打中後，跑到最近、且有座椅擋著你的位置蹲下 1～2 秒。
- **瞄準射擊（AIM_AND_FIRE）**：站起來瞄準 0.45 秒，3 連發，再蹲回去。
- 發現你的敵人會**呼叫 9 公尺內的隊友**一起進入戰鬥。
- 超過幾秒看不到你，會回到巡邏狀態（在最後看到你的位置附近）。

---

## 4. 平台支援（含 MacBook Apple Silicon）

| 平台 | 狀態 | 說明 |
|---|---|---|
| **網頁（電腦）** | ✅ 已上線 | 已在 Chromium（Chrome/Edge）實測；Firefox、Safari 15+ 支援 WebGL 2，應可運作 |
| **網頁（手機）** | 🟡 已上線、未實測 | Android Chrome、iPhone Safari；Godot 網頁版支援觸控，雙搖桿應可使用 |
| **MacBook（M1/M2/M3/M4，ARM64）** | 🟡 網頁版應可玩；原生版可匯出 | 尚未在實機測試，見下方說明 |
| **Android 原生 APK** | 🔧 可匯出 | 主要目標平台，見 [8.2](#82-android-apk) |
| **Windows 原生** | 🔧 可匯出 | 需安裝 Windows 匯出模板 |
| **iOS 原生** | 🔧 可匯出 | 需要 Mac + Xcode + Apple 開發者帳號 |
| **Linux** | 🔧 可匯出 | 需安裝 Linux 匯出模板 |

✅ = 已實測可用 　🟡 = 引擎支援且已上線，但尚未在該裝置實測 　🔧 = 引擎支援、需要自己匯出

### MacBook（Apple Silicon / ARM64）相容性

**引擎與網頁版都支援 Apple Silicon**（目前尚未在實體 Mac 上測試過，若遇到問題請回報）。有三種用法：

1. **網頁版（零安裝，推薦）**
   直接用 Safari 或 Chrome 打開 https://a3659718.github.io/Godot/ 。
   網頁版使用單執行緒 WebGL 2 版本，Apple Silicon 上的 Safari 15 以上與 Chrome 都支援。
   操作：觸控板按住拖曳搖桿，或用鍵盤 `WASD` ＋ 方向鍵。

2. **用 Godot 編輯器直接執行**
   Godot 官方 macOS 版是 **Universal（同時包含 ARM64 與 x86_64）**，在 M 系列晶片上原生執行。
   匯入 `project.godot` 後按 **⌘B** 即可遊玩。
   本專案的 Mobile 渲染器在 Mac 上透過 Godot 內建的 **MoltenVK（Vulkan → Metal）** 執行，不需額外安裝。

3. **匯出成 Mac 原生 App（.app）**
   Godot 4.3 的 macOS 匯出模板是 **Universal Binary**，一個 .app 同時支援 Apple Silicon 與 Intel Mac。
   步驟與簽章注意事項見 [8.3 macOS](#83-macos-原生-app)。

> 注意：Mac 沒有震動馬達，所以震動回饋在 Mac 上不會有作用（不影響遊戲）。

---

## 5. 專案結構

```
TunnelBreach25D/
├── project.godot            專案設定（Mobile 渲染器、橫向、觸控模擬、物理層命名）
├── export_presets.cfg       匯出設定（目前有 "Web"）
├── scenes/
│   ├── Main.tscn            主場景：燈光、車廂、玩家、敵人、攝影機、HUD
│   ├── Player.tscn          玩家（膠囊體＋槍＋手電筒）
│   └── Enemy.tscn           敵人（膠囊體＋槍＋視線射線）
├── scripts/
│   ├── Player.gd            玩家移動、瞄準、射擊、受傷、震動、手電筒
│   ├── VirtualJoystick.gd   浮動式多點觸控虛擬搖桿
│   ├── TunnelCycleManager.gd 白天／隧道循環、燈光漸變、倒數警告
│   ├── EnemyAI.gd           敵人有限狀態機（巡邏／掩體／瞄準射擊）
│   ├── BulletPool.gd        子彈與槍口火光物件池（零執行期配置）
│   ├── TrainCarBuilder.gd   程式化生成車廂（牆、座椅、窗戶、掩體點、隔間門）
│   ├── SlidingDoor.gd       自動滑門
│   ├── CameraRig.gd         2.5D 攝影機（沿 Z 軸跟隨、列車搖晃、受傷震動）
│   └── HUD.gd               介面：倒數、警告、血條、敵人數、勝敗與重開
├── tools/
│   ├── deploy_web.ps1       一鍵匯出網頁版並發佈到 GitHub Pages（Windows）
│   └── deploy_web.sh        同上（macOS / Linux）
├── docs/                    README 用截圖
└── build/                   匯出輸出（不進版控；.gdignore 防止 Godot 匯入）
```

GitHub 分支：
- **`main`**：原始碼（你修改的地方）。
- **`gh-pages`**：網頁版建置檔（GitHub Pages 從這裡發佈，由部署腳本自動更新，不需手動編輯）。

### 場景樹

```
Main (Node3D)
├── WorldEnvironment                            背景色＋環境光（隧道時漸暗）
├── Sun (DirectionalLight3D)                    不投射陰影（只有手電筒投陰影）
├── TunnelCycleManager (Node)  [tunnel_cycle]
├── TrainCar (Node3D)                           執行時自動生成以下節點
│   ├── CarBody (StaticBody3D, World 層)         地板／牆／座椅碰撞
│   ├── CoverPoints → Marker3D ×N [cover_point] 每排座椅前後各一個
│   ├── SeatBacks / SeatCushions (MultiMeshInstance3D)
│   └── SlidingDoor_0 (AnimatableBody3D + Area3D)
├── BulletPool (Node3D)  [bullet_pool]
├── Player (CharacterBody3D, Player 層) [player]
│   └── AimPivot → Gun → Muzzle → Flashlight (SpotLight3D, 投射陰影)
├── Enemies → Enemy1..5 (CharacterBody3D, Enemy 層) [enemies]
│   └── SightRay (RayCast3D)
├── CameraRig [camera_rig] → Camera3D
└── HUD (CanvasLayer)
    ├── MoveStick [move_stick] / AimStick [aim_stick]   VirtualJoystick.gd
    └── HealthBar / PhaseLabel / WarningLabel / EnemyLabel / CenterLabel
```

`[名稱]` 是 Group。節點之間透過 Group 互相尋找，所以新增或搬移節點時不需要重新設定 NodePath。

---

## 6. 系統設計說明

### 物理層

| 層 | 位元值 | 用途 |
|---|---|---|
| 1 World | 1 | 車廂、座椅、門 |
| 2 Player | 2 | 玩家 |
| 3 Enemy | 4 | 敵人 |

### 子彈（BulletPool）
- 子彈**不是物理物件**，而是單純的 `MeshInstance3D` 曳光彈，啟動時一次建立 128 顆重複使用。
- 每個物理幀用**一次射線檢測**從上一個位置掃到下一個位置，所以高速子彈不會穿牆。
- 依陣營使用不同碰撞遮罩：玩家子彈只打 World＋Enemy，敵人子彈只打 World＋Player，**不會誤傷隊友**。
- 被打中的物件只要有 `take_damage(amount, hit_direction)` 方法就會受傷——要做可破壞物件，加這個方法即可。

### 敵人有限狀態機

```
PATROL ──(看到玩家／被打／隊友呼叫)──► TAKE_COVER
TAKE_COVER：跑到掩體 → 蹲下 1.0–2.2 秒 → 掩體仍有效？──► AIM_AND_FIRE
                                         └ 被繞側 ──► 找新掩體
AIM_AND_FIRE：站起 → 瞄準 0.45 秒 → 3 連發 → 回到 TAKE_COVER
                                         └ 附近沒有掩體 → 在原地繼續射擊
任何狀態：太久看不到玩家 ──► PATROL（在最後看到的位置附近巡邏）
```

- 掩體是否有效：從掩體點往你的位置、在 0.5 m 高度打一條射線，若 2 m 內碰到座椅就算有效。
- 偵測距離 = `lerp(16 m, 3.5 m, 黑暗程度)`；被手電筒照到或你剛開槍時恢復 16 m。
- 視線檢查用 `SightRay`（RayCast3D），平常停用，只在需要時強制更新一次。

---

## 7. 調整遊戲參數

所有參數都是 `@export` 變數。在 Godot 編輯器中**選取節點 → 右側 Inspector** 直接修改，不需要改程式碼。

| 節點（腳本） | 參數 | 預設值 | 說明 |
|---|---|---|---|
| Player | `move_speed` | 5.5 | 移動速度（m/s） |
| Player | `max_health` | 100 | 玩家血量 |
| Player | `fire_rate` | 8 | 每秒射擊次數 |
| Player | `bullet_damage` | 25 | 玩家子彈傷害 |
| Player | `spread_degrees` | 2.5 | 子彈散布角度 |
| Player | `haptics_enabled` | true | 是否震動 |
| Player | `flashlight_energy` | 8 | 手電筒亮度 |
| Player | `flashlight_always_on` | false | 白天是否也開手電筒（會多一個陰影運算） |
| Enemy | `max_health` | 75 | 敵人血量 |
| Enemy | `day_detection_range` | 16 | 白天偵測距離 |
| Enemy | `dark_detection_range` | 3.5 | 隧道內偵測距離 |
| Enemy | `bullet_damage` | 10 | 敵人子彈傷害（**降低可讓遊戲變簡單**） |
| Enemy | `aim_time` | 0.45 | 探頭後多久開火（**調高＝更好反擊**） |
| Enemy | `spread_degrees` | 5 | 敵人射擊散布 |
| TunnelCycleManager | `daylight_duration` / `tunnel_duration` | 15 / 15 | 白天／隧道秒數 |
| TunnelCycleManager | `warning_seconds` | 3 | 提前幾秒警告 |
| TrainCar | `car_length` / `car_width` | 40 / 5 | 車廂長寬（m） |
| TrainCar | `seat_row_spacing` | 3.2 | 座椅排距 |
| TrainCar | `partition_z_positions` | [0] | 隔間滑門位置，可加多個 |
| MoveStick / AimStick | `fire_threshold` | 0.75 | 開火門檻（75%） |
| MoveStick / AimStick | `base_radius` | 110 | 搖桿大小（像素） |
| HUD | `restart_delay` | 3 | 勝敗後幾秒重開 |

### 新增敵人
1. 開啟 `scenes/Main.tscn`。
2. 在場景樹選取 `Enemies` 節點 → 按 🔗（Instantiate Child Scene）→ 選 `scenes/Enemy.tscn`。
3. 把新敵人放在**走道上**（X 約 -0.5～0.5，Z 在 -18～18 之間），避免卡進座椅。
4. 不需要其他設定——HUD 會自動計算敵人數量。

---

## 8. 建置與發佈

### 8.1 網頁版（GitHub Pages）

**事前準備（只需做一次）**：在 Godot 編輯器 → **Editor → Manage Export Templates → Download and Install**，
下載與你 Godot 版本相同的匯出模板。

**一鍵更新網上版本**（會自動匯出 → 推送到 `gh-pages` 分支，約 1 分鐘後網站更新）：

Windows（PowerShell，在專案資料夾內執行）：
```powershell
.\tools\deploy_web.ps1 -Godot "C:\路徑\Godot_v4.3-stable_win64_console.exe"
```

macOS / Linux：
```bash
GODOT=/Applications/Godot.app/Contents/MacOS/Godot ./tools/deploy_web.sh
```

- 只想在本機測試、不要上傳：Windows 加 `-NoPush`，Mac 前面加 `NO_PUSH=1`。
- 也可以設定環境變數 `GODOT` 指向 Godot 執行檔，以後就不用每次指定路徑。
- Windows 請使用 **`_console.exe`** 版本，才看得到匯出訊息。

**手動匯出**：Godot 編輯器 → **Project → Export → Web → Export Project** → 輸出到 `build/web/index.html`。
本機測試要用網頁伺服器（直接雙擊 html 無法執行）：
```bash
python -m http.server 8060 --directory build/web
# 然後打開 http://localhost:8060
```

**技術說明**
- 網頁版使用 **Compatibility（WebGL 2）** 渲染器（`rendering_method.web = gl_compatibility`），Android 仍用 Mobile 渲染器。
- 匯出設定為**單執行緒**（`thread_support = false`），因為 GitHub Pages 無法送出多執行緒版本需要的 COOP/COEP 標頭。

### 8.2 Android APK

1. 安裝 **Android Studio**（取得 Android SDK）與 **JDK 17**。
2. Godot → **Editor → Editor Settings → Export → Android**：設定 `Java SDK Path` 與 `Android SDK Path`。
3. 安裝匯出模板（同 8.1）。
4. **Project → Export → Add… → Android**，設定：
   - **Permissions** → 勾選 **`Vibrate`**（沒勾的話震動不會作用）
   - Screen Orientation 已在專案設定為橫向（Sensor Landscape）
   - 測試用可直接使用 Godot 自動產生的 debug keystore
5. 手機開啟「開發人員選項 → USB 偵錯」並接上電腦，按 Godot 右上角的 **Android 圖示**即可一鍵安裝執行；
   或按 **Export Project** 產生 `.apk` 傳到手機安裝。
6. 上架 Google Play 需改匯出 `.aab` 並使用自己的 release keystore 簽章。

### 8.3 macOS 原生 App

1. 安裝匯出模板（同 8.1）。
2. **Project → Export → Add… → macOS**：
   - `Binary Format`：`Universal`（同時支援 Apple Silicon 與 Intel）
   - `Bundle Identifier`：例如 `com.yourname.tunnelbreach`（必填）
   - `Codesign`：自己用選 **Built-in (ad-hoc only)**
3. 匯出成 `.zip`（Windows 也能匯出 macOS 版本），在 Mac 上解壓。
4. 第一次開啟時 macOS 可能顯示「無法驗證開發者」或「已損毀」，這是因為沒有 Apple 公證：
   - 方法一：**系統設定 → 隱私權與安全性 → 仍要打開**
   - 方法二：終端機執行 `xattr -cr "Tunnel Breach 2.5D.app"` 後再開啟
5. 要公開發佈給其他人，需加入 **Apple Developer Program**（年費 US$99）做 Developer ID 簽章與公證（Notarization）。

---

## 9. 效能設計（Android 60fps）

- **只有一盞燈投射陰影**（手電筒），而且白天會完全關閉，省下陰影運算；太陽不投陰影。
- **零執行期配置**：子彈、火光、閃光燈在啟動時一次建立並重複使用，避免 GC 卡頓。
- 所有子彈在**同一個迴圈**中移動，不是每顆子彈一個腳本。
- 座椅用 **MultiMesh**（2 個 draw call）、共用 BoxMesh 資源、整節車廂只有一個 StaticBody3D；**不使用 CSG**（CSG 執行期很耗 CPU）。
- 敵人感知每 0.15 秒才檢查一次，且每個敵人錯開時間；RayCast3D 只在需要時更新。
- HUD 文字只在數值改變時才更新，不會每幀產生字串。
- 低多邊形材質、無貼圖、關閉 MSAA。

---

## 10. 疑難排解 FAQ

**Q：網頁打開一直是黑畫面或卡在載入？**
請確認瀏覽器支援 WebGL 2（可到 https://get.webgl.org/webgl2/ 測試），並更新瀏覽器。
Safari 需 15 以上。公司電腦若停用硬體加速也可能無法顯示。

**Q：網頁版的遊戲時間好像停住了？**
瀏覽器在分頁隱藏或視窗最小化時會暫停網頁動畫，切回分頁就會繼續。

**Q：電腦上搖桿沒反應？**
需在螢幕**左半邊／右半邊按住並拖曳**，單純點擊不會移動。也可以直接用鍵盤。

**Q：手機沒有震動？**
Android 原生版需在匯出設定勾選 `Vibrate` 權限；網頁版僅 Android Chrome 支援震動，iPhone 不支援。

**Q：修改程式後網頁版沒更新？**
網頁版需要重新匯出並推送到 `gh-pages`（執行 `tools/deploy_web` 腳本），GitHub Pages 約需 1 分鐘更新，必要時重新整理（Ctrl+F5 / ⌘⇧R）。

**Q：Godot 匯出時說找不到模板？**
匯出模板版本必須與 Godot 編輯器版本完全一致（例如 4.3.stable）。請從 **Editor → Manage Export Templates** 下載。

**Q：Mac 打開 .app 顯示已損毀？**
見 [8.3](#83-macos-原生-app) 第 4 步。

---

## 11. 已知限制與後續方向

- 美術為**低多邊形佔位圖形**（膠囊體、方塊），尚無角色模型、貼圖、動畫。
- **沒有音效與音樂**。
- 敵人**沒有導航網格**：車廂是直線走道所以直接移動即可；若改成複雜地形，建議加 `NavigationAgent3D`。
- 尚無暫停選單、主選單、難度選擇、關卡進度。
- 目前只有一節車廂；`TrainCarBuilder` 可調參數，未來可串接多節車廂。
