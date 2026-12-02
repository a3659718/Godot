# Tunnel Breach 2.5D

在**高速行駛的列車**中進行的 2.5D 俯視角戰術射擊遊戲。列車每 15 秒進出隧道一次：白天看得清楚，進了隧道整節車廂一片漆黑，只剩槍上的手電筒照出座椅、貨箱與敵人的即時陰影。

以 **Godot 4.3** 製作。支援**單人戰役**、**本機同螢幕對戰**、**線上對戰**，可在**瀏覽器、Android、Windows、Mac** 遊玩。

### ▶ 立即遊玩：**[https://a3659718.github.io/Godot/](https://a3659718.github.io/Godot/)**

| 主選單 | 貨運車廂（白天） |
|---|---|
| ![menu](docs/menu.png) | ![freight](docs/freight.png) |
| **餐車（隧道內，手電筒即時陰影）** | **本機對戰（觸控版面）** |
| ![tunnel](docs/tunnel.png) | ![versus](docs/versus.png) |
| **夜市（撐過三波）** | **24 小時便利商店** |
| ![night market](docs/night-market.png) | ![store](docs/store.png) |
| **城市公園（黃昏，抵達出口）** | **中文介面主選單** |
| ![park](docs/park.png) | ![menu zh](docs/menu-zh.png) |
| **練習模式：與 5 名電腦混戰（中文）** | |
| ![practice](docs/practice-zh.png) | |

---

## 目錄

1. [功能總覽](#1-功能總覽)
2. [快速開始](#2-快速開始)
3. [操作方式](#3-操作方式)
4. [遊戲模式](#4-遊戲模式)
5. [玩法與技巧](#5-玩法與技巧)
6. [線上對戰：架設伺服器](#6-線上對戰架設伺服器)
7. [平台支援（含 MacBook Apple Silicon）](#7-平台支援含-macbook-apple-silicon)
8. [專案結構](#8-專案結構)
9. [系統設計](#9-系統設計)
10. [自訂與擴充](#10-自訂與擴充)
11. [建置與發佈](#11-建置與發佈)
12. [開發者指令與自動測試](#12-開發者指令與自動測試)
13. [效能設計](#13-效能設計)
14. [疑難排解 FAQ](#14-疑難排解-faq)
15. [素材來源與授權](#15-素材來源與授權)
16. [已知限制](#16-已知限制)

---

## 1. 功能總覽

| 類別 | 內容 |
|---|---|
| 遊戲模式 | 單人闖關（4 章 10 關、逐關解鎖、星等評分）、**練習模式（與 1–7 名電腦對戰）**、本機對戰（同一台裝置 2 人）、線上對戰（專用伺服器，最多 8 人混戰） |
| 語言 | **繁體中文／English** 一鍵切換（內建中文字型，網頁版也能顯示中文）；預設跟隨系統語言 |
| 場景 | **列車**：通勤車廂、貨運車廂、餐車交誼廳；**生活場景**：24 小時便利商店、夜市、捷運站、公寓、學校、城市公園、市中心街道；對戰地圖：交誼車廂、夜市 |
| 關卡目標 | 全數殲滅、撐過三波攻擊、抵達出口、擊倒魔王；每關依「血量、時間」給 1–3 顆星 |
| 角色 | 9 名可選角色：遊俠、兜帽遊俠、法師、騎士、蠻族戰士、骷髏戰士、骷髏刺客、骷髏法師、骷髏小兵（KayKit 3D 動畫），電腦另有顏色變化；下半身跑步、上半身瞄準射擊**同時進行** |
| 武器 | 4 種：Blaster 手槍、Repeater 衝鋒槍、Scatter 霰彈槍、Rail 狙擊槍。最多攜帶 2 把，可切換 |
| 道具 | 醫療包、護甲、彈藥、手榴彈、3 種武器拾取物 |
| 能力 | 衝刺翻滾（短暫無敵）、投擲手榴彈（會反彈、有爆炸範圍）、換彈、換槍 |
| 環境 | 白天／隧道循環、窗外會動的風景與鐵軌、隧道燈飛逝、紅色爆炸桶可連鎖爆炸、自動滑門 |
| 敵人 AI | 4 種敵人；巡邏、找掩體、探頭射擊、呼叫隊友、重裝兵會丟手榴彈；在黑暗中視野大幅縮短 |
| 介面 | 3D 主選單、血量／護甲／彈藥面板、擊殺訊息、命中標記、**浮動傷害數字**、**敵人頭上血條**、**瞄準雷射線**、受傷紅暈、暫停選單、勝負畫面 |
| 設定 | 語言、畫質（自動／低／高；低畫質關閉光暈、霧與手電筒陰影並降低 3D 解析度，手機更流暢）、音量、震動、觸控按鈕 |
| 操作 | 觸控雙搖桿＋按鈕、鍵盤（WASD 或方向鍵）＋滑鼠、純鍵盤（自動瞄準）、遊戲手把 |

---

## 2. 快速開始

### 方式 A：直接在瀏覽器玩（最簡單）
打開 **[https://a3659718.github.io/Godot/](https://a3659718.github.io/Godot/)**。手機、平板、Windows、Mac 都可以。第一次載入約 45 MB，之後瀏覽器會快取。

### 方式 B：用 Godot 編輯器開啟原始碼
1. 下載 **Godot 4.3 以上（標準版，不是 .NET 版）**：[https://godotengine.org/download](https://godotengine.org/download)
2. 取得專案：`git clone https://github.com/a3659718/Godot.git`（或在 [GitHub 專案頁](https://github.com/a3659718/Godot) 按 **Code → Download ZIP**）
3. Godot → **Import** → 選 `project.godot` → **Import & Edit**（第一次會花十幾秒匯入 3D 素材）
4. 按 **F5**（Mac：**⌘B**）執行

### 方式 C：Android 手機
見 [11.2 Android](#112-android-apk)。

---

## 3. 操作方式

### 單人（戰役、線上對戰）

| 動作 | 手機／平板（觸控） | 電腦：鍵盤＋滑鼠 | 電腦：純鍵盤 | 遊戲手把 |
|---|---|---|---|---|
| 移動 | 左半邊螢幕拖曳搖桿 | **WASD 或方向鍵 ↑↓←→** | **WASD 或方向鍵 ↑↓←→** | 左搖桿 |
| 瞄準 | 右半邊螢幕拖曳搖桿 | 滑鼠指向 | 自動瞄準最近的可見敵人 | 右搖桿 |
| 開火 | 右搖桿推過紅圈（75%） | 滑鼠左鍵 | **J / Ctrl / Enter** | RT 或 R1（右搖桿推到底也會開火） |
| 手榴彈 | BOMB 按鈕 | 滑鼠右鍵 / Q / G | Q / G | LB 或 LT |
| 衝刺翻滾 | DASH 按鈕 | Space / Shift | Space / Shift | A |
| 換彈 | R 按鈕 | R | R | X |
| 換槍 | SWAP 按鈕 | E / Tab | E / Tab | Y |
| 暫停 | 右上角 II | Esc / P | Esc / P | Start |

選單也可以用**方向鍵＋Enter** 或手把十字鍵操作。

### 本機對戰（同一台裝置 2 人）

| 動作 | 玩家 1（鍵盤左側） | 玩家 2（鍵盤右側） |
|---|---|---|
| 移動 | WASD | 方向鍵 ↑↓←→ |
| 開火 | Space（或滑鼠左鍵＋滑鼠瞄準） | Enter / 數字鍵 0 |
| 手榴彈 | Q（或滑鼠右鍵） | / 或 數字鍵 1 |
| 衝刺 | Shift | . 或 數字鍵 2 |
| 換槍 | E | , 或 數字鍵 3 |
| 換彈 | R | ; 或 數字鍵 . |

- 用鍵盤開火時會**自動瞄準**前方最近、看得到的對手。
- **手把**：接 2 支手把時各用一支；只接 1 支時玩家 2 用手把，玩家 1 用鍵盤＋滑鼠。
- **觸控（平板）**：左半邊螢幕是玩家 1，右半邊是玩家 2，各有移動搖桿＋FIRE／BOMB／DASH 按鈕，開火自動瞄準。

---

## 4. 遊戲模式

### 單人闖關（4 章、10 關）
依序解鎖，進度與星等自動儲存。

| 章節 | 關卡 | 場景 | 目標 | 特色 |
|---|---|---|---|---|
| 第 1 章 高速列車 | 1. Commuter Express | 通勤車廂 | 全數殲滅 | 一排排座椅、一道滑門 |
| | 2. Freight Hold | 貨運車廂 | 全數殲滅 | 堆疊貨箱、5 個爆炸桶、重裝兵 |
| | 3. Dining & Lounge | 餐車＋交誼廳＋廚房 | 全數殲滅 | 兩道滑門、狙擊手 |
| 第 2 章 城市生活 | 4. 24h Convenience Store | **24 小時便利商店** | 全數殲滅 | 貨架走道、發光冷藏櫃、櫃台、倉庫 |
| | 5. Night Market | **夜市** | **撐過 3 波** | 16 個小吃攤（珍奶、臭豆腐、蚵仔煎、雞排…）、燈串、紅燈籠、瓦斯桶會爆炸、道具會重生 |
| | 6. Metro Station | **捷運站** | **抵達出口** | 停靠的列車、柱子、閘門、手扶梯出口 |
| 第 3 章 家鄉 | 7. Apartment Block | **公寓** | 全數殲滅 | 走廊＋客廳、廚房、主臥、書房、儲藏室、次臥 |
| | 8. School After Hours | **學校** | 全數殲滅 | 兩間教室（課桌椅、黑板）、置物櫃走廊 |
| | 9. City Park at Dusk | **城市公園** | **抵達出口** | 樹、樹籬、噴水池、路燈、停放的車；黃昏→入夜 |
| 第 4 章 決戰 | 10. Downtown Showdown | **市中心街道** | **擊倒魔王** | 停電的街道、撞毀的車、斑馬線、紅綠燈；魔王血量 650 |

- 列車關卡是「進出隧道」，室內與夜市是「**停電**」，公園是「**入夜**」（路燈反而更亮）。
- 牆壁採**剖面顯示**：只畫 1.5 公尺高讓你看得到房間裡面，但實際上會完整擋住子彈和視線。
- **星等**：過關 1 顆；結束時血量 ≥ 50% 再 +1；在標準時間內過關再 +1。選單會顯示每關最佳星等與總星數。

過關 → **Next Stage**；陣亡 → **Retry**。

### 練習模式（與電腦對戰）
主選單 → **Practice vs Bots／練習模式**：選角色、地圖（交誼車廂／夜市）、電腦人數 1–7、難度（簡單／普通／困難）、勝利擊殺數 → 開始。
- 混戰：每個人都是敵人，電腦之間也會互打。
- 電腦會主動追擊、血少時去撿醫療包或彈藥，陣亡後重生。
- 難度影響反應時間、命中率、傷害與視野距離。
- 電腦會從 9 名角色中隨機挑選，人數多時加上顏色變化以便分辨。

### 本機對戰
主選單 → **Local Versus**：選兩位角色、設定擊殺目標（3／5／10／15）→ **Start Match**。陣亡 2.5 秒後在離對手最遠的出生點重生（重生後 1.5 秒無敵），道具 18 秒重生，爆炸桶 20 秒重生。先達到目標擊殺數者獲勝，可按 **Rematch** 再戰。

### 線上對戰
主選單 → **Online Versus**：輸入名字、**伺服器位址**、選角色 → **Connect**。
- 混戰（Free-for-all），伺服器預設先拿 10 殺者獲勝；6 秒後自動開始下一回合。
- 中途加入、離開都可以。
- 也可以分享帶伺服器位址的網址，朋友打開就自動填好：`https://a3659718.github.io/Godot/?server=wss://你的伺服器網址`
- 伺服器需要自己架設（免費方案即可），見下一節。

---

## 5. 玩法與技巧

### 白天／隧道
- 畫面上方顯示 `DAYLIGHT 15s` / `IN TUNNEL 15s`；剩 3 秒會出現紅字警告。
- 進隧道後整節車廂全黑，**手電筒自動開啟**，座椅、貨箱、角色會投射即時陰影。
- 敵人在黑暗中只看得到 **3.5 公尺**內，**但**：被你手電筒照到的敵人會立刻發現你；你開槍後 0.6 秒內槍口火光也會暴露位置；黑暗中敵人射擊比較不準。
- 👉 隧道裡先摸黑靠近，再一口氣解決。

### 掩體
- 子彈在胸口高度（1 公尺）平飛。**高於 1 公尺的物件會擋子彈**：座椅椅背、貨箱、棧板、吧台、冰箱、滑門。
- 沙發、餐桌、矮櫃比較低，**擋不住子彈**。
- 敵人會躲在掩體後，要射擊時才探頭——等它探頭，或**繞到側面**讓掩體失效。

### 武器

| 武器 | 傷害 | 射速 | 彈匣／備彈 | 特性 |
|---|---|---|---|---|
| Blaster（手槍） | 18 | 4.5 發/秒 | 12 / 無限 | 預設武器，永遠不缺子彈 |
| Repeater SMG | 11 | 11 發/秒 | 30 / 90 | 高射速，近中距離 |
| Scatter Gun | 10 × 7 顆 | 1.3 發/秒 | 6 / 24 | 近距離一發致命 |
| Rail Rifle | 48 | 1.6 發/秒 | 6 / 24 | 子彈最快、幾乎不散射 |

最多攜帶 2 把：撿到新武器時，若已有 2 把，會替換掉非手槍的那一把。

### 道具

| 道具 | 效果 |
|---|---|
| MEDKIT（醫療包） | +40 血量 |
| ARMOR（護甲） | +50 護甲，吸收 60% 傷害 |
| AMMO（彈藥） | 所有武器各補 2 個彈匣 |
| GRENADE（手榴彈） | +1（最多 3） |
| SMG / SCATTER / RAIL RIFLE | 拿到該武器（已有則補彈） |

### 敵人

| 敵人 | 角色 | 血量 | 武器 | 特性 |
|---|---|---|---|---|
| Grunt (Pistol) | Barbarian | 70 | 手槍 | 基本步兵 |
| Grunt (SMG) | Barbarian | 70 | 衝鋒槍 | 連射壓制 |
| Heavy | Knight | 130＋護甲 40 | 霰彈槍 | 移動慢，你躲起來時會丟手榴彈 |
| Marksman | Mage | 60 | 狙擊槍 | 視野 22 公尺，瞄準較久 |
| **Boss** | Knight（1.45 倍大） | 650＋護甲 100 | 衝鋒槍 | 反應快、9 顆手榴彈，只出現在第 10 關 |
| 骷髏兵 | Skeleton Warrior | 60 | 手槍 | 跑得比較快 |
| 骷髏衝鋒兵 | Skeleton Minion | 55 | 衝鋒槍 | 第 5、6、8、9 關 |
| 骷髏刺客 | Skeleton Rogue | 70 | 霰彈槍 | 移動最快、會丟手榴彈 |
| 骷髏狙擊手 | Skeleton Mage | 55 | 狙擊槍 | 視野 22 公尺 |

### 其他
- **衝刺翻滾**有 1.6 秒冷卻，翻滾中段無敵，可以閃子彈。
- **紅色爆炸桶**被打爆會炸傷附近所有人，也會引爆附近的桶子。
- 手榴彈 1.6 秒後爆炸，半徑 4 公尺，牆壁和貨箱可以擋爆風；炸到自己傷害減半。

---

## 6. 線上對戰：架設伺服器

伺服器就是**同一個 Godot 專案以無畫面模式執行**，負責所有判定（權威伺服器，防作弊），玩家透過 WebSocket 連線。

> 網頁版（https 網址）只能連 **wss://**（加密）伺服器。Render、Fly.io 會自動提供 wss。在自己電腦架的 `ws://` 只能給原生版（Windows／Mac／Android）或本機網頁測試用。

### 方式 A：Render（免費、最簡單，推薦）
1. 到 [https://render.com](https://render.com) 用 GitHub 帳號登入。
2. **New + → Blueprint** → 選這個 repo（`a3659718/Godot`）。Render 會讀 `render.yaml`，用 `Dockerfile` 建立一個免費的 Web Service。
3. 部署完成後會得到網址，例如 `https://tunnel-breach-server.onrender.com`。
4. 遊戲內伺服器位址填 **`wss://tunnel-breach-server.onrender.com`**。
5. 分享給朋友：`https://a3659718.github.io/Godot/?server=wss://tunnel-breach-server.onrender.com`

> 免費方案閒置 15 分鐘會休眠，第一次連線可能要等 30～60 秒喚醒。

### 方式 B：任何支援 Docker 的主機（Fly.io、Railway、VPS…）
```bash
docker build -t tunnel-breach-server .
docker run -p 9080:9080 tunnel-breach-server
```
主機若透過環境變數 `PORT` 指定埠號，伺服器會自動使用。

### 方式 C：自己的電腦（區域網路或測試）
```powershell
godot --headless --path . -- --server --port 9080 --kills 10
```
- 同一台電腦：位址填 `ws://localhost:9080`
- 同一個 Wi-Fi 的其他裝置（原生版）：填 `ws://你的電腦IP:9080`，Windows 防火牆要允許 9080 埠

伺服器參數：`--port N`（埠號，預設 9080）、`--kills N`（每回合目標擊殺數，預設 10）、`--map versus_lounge`（地圖）。

### 網路架構
- 客戶端每個物理幀（60 Hz）送出輸入；動作鍵用「按壓計數器」傳送，封包遺失也不會吃掉按鍵。
- 伺服器每秒 20 次廣播快照（位置、朝向、血量、彈藥、擊殺數、隧道狀態）。
- 自己的角色**本地預測**移動（零延遲手感），收到快照後依已確認的輸入序號平滑校正。
- 其他玩家的角色以內插平滑移動；遠端射擊用相同亂數種子重播，散彈彈道和伺服器一致。

---

## 7. 平台支援（含 MacBook Apple Silicon）

| 平台 | 狀態 | 說明 |
|---|---|---|
| 網頁（電腦） | ✅ 已上線、已實測 | Chrome / Edge 實測；Firefox、Safari 15+ 支援 WebGL 2 應可運作 |
| 網頁（手機） | 🟡 已上線、未實測 | Android Chrome、iPhone Safari，自動顯示觸控按鈕 |
| MacBook（M1–M4 ARM64） | 🟡 應可運作、未實機測試 | 網頁版、Godot 編輯器（Universal 版原生支援 ARM64）、匯出原生 .app 皆可 |
| Android 原生 | 🔧 可匯出 | 主要目標平台，見 11.2 |
| Windows / Linux 原生 | 🔧 可匯出 | 在本機 Windows 以 Vulkan 實測渲染 |
| iOS 原生 | 🔧 可匯出 | 需要 Mac＋Xcode＋Apple 開發者帳號 |

**Mac 說明**：Godot 官方 macOS 版是 Universal（ARM64＋x86_64）；Mobile 渲染器透過內建的 MoltenVK 在 Metal 上執行，不需額外安裝。Mac 沒有震動馬達，震動回饋不會作用。

---

## 8. 專案結構

```
TunnelBreach25D/
├── project.godot              專案設定（自動載入、渲染器、橫向、物理層）
├── export_presets.cfg         匯出設定（Web）
├── Dockerfile / render.yaml   線上對戰專用伺服器部署
├── scenes/
│   ├── MainMenu.tscn          主選單（也是伺服器入口）
│   └── Game.tscn              遊戲場景（內容全由程式依模式生成）
├── scripts/
│   ├── autoload/
│   │   ├── GameState.gd       模式、設定存檔、命令列參數
│   │   ├── Net.gd             線上連線與所有 RPC
│   │   └── Audio.gd           音效池
│   ├── core/
│   │   ├── Game.gd            遊戲流程：生成、擊殺、重生、勝負、伺服器／客戶端同步
│   │   ├── LevelBuilder.gd    依關卡資料建造列車／室內／戶外場景、場景元件、AI 掩體點、尋路網格
│   │   ├── Navigator.gd       A* 尋路（敵人與自動測試機器人繞過牆壁、穿過門口）
│   │   ├── TunnelCycleManager.gd  白天／隧道循環
│   │   ├── BulletPool.gd      子彈與槍口火光物件池
│   │   ├── GrenadeSystem.gd   手榴彈與爆炸
│   │   ├── CameraRig.gd       2.5D 攝影機（多人時自動拉遠）
│   │   └── SlidingDoor.gd     自動滑門
│   ├── actors/
│   │   ├── Soldier.gd         所有角色共用的身體（移動、武器、血量、網路狀態）
│   │   ├── CharacterVisual.gd KayKit 模型、分層動畫、手持武器
│   │   ├── LocalInputController.gd  觸控／鍵盤／滑鼠／手把 → 角色意圖
│   │   ├── AIBrain.gd         敵人有限狀態機
│   │   ├── Pickup.gd          道具
│   │   └── ExplosiveBarrel.gd 爆炸桶
│   ├── data/
│   │   ├── WeaponDB.gd        武器數值
│   │   └── LevelDB.gd         關卡、道具擺設、敵人種類
│   └── ui/
│       ├── MainMenu.gd / GameHUD.gd / UITheme.gd
│       ├── TouchControls.gd / VirtualJoystick.gd / TouchButton.gd
├── shaders/                   窗外風景、鐵軌地面
├── assets/                    CC0 模型、音效、貼圖與授權檔
├── tools/                     deploy_web.ps1 / deploy_web.sh
└── docs/                      README 截圖
```

---

## 9. 系統設計

### 角色＝身體＋控制器
所有角色都是同一個 `Soldier`，差別在誰填寫它的 `intent`（移動、瞄準、開火、動作）：

| 控制器 | 用途 |
|---|---|
| `LocalInputController` | 本機玩家（觸控／鍵盤／滑鼠／手把） |
| `AIBrain` | 戰役敵人 |
| 網路輸入（`Game.gd` 伺服器端） | 線上玩家在伺服器上的角色 |
| 快照內插（PUPPET） | 線上其他玩家在你畫面上的角色 |

### 物理層
| 層 | 位元 | 用途 |
|---|---|---|
| 1 World | 1 | 車廂、道具、門、爆炸桶 |
| 2 Players | 2 | 玩家 |
| 3 Enemies | 4 | 戰役敵人 |

### 敵人 AI
```
PATROL ──(看到玩家／被打／隊友呼叫)──► TAKE_COVER
TAKE_COVER：跑到能擋子彈的掩體後 → 等 0.8–1.8 秒 → 掩體仍有效？──► ATTACK
                                              └ 被繞側 ──► 換掩體
ATTACK：看得到 → 瞄準（反應時間）→ 點放 → 回掩體
        看不到 → 前進探頭；重裝兵會丟手榴彈
太久看不到玩家 ──► PATROL
```
掩體點由 `LevelBuilder` 自動產生：每個高於子彈高度的物件四周都會放候選點。

---

## 10. 自訂與擴充

- **武器數值**：`scripts/data/WeaponDB.gd`（傷害、射速、散射、彈匣、模型、顏色）。
- **關卡**：`scripts/data/LevelDB.gd`。每關是一個字典，新增一筆到 `CAMPAIGN` 並放進 `CHAPTERS` 就多一關。常用欄位：
  - `kind`：`train`（列車）／`indoor`（室內）／`outdoor`（戶外）；`size`：`[寬, 長]`；`floor`：`[顏色, "tile"|"wood"|"asphalt"|"grass"|"concrete"]`
  - `cycle`：`tunnel`／`power`（停電）／`night`（入夜）；`lighting`：`indoor`、`indoor_warm`、`night_market`、`dusk`、`city_night`
  - `objective`：`eliminate`／`waves`（配 `waves` 陣列）／`exit`（配 `exit: [x, z]`）／`boss`；`par`：標準時間（秒）
  - `walls`：`[x, z, 寬, 深]` 室內隔間牆；`props`：`[道具名, x, z, 角度]`；`enemies`：`[種類, x, z]`；`pickups`：`[種類, x, z]`；`barrels`、`player_spawns`
  - `features`（場景元件）：`stall` 小吃攤、`string_lights` 燈串、`lantern` 燈籠、`shelves` 貨架、`fridges` 冷藏櫃、`checkout` 櫃台、`pillar` 柱子、`train` 停靠列車、`gates` 閘門、`escalator` 手扶梯、`tree` 樹、`hedge` 樹籬、`fountain` 噴水池、`streetlight` 路燈、`strip` 步道／人行道、`lane_dashes` 車道線、`crosswalk` 斑馬線、`desks` 課桌椅、`lockers` 置物櫃、`board` 黑板、`sign` 招牌文字、`building` 背景建築、`exit_gate` 出口拱門
  - 位置放錯（卡進道具裡）時，遊戲會自動把人物與道具推到最近的空位。
- **可用道具名**：`crate_big` `cargo` `cargo_b` `box_a/b/c` `pallet` `containers` `couch` `armchair` `table_low` `lamp` `rug` `shelf` `cabinet` `round_table` `rchair_a/b` `stool` `counter` `veg_crate` `veg_crate2` `fridge` `stove` `kitchen_table` `bed` `bed_double` `table_long` `desk` `school_chair` `office_chair` `cactus` `bench` `bush` `car_taxi` `car_police` `car_sedan` `car_hatch` `dumpster` `hydrant` `streetlight` `trafficlight` `trash` `trash_bag` `building_a/c/e`，以及食物擺飾 `food_burger` `food_dinner` `pot_stew` `food_stew` `plate` `jar` `ketchup`（定義在 `LevelDB.PROPS`）。
- **敵人種類**：`LevelDB.ENEMIES`（角色、血量、武器、速度、反應時間、視野）。
- **難度**：`Game.gd` 中敵人的 `damage_scale`（預設 0.4）。
- **白天／隧道時間**：`TunnelCycleManager.gd` 的 `daylight_duration` / `tunnel_duration`。

---

## 11. 建置與發佈

### 11.1 網頁版（GitHub Pages）
事前準備：Godot → **Editor → Manage Export Templates → Download and Install**。

一鍵匯出並發佈到 `gh-pages` 分支（約 1 分鐘後網站更新）：
```powershell
.\tools\deploy_web.ps1 -Godot "C:\路徑\Godot_v4.3-stable_win64_console.exe"
```
```bash
GODOT=/Applications/Godot.app/Contents/MacOS/Godot ./tools/deploy_web.sh
```
只想本機測試：Windows 加 `-NoPush`，Mac 前面加 `NO_PUSH=1`。本機預覽：`python -m http.server 8060 --directory build/web` 後開 [http://localhost:8060](http://localhost:8060)。

網頁版用 **Compatibility（WebGL 2）** 渲染器、**單執行緒**匯出（GitHub Pages 無法提供多執行緒需要的 COOP/COEP 標頭）。

### 11.2 Android APK
1. 安裝 Android Studio（SDK）與 JDK 17，在 **Editor Settings → Export → Android** 設定路徑。
2. **Project → Export → Add… → Android**，**Permissions 勾選 `Vibrate`**（震動回饋需要），線上對戰另需勾選 **`Internet`**。
3. 手機開 USB 偵錯，按 Godot 右上角 Android 圖示一鍵安裝；或 **Export Project** 產生 `.apk`。上架 Google Play 需改匯出 `.aab` 並用自己的 keystore 簽章。

### 11.3 macOS 原生 App
**Project → Export → Add… → macOS**，`Binary Format` 選 **Universal**、填 `Bundle Identifier`、`Codesign` 選 **Built-in (ad-hoc only)**，匯出 `.zip`。第一次開啟若被擋：**系統設定 → 隱私權與安全性 → 仍要打開**，或執行 `xattr -cr "Tunnel Breach 2.5D.app"`。公開發佈需要 Apple Developer Program 簽章與公證。

---

## 12. 開發者指令與自動測試

在 `--` 之後加參數可以跳過選單、讓機器人自動遊玩（測試、展示用）：

| 參數 | 作用 |
|---|---|
| `--start=campaign` / `versus` / `online` | 直接開始該模式 |
| `--level=N` | 戰役關卡（0、1、2） |
| `--url=ws://...` / `--name=...` | 線上模式的伺服器與名字 |
| `--autopilot` | 本機玩家由機器人操作 |
| `--tunnel` | 一開始就在隧道內 |
| `--start=practice --bots=N --difficulty=0~2` | 直接開始練習模式（N 名電腦） |
| `--zh` | 以中文介面啟動 |
| `--log` | 每 2 秒在終端輸出狀態與事件 |
| `--server --port N --kills N` | 專用伺服器 |

範例（無畫面跑完第一關並印出結果）：
```powershell
godot --headless --path . --fixed-fps 60 --quit-after 4200 -- --start=campaign --level=0 --autopilot --log
```
線上測試：先開伺服器，再開兩個 `--start=online --url=ws://127.0.0.1:9080 --autopilot --log` 客戶端。

---

## 13. 效能設計

- 手電筒是主要的陰影光源，只有**本機玩家**的手電筒投射陰影，白天完全關閉；太陽不投陰影，角色用圓形假陰影。
- 子彈、火光、手榴彈、爆炸特效全部**預先建立並重複使用**，執行期不產生垃圾。
- 座椅用 MultiMesh，整節車廂只有一個 StaticBody3D，模型與材質共用快取，不使用 CSG。
- AI 感知每 0.15 秒一次並錯開時間；視線射線只在需要時更新。
- HUD 文字只在數值改變時更新。
- 專用伺服器不顯示任何畫面、不載入音效。

---

## 14. 疑難排解 FAQ

**Q：網頁黑畫面或卡在載入？** 確認瀏覽器支援 WebGL 2（[https://get.webgl.org/webgl2/](https://get.webgl.org/webgl2/)），Safari 需 15 以上。

**Q：網頁版時間停住？** 分頁被隱藏或最小化時瀏覽器會暫停動畫，切回分頁即可。

**Q：線上連不到伺服器？** 網頁版必須用 `wss://`；Render 免費方案第一次連線要等它喚醒（30～60 秒）；自架請確認防火牆開放埠號。

**Q：怎麼切換中文／英文？** 主選單標題下方的「中文／English」按鈕，或 設定 → Language。新增中文文字後要執行 `python tools/build_font.py <NotoSansTC 字型>` 重新產生字型子集，否則新字會顯示成方框。

**Q：手機上不夠流暢？** 設定 → 畫質選「低」。

**Q：電腦上出現觸控按鈕／滑鼠不能瞄準？** Settings → Touch controls 選 **Off**（預設 Auto 只在手機、平板顯示）。

**Q：手機沒有震動？** Android 原生版需勾選 `Vibrate` 權限；iPhone 瀏覽器不支援震動。

**Q：修改後網頁版沒更新？** 執行 `tools/deploy_web` 重新發佈，約 1 分鐘後按 Ctrl+F5 / ⌘⇧R 重新整理。

**Q：Mac 打開 .app 顯示已損毀？** 見 11.3。

---

## 15. 素材來源與授權

| 素材 | 作者 | 授權 |
|---|---|---|
| 角色（Rogue、Rogue Hooded、Mage、Barbarian、Knight）、手榴彈、盾牌 | KayKit — Character Pack: Adventures（Kay Lousberg） | CC0 |
| 貨箱、桶子、棧板 | KayKit — Prototype Bits、Space Base Bits | CC0 |
| 沙發、扶手椅、燈、櫃子、地毯 | KayKit — Furniture Bits | CC0 |
| 餐桌、椅子、吧台、冰箱、蔬菜箱 | KayKit — Restaurant Bits | CC0 |
| Blaster 武器模型、音效、火光／命中貼圖、陰影貼圖 | Kenney — Starter Kit FPS / 3D Platformer | 模型與圖片 CC0；套件程式碼 MIT |
| 骷髏角色（Warrior、Rogue、Mage、Minion） | KayKit — Character Pack: Skeletons（Kay Lousberg） | CC0 |
| 街道、車輛、路燈、建築、長椅、樹叢 | KayKit — City Builder Bits | CC0 |
| 中文字型（Noto Sans TC 子集） | Google Fonts | SIL Open Font License 1.1 |

授權原文在 `assets/licenses/`。感謝 Kay Lousberg（kaylousberg.com）與 Kenney（kenney.nl）。

---

## 16. 已知限制

- 線上模式目前是單一房間的混戰，沒有大廳、隊伍、房間代碼。
- 敵人尋路用 0.5 公尺網格的 A*，不會跳躍或攀爬；非常窄的縫隙可能走不過去。
- 本機對戰同一支鍵盤兩人共用時，部分鍵盤同時按多鍵會有「鬼鍵」限制，建議至少一人用手把。
- 尚未加入背景音樂。
