# 遊戲的音樂與音效

`make_game_audio.py` 做 App 的音樂與音效（`RailwayGameApp/Resources/Audio/`）。音效和第一支介紹影片的配樂是同一套合成（ARCHITECTURE 決策 79）；兩首循環配樂（主題曲、冬季曲）從 MML 分軌用取樣樂器演奏（決策 815 的後來，見下面「取樣樂器」）。

```sh
python3 tools/audio/make_game_audio.py RailwayGameApp/Resources/Audio
```

需要 numpy、`PATH` 上的 ffmpeg（音樂存成 ALAC 的 CAF，音效是 IMA4 的 CAF），以及 Node 與 npm（取樣樂器的演奏器，第一次用時裝進 `sampled/node_modules`）。音色庫第一次用時下載到 `~/.cache/railway-game-ios/`（或設 `AUDIO_SOUNDBANK` 指到已下載的檔），核對 SHA-256；室內樂音色庫（下面「室內樂音色庫」）第一次用時下載約 400 MB 的取樣、在同一個資料夾組成約 400 MB 的 SoundFont（約 4 分鐘），每個檔與組好的音色庫都核對 SHA-256。每次輸出相同。同時寫出 `manifest.json`。

檢查（決策 219，決策 1422 分三層）：`PATH` 上有 Node 時，也檢查樂譜和 MML 原稿一致。

```sh
python3 tools/audio/make_game_audio.py --check RailwayGameApp/Resources/Audio              # 三層都查
python3 tools/audio/make_game_audio.py --check --layers S,H RailwayGameApp/Resources/Audio # CI：不用 Node 與音色庫，數秒
python3 tools/audio/make_game_audio.py --check --strict RailwayGameApp/Resources/Audio     # P 層也要逐位元相同
python3 tools/audio/make_game_audio.py --check --release RailwayGameApp/Resources/Audio    # 發版前：來源欄位要齊
python3 -m unittest tools/audio/test_make_game_audio.py
```

| 層 | 是什麼 | 怎麼查 |
|---|---|---|
| S 合成（56 支） | 正弦波、種子雜訊、樂譜做的音效、到站鈴、行駛與天候循環，與 `crowd-murmur.caf` | 在暫存資料夾重做，每支檔與它的 `manifest.json` 條目逐位元相同；哪台機器都一樣 |
| P 取樣演奏（18 支） | 取樣樂器演奏的配樂與發車旋律、旋律工作坊的鋼琴音 | 重新演奏（要 Node 與音色庫），比 16-bit PCM：WAV 與無損 CAF 從檔讀回，AAC 只能比條目裡的 `pcmSha256`（目前還沒有，印為略過）；來源欄位要相同。`--strict` 才要編碼後逐位元相同與整個條目相同，因為各平台 ffmpeg 的 AAC 位元組不一樣 |
| H 手置登記（55 支） | `placed.json`：決策 1243 放進來的 44 支、決策 1652 放進來的 8 支都會／港灣環境音與營建音效，與決策 1088 仍是 Apple AAC 編碼的 3 首氛圍曲（`music-mood-coastal`、`-countryside`、`-metro`，待重編） | 每支檔的 SHA-256 與 `manifest.json` 條目要和 `placed.json` 登記的一樣 |

不論查哪幾層，提交的檔都要剛好是三層的聯集、三層互不重疊、`manifest.json` 剛好列出它們：多一支、少一支、改一個位元組都失敗。做不到的檢查（沒有 Node、沒有音色庫、AAC 沒有 `pcmSha256`）印出略過幾支與原因，不算通過。

`placed.json` 每筆有 `decision`、`sha256`、`provenance`（`made`、`by`、`date`、`sourceSha256`、`license`）與 `entry`（`manifest.json` 那一筆，逐鍵照抄）。產生 `manifest.json` 時，手置檔的條目從這裡照抄，但檔案的 SHA-256 要先對得上；重新產生音檔時也不會覆寫它們。`provenance` 還沒補齊的，`--check` 只警告，`--release` 失敗並列出缺哪些欄位；`--release` 也不准 P 層的檔帶 Apple 編碼器的 `iTunSMPB` 標記。換掉一支手置檔，就同時改 `placed.json` 那一筆的 `sha256`、`entry` 與 `manifest.json`。CI：`.github/workflows/audio-check.yml`（Ubuntu，`--check --layers S,H` 與單元測試）。

## 產製流程（決策 219）

```
mml/名稱.mml（MML 原稿，MML Studio 寫的瑪奇六格 MML@…;）＋ mml/名稱.json（每一格的合成器聲音、用途、動機）
        │  node tools/audio/mml_to_score.mjs mml/名稱.mml（mml-core/core.js，MML Studio 的核心）
        ▼
scores/名稱.score.json（railway game ios 樂譜，提交進 repo）
        │  python3 tools/audio/make_game_audio.py RailwayGameApp/Resources/Audio
        ▼
RailwayGameApp/Resources/Audio/*.wav ＋ manifest.json
```

- **MML 轉樂譜**只需要 Node（不用 npm 套件）。只有改了 MML 原稿才要重轉；Python 這一步與 App 的建置都不需要 Node。落不到整數 tick（每拍 960）的音一律拒絕，不四捨五入；不過 `core.js` 的 strict profile 只接受 1、2、3、4、6、8、12、16、24、32 分音符與單附點，這些都落在整數 tick 上，所以這條目前是保險。換速度（`T` 在中途改變）也拒絕：一首樂譜只有一個速度。V0 的音是靜音，拒絕。
- **MML 的音量 V1–V15** 轉成力度 `round(V × 127 ÷ 15)`。
- **樂譜也可以直接手寫**（`chime-local`、`chime-metro` 就是）：沒有 MML 的樂譜，`source` 寫出處。

## railway game ios 樂譜第 1 版（`*.score.json`）

`score.py` 檢查；之後 GameCore 用 `Codable` 檢查玩家的樂譜（第四階段）時照同一份規則。所有數字都是整數。

| 欄位 | 內容 |
| --- | --- |
| `format` | 1 |
| `role` | `chime`（到站鈴）、`departure`（發車旋律）、`stem`（配樂分軌） |
| `title` | 名稱 |
| `source` | 可省略：MML 原稿的路徑，或手寫樂譜的出處 |
| `tempo` | 每分鐘拍數，整首一個（20–300）。合成器另外要求每個 tick 是整數個取樣（48,000 × 60 是 `tempo` × 960 的倍數，例如 100、120、125、150） |
| `beatsPerBar` | 每小節幾拍（1–16） |
| `length` | 全長（tick）；鈴聲在這裡截斷 |
| `motif` | 高速時播前幾個音：鈴聲與發車旋律 2–3，分軌 0 |
| `fadeOut` | 結尾線性淡出的長度（tick），0 是不淡出 |
| `tracks[]` | 每軌：`voice`（`bell`、`pluck`、`pad`、`clack`，決策 815 加 `glock` 鐘琴、`sleigh` 雪橇鈴，合成器的聲音；主題曲與冬季曲的分軌另由 `sampled/arrangements.json` 指定取樣樂器）、`gain`（0–100）、`pan`（−100–100）、`notes[]` |
| `notes[]` | `pitch`（MIDI 0–127）、`start`、`length`（tick，結束不超過 `length`）、`velocity`（1–127）；依 `start`、`pitch` 排序，不重複 |

- **每拍 960 tick**：64 分音符 60、三連音 320、五連音 192 都整除。
- **力度是相對的**：合成時一個音的大小是 `velocity ÷ 最大的力度 × gain ÷ 100`，整個檔案再正規化到峰值。
- **撥弦與鐘聲會響過寫的長度**（鐘 2.2 秒、撥弦 0.9 秒、鐘琴 1.6 秒、雪橇鈴 0.4 秒，比寫的短時照自然的餘音），到樂譜結尾截斷；`pad` 照寫的長度；`clack` 固定 0.08 秒。所有軌都不左右移時輸出單聲道複製成兩聲道。
- **鐘琴 `glock`**（決策 815）：鐵琴的前三個振動模態（1、2.756、5.404 倍），高的兩個很快消失，1 毫秒敲下；比 `bell` 亮、短。**雪橇鈴 `sleigh`**：35 毫秒內搖出四個小鈴，每個是 3.5–8.5 kHz 之間五個不成諧波的音，幾百分之一秒就消失，下面一口高通的氣聲；音高只用來選哪一種搖法（固定種子），所以同一個節奏不會每下都一樣。
- **鈴聲（`role: chime`）另外的規則**（研究文件第 3 節）：最長 3 秒、最多 4 軌、音域 C3–C7（MIDI 48–96）、只用 C 大調五聲音階 C D E G A、動機的音都在前 0.68 秒內開始。
- **動機檔**：只播動機那幾個音，0.8 秒，最後 0.12 秒淡出，峰值同鈴聲 0.6。600 倍速以上在看的列車播它（研究文件第 6 節）。

## 配樂分軌（`role: stem`，決策 815）

一首配樂由幾份分軌樂譜一起循環（研究文件 §2.5），每份分軌一份 MML（六格不夠放一首完整的編曲）。主題曲（`music-loop.caf`）是 `mml/theme-melody`、`theme-harmony`、`theme-rhythm` 三份，冬季曲（`music-winter.caf`）是 `mml/winter-melody`、`winter-harmony`、`winter-rhythm` 三份。

- 所有分軌同一個速度、長度、拍號；長度要是 64 個取樣的整數倍（CAF 的封包，循環才不會有空隙）。
- **力度照寫的算**：分軌不各自正規化（研究文件 §2.5），分軌之間的平衡就是寫的力度與 `arrangements.json` 的音量。
- 分軌 `.json` 裡每一格的 `voice` 是合成器的聲音，只在用合成器試聽時有用；遊戲裡的檔案由 `arrangements.json` 決定每一格用哪個樂器。

## 取樣樂器（決策 815 的後來，2026-11-18）

兩首循環配樂不用合成器的正弦波演奏，改用真實錄音的樂器取樣：合成器的撥弦、鐘、和弦墊在耳機上聽得出「粗糙」，舊的 IMA4 壓縮在安靜的段落還有約 43 dB 訊噪比的嘶聲。

```
mml/theme-*.mml → scores/theme-*.score.json（同上）
        │  sampled_music.py：照 sampled/arrangements.json 寫成一個 MIDI 檔，整首演奏兩遍
        ▼
node sampled/render.mjs song.mid out.f32 秒數 室內樂音色庫.sf2 GeneralUser-GS.sf2（SpessaSynth，關掉它自己的殘響與合唱；前面的音色庫有的樂器蓋過後面的）
        │  取第二遍（已帶著第一遍的餘音，就是循環時聽到的樣子）
        ▼
鐵軌接縫（合成器的 clack）繞圈疊上 → 小廳殘響（繞圈卷積）→ 母帶（60 Hz 以下切、9 kHz 以上緩降）
        │  make_game_audio.py：繞圈的峰值限制（MUSIC_CEILING 0.85）→ 調到 MUSIC_LUFS
        ▼
RailwayGameApp/Resources/Audio/music-loop.caf（ALAC，16-bit 無損，沒有編碼延遲）
```

**播一遍的版本**（冬季活動期間兩首輪流）：循環檔不能直接拿來播一遍，它的開頭帶著上一圈的餘音，結尾在餘音中間截斷。`sampled_once()` 另外從頭演奏一遍，最後一小節之後讓和弦與殘響再響 3 秒（`RING`，最後 1.5 秒緩緩收到零），存成 AAC 192 kb/s（`music-theme.m4a`、`music-winter.m4a`；不循環，編碼延遲無所謂，大小約 ALAC 的十分之一）。增益用一遍本身（不含收尾）的響度算，和循環檔一樣大聲。App 在一首播完後停 1.5 秒（`MusicTurnChange.rest`）再播下一首，不淡出、不交叉：兩首拍子與速度不同。冬季曲只會播一遍，所以沒有循環檔。

**演奏**（`played()`）：照寫的力度直接演奏聽起來像電腦在彈。每 `phraseBars` 小節（4）一句，往句子中間漸強、句尾收（寫的力度的 0.90–1.04 倍）；小節第一拍重 5%，不在拍點上的音輕 5%，再加 2% 的不均；`looseness` 毫秒（標準差，最多兩倍）讓音稍早或稍晚，旋律 3 毫秒、和弦音 4、低音 6、長音 10；`pedal` 是鋼琴的延音踏板從每小節第一拍之後踩幾拍（主題曲 1 拍，冬季曲 2 拍），下一拍之前放開，所以第一拍會響開、音階不會糊在一起。同一個鍵再按之前，前一個音一定先放開。全部用固定的種子（分軌名與軌號），每一圈都一樣，輸出可重現。

| 東西 | 內容 | 授權 |
| --- | --- | --- |
| 音色庫 | [GeneralUser GS](https://github.com/mrbumpy409/GeneralUser-GS) v2.0.3，釘在 commit `684543d5…`，SHA-256 寫在 `arrangements.json`；**不提交**，第一次用時下載 | 可用於音樂與軟體，見 `sampled/GeneralUser-GS-LICENSE.txt` |
| 室內樂音色庫 | `chamber_bank.py` 照 `sampled/chamber.json` 組成：鋼琴（0）、撥弦（45）、豎琴（46）、弦樂長音（49）；其他樂器仍由 GeneralUser GS 演奏 | 見下表 |
| 鋼琴取樣 | [Salamander Grand Piano V3](https://github.com/sfzinstruments/SalamanderGrandPiano)（Alexander Holm，Yamaha C5），釘在 commit `3382bf94…` | CC BY 3.0：要署名、寫明修改過（資料來源頁「音樂」） |
| 弦樂與豎琴取樣 | [VS Chamber Orchestra: Community Edition](https://github.com/sgossner/VSCO-2-CE)（Versilian Studios）SFZ 分支，釘在 commit `6dd651d5…` | CC0 1.0 |
| 演奏器 | npm `spessasynth_core` 4.4.10（`sampled/package.json`、`package-lock.json`） | Apache-2.0 |

這些都是工具，和 ffmpeg 一樣：只用來做音檔，不進 App。

**版權**：主題曲是為遊戲原創的曲子、冬季曲的編曲是遊戲自己的，都是作者的。`arrangements.json` 每首的 `copyright` 寫進 manifest，也內嵌在音檔的 copyright 標籤；App 的資料來源頁「音樂」一筆寫「© 2026 〈品牌〉開發者」與樂器取樣的出處。

`arrangements.json` 以曲為單位（`theme`、`winter`），寫它做哪些檔（`loop` 循環檔、`once` 播一遍的檔）、殘響量（`reverb`）、一句幾小節（`phraseBars`）與每份分軌每一格的樂器：`program`（General MIDI 音色號碼）、`volume`（CC7）、`pan`（CC10）、可省略的 `transpose`（半音）；`drum` 是打擊樂通道的音（冬季曲的鈴鐺 83）；`synth` 是留給合成器的聲音（鐵軌接縫 `clack`，`level` 是大小）；`looseness`、`pedal` 見上面的「演奏」。改了它要重新產生音檔，manifest 記下它的 SHA-256。

| 曲 | 編制 |
| --- | --- |
| 主題曲 | 鋼琴旋律（0，室內樂音色庫）；撥弦低音與第二、三拍的和弦音（45 pizzicato，室內樂）；很輕的弦樂長音（49，室內樂）；鐵軌接縫；殘響 0.32 |
| 冬季曲 | 主歌鋼琴（0，室內樂）、副歌鋼片琴（8）、高聲部管鐘（14）；弦樂長音（49，室內樂）、撥弦低音（45，室內樂）、豎琴分解和弦（46，室內樂）；鈴鐺（打擊樂 83）、鐵軌接縫；殘響 0.32；沒有鐘琴 |

**峰值限制**：取樣樂器的起音同時落在一拍上（和弦、鐘、低音一起）時，峰值會比響度高很多，`level_to` 的 0.9 會拒絕。`limit()` 在「調到響度後會超過 0.85」的地方剛好壓下去，前後各約 10 毫秒緩和，也是繞圈，所以接縫不受影響。這是母帶限制器的工作，不要用調低樂器音量去湊。

### 室內樂音色庫（THEME-PLAIN 第 1 項，2026-11-18）

GeneralUser GS 的鋼琴每個力度都是同一個約 31 kHz 的循環取樣；撥弦是 22 kHz、五個八度只錄四個音（每個音被拉高拉低到 ±5 個半音）、循環只有 32 個取樣；豎琴 22 kHz。換成真實錄音：

| 樂器 | 取樣 | 怎麼處理 |
| --- | --- | --- |
| 鋼琴（0） | Salamander：每小三度一個音、16 層力度、48 kHz、不循環（自然衰減） | 只取右聲道一支麥克風（`mic`）：這對麥克風相距約 12 公分，兩聲道的相關從音到音在 −0.8 到 +0.6 之間跳，相加（手機單喇叭聽到的）會忽大忽小；右邊那支在旋律音域較大聲。單一支在 1–2 kHz 比原版暗，加一個 1.5 kHz +4 dB 的鐘形等化（`presence`），能量重心回到原版的約 720 Hz。力度再減 260 cB（`velocity`：16 層已經有強弱，預設的 960 會再加一次） |
| 撥弦（45） | VSCO 大提琴、中提琴、小提琴聲部的撥奏，每 2–3 個半音一個、兩層力度、44.1 kHz | 依音域分給三個聲部（51 以下大提琴、52–66 中提琴、67 以上小提琴）；只取第一組輪替（SoundFont 沒有輪替）|
| 豎琴（46） | VSCO 豎琴，每 2–3 個半音一個 | |
| 弦樂長音（49） | VSCO 中提琴（59 以下）、小提琴（60 以上）聲部的揉弦長音，兩層力度 | 取樣只有 8–12 秒、沒有循環點，冬季曲的長音到 14 秒：`sustain_loop()` 在穩定段做一個最多 4 秒的循環，起點在 ±20 毫秒內找和終點最像的波形，終點前 0.25 秒等功率交叉淡化 |

- **鍵域**（`keys`）：每個樂器只收它用得到的鍵；這個音色庫的樂器整個蓋過 GeneralUser GS 的同一號，所以鍵域外的音**完全沒有聲音**。鋼琴 55–96（G3–C7，決策 883 的後來：旋律二開頭的 C7 原本在 93 以外而無聲）。`sampled_music` 演奏前檢查每一軌的音都在鍵域裡（`chamber_bank.unplayable`），不在就停下；新曲要更高或更低的音，先加寬 `keys` 再跑 `chamber_bank.py --lock`。
- **逐音拉平**（`even`）：聲部是一個音一個音錄的，相鄰的取樣最多差約 10 dB（例如中提琴撥奏，MIDI 57–60 用的那個取樣比 54–56 的大約 9 dB；大提琴撥奏 40–41 比 42 小約 8 dB），旋律跨過去會一跳一跳。同一層力度裡每個取樣調到該層的中位數（量起音後 0.3 秒，長音 1 秒）。
- **立體聲寬度**（`width` 0.5）：聲部錄得很寬，GeneralUser GS 的幾乎是單聲道；側聲道留一半。
- **存法**：每個取樣各自放大到滿刻度再轉 16 位元（三角形抖動、固定種子），放大多少寫進那個區的衰減，所以錄音本身的強弱不變；SpessaSynth 把衰減乘 0.4（E-mu 的修正），寫入時先除回來。
- **音量**：換音色庫後各樂器的大小不同，`arrangements.json` 的 `volume` 重新調過，讓每一軌單獨演奏時的響度和換之前一樣（CC7 每差一倍音量約 12 dB：新值 = 舊值 × 10^(−差的 dB ÷ 40)），所以旋律對伴奏的比例、混音都和定案版一樣。
- **檢查**：`sampled/chamber-files.json` 是每個讀到的檔的 SHA-256，`chamber.json` 的 `sha256` 是組好的音色庫。改了 `chamber.json` 或 `chamber_bank.py`，跑 `python3 tools/audio/chamber_bank.py --lock` 重記兩者，再重產音檔。

試聽與比較幾種編制時，用 `sampled_music.sampled_loop()` 直接產生，不必改 `arrangements.json`；做好後先轉成 m4a 或 mp3 給作者聽（技能 `music-review`）。

## 介紹影片的配樂（`make_video_music.py`，THEME-PLAIN）

官網開頭的介紹影片（素材庫 `promo-material/2026-11-18/`）用遊戲的主題曲配樂，同一套取樣樂器，影片和遊戲聽起來一樣。影片 30.4 秒，主題曲 76.8 秒，所以照影片的段落把主題曲的小節重排成一段（`CUE`）：一小節 1.2 秒，一句四小節，每段影片從一句的開頭開始。

| 影片 | 秒 | 主題曲的小節 |
| --- | --: | --- |
| 開場標誌 | 0 | 第 1 小節的伴奏（沒有旋律） |
| 標誌淡出、#1 列車、#2 鋪軌 | 1.2 | 1–8（#1 在 2.0 秒、#2 在 6.0 秒，都在小節上） |
| #3 跟車 | 10.8 | 9–12 |
| #4 城市 | 15.6 | 13–16，爬到 D 再停在屬和弦 |
| #5 日夜 | 20.4 | 25、26、27、30、31：I – IV6 – V6 – I6/4 – V7（夜晚在 24.0 秒，終止式的 I6/4） |
| 片尾 | 26.4 | 主和弦（鋼琴與弦樂補成完整和弦，撥弦三個音一起），再響 2.8 秒、最後 1.6 秒收到零 |

```sh
python3 tools/audio/make_video_music.py /tmp/cue.wav
```

響度和遊戲的音樂一樣（`MUSIC_LUFS`），峰值限制同上。音色庫或編制（`arrangements.json`）換了，重跑這支再照素材庫 README 重剪影片。影片怎麼對齊小節（哪幾段變快變慢）在素材庫那份 README。

## 發車旋律（`role: departure`，決策 853）

三首原創的發車旋律（`scores/departure-a|b|c.score.json`，手寫的樂譜）照主題曲的做法用取樣樂器演奏一遍（`arrangements.json` 的 `departure-a|b|c`，`once`），存成 `departure-a|b|c.m4a`。和配樂不同的只有大小：`"role": "departure"` 的照車站鈴調（`DEPARTURE_LUFS` −15、峰值 `CHIME_PEAK` 0.6），不照 `MUSIC_LUFS`。每首四小節加 3 秒餘音共 7.8 秒（研究文件 §3：最長 8 秒）。哪條路線響哪一首在 GamePresentation 的 `DepartureMelody`。

決策 868 加了三首（`departure-d|e|f`），做法與大小相同，和前三首成三對（A 與 D 豎琴、B 與 E 撥奏、C 與 F 豎琴＋弦樂）：路線挑到一對，每站固定響其中一首。寫新旋律時量 2–5 kHz（頻譜自己算）：旋律常在 G6–A6 會到 4–5%，比其他幾首亮。

## 清單（`manifest.json`）

腳本產生，不要手改。每個音檔一列：

- 來源：樂譜與它的 SHA-256；從 MML 轉來的，另記 MML 原稿與它的 SHA-256；沒有樂譜的音效記下合成它的函式；
- 音檔的 SHA-256、取樣數、秒數；
- 峰值與 RMS（dBFS）、相鄰兩個取樣最大的落差（`largestStep`）；
- 循環的音樂、行駛聲與雨聲記 `loopSeam`（最後一個取樣跳回第一個的落差，比 `largestStep` 大就會聽到「喀」一聲），單次的音效記 `endLevel`（最後一個取樣的大小）。
- 音樂另外記 `loudnessLufs`（整首的響度，決策 815）：兩首要在 0.5 LU 以內（`MusicTuneTests`）。從分軌合成的音樂記每份分軌的樂譜、MML 與 SHA-256（`stems`）。

另外記下 `mml-core/core.js` 的來源 commit 與 SHA-256。三種到站鈴的 RMS 差超過 3 dB 時腳本停下（研究文件第 3 節）。

## 檔案

| 檔案 | 內容 | 遊戲裡 |
| --- | --- | --- |
| `music-loop.caf` | 76.8 秒、可無縫循環的主題曲（決策 815 的後來：配合畫風改成小步舞曲）：C 大調、3/4 拍、150 bpm，64 小節；低音在第一拍，第二、三拍輕點兩個和弦音；旋律走在一步步往下的低音上（C B A G F E D G C），中段轉到 F 與 D 小調再回來；鋼琴旋律、弦樂撥弦伴奏、很輕的弦樂長音與鐵軌接縫（取樣樂器，見上）；分軌 `mml/theme-*.mml`；響度 −15.95 LUFS（和前幾版一樣）；ALAC，48 kHz 立體聲 | App 在前景時循環播放 |
| `music-theme.m4a` | 主題曲完整演奏一遍（同上），從安靜開始，最後的和弦與殘響再響 3 秒、緩緩收到零；AAC 192 kb/s，79.8 秒 | 12/1–1/6 和冬季曲輪流，各播一遍，中間停 1.5 秒 |
| `music-winter.m4a` | 冬季曲完整演奏一遍（112 秒，最後的和弦與殘響再響 3 秒、緩緩收到零）：〈Jingle Bells〉（J. Pierpont 1857，公有領域）自己重新編曲，沒有任何現成錄音。前奏 4 小節、主歌 16、副歌 16、間奏 4、副歌再一次 16，旋律與段落是決策 815 寫的；決策 815 的後來改成取樣樂器：主歌鋼琴、副歌鋼片琴、高聲部管鐘，撥弦低音、豎琴分解和弦、輕的弦樂長音，鈴鐺與鐵軌接縫，沒有鐘琴；C 大調，120 bpm；響度和主題曲一樣；分軌 `mml/winter-*.mml`；AAC 192 kb/s，只會播一遍，所以沒有循環檔 | 12/1–1/6（裝置日期，決策 815 `MusicTune`）和 `music-theme.m4a` 輪流，各播一遍；開關、音量、跟車淡出照舊 |
| `station-chime.wav` | 兩個音的到站鈴（C6、G6），樂譜 `scores/chime-local.score.json` | 在看的列車到「地方小站」；沒在看的列車到任何站（小聲，決策 219） |
| `chime-metro.wav` | 四音鐘 C5–E5–G5–C6，每 0.3 秒一個，1.8 秒；照搬參考庫的 `chimeBuffer`，用我們的鐘聲，樂譜 `scores/chime-metro.score.json` | 在看的列車到「都會轉運」站：停靠的客運路線 2 條以上，或有高鐵（決策 219） |
| `chime-tourist.wav` | 撥弦 G5 A5 C6 D6 往上、E6、落在 C6，下面一聲小小的 C5 鐘，五聲音階，2.4 秒；MML 原稿 `mml/chime-tourist.mml` | 在看的列車到「觀光」站：800 m 內有景點（決策 174、219） |
| `chime-local-motif.wav`、`chime-metro-motif.wav`、`chime-tourist-motif.wav` | 各自的動機：前 2、3、3 個音，0.8 秒 | 600 倍速以上，在看的列車到站（決策 219） |
| `rail-joint.wav` | 「喀噠、喀噠」的鐵軌接縫聲 | 建好一段軌道 |
| `whoosh.wav` | 一秒的「咻」聲 | 換工具、開始或離開遊戲 |
| `build-done.wav` | 輕輕的「咚」加上往上的兩個撥弦音（G、高八度的 C） | 放好建物、加好月台或車站（決策 117） |
| `coins.wav` | 兩個相隔五度的高音鈴 | 每小時結算收到車資、每日收到租金（決策 117） |
| `goal-met.wav` | 都會轉運鈴的樂句 C5 E5 G5 用撥弦快速往上，落在 C6 的鐘聲，1.2 秒；樂譜 `scores/goal-met.score.json`（照鈴聲的規則，不做動機檔） | 挑戰目標或城市委託達成（決策 256），跟「音效」的音量 |
| `line-acquired.wav` | 地方小站到站鈴的 C6、G6 兩聲鐘，撥弦 D6、G5 往下落在 C6 的鐘聲，最後一聲低的「蓋章」（接縫聲疊 C4 撥弦），1.5 秒；樂譜 `scores/line-acquired.score.json`（照鈴聲的規則，不做動機檔） | 收購一條真實支線（決策 315），跟「音效」的音量 |
| `ticket-issued.wav` | 0.7 秒的出票聲：售票機印票（帶通雜訊依步進馬達每秒 180 步起伏，下面一聲很小的 360 Hz）、切刀「喀」、票掉進出票口的輕響；全部合成，沒有錄音 | 一日週遊券開賣或改價（決策 373），跟「音效」的音量 |
| `horn-electric.wav` | 1.07 秒的台鐵電車、電力機車汽笛：G4、B4 兩音同時（大三度），帶鋸齒波泛音的「叭——」，起音時音高從低 3% 升上來；全部合成，沒有錄音 | 3D 跟車時按跟車條的鳴笛，或台鐵的車 1 倍速時進站前 1 km、進隧道時自己鳴（決策 403 續二），跟「音效」的音量 |
| `horn-diesel.wav` | 1.57 秒的柴油機車三音汽笛：A3、C4、E4（A 小調和弦），比電車低、長、厚 | 同上，柴油機車拉的莒光、藍皮解憂號 |
| `horn-steam.wav` | 1.86 秒的蒸汽汽笛：D5 與高八度，先「噗」一口氣（300 Hz–2 kHz 的帶通雜訊）再唱出來 | 同上，蒸汽火車、仲夏寶島號 |
| `horn-highSpeed.wav` | 0.74 秒的高鐵電子笛：E5、G5，方波、圓滑短促 | 只有按鈕（高鐵不自己鳴） |
| `horn-metro.wav` | 0.37 秒的捷運電子笛：A5、C#6，參考庫 OpenWorld 汽車喇叭的包絡（25 ms 起、0.18 秒、0.32 秒收） | 只有按鈕（捷運不自己鳴） |
| `refused.wav` | 兩個往下的低音撥弦（E、C#，小三度） | 遊戲拒絕玩家的操作（失敗訊息，決策 184） |
| `warning.wav` | 兩個相隔一個全音的短鈴（A、B） | 新聞紀錄多了一則警訊：負債、期限、颱風、缺建材（決策 184） |
| `run-electric.caf` | 8 秒、可無縫循環的一般電車行駛聲：照兩段台灣列車錄音的頻譜塑形的雜訊，每 1.6 秒一處鐵軌接縫（近的轉向架兩軸「喀噠」、遠的轉向架小聲一次）；IMA4 | 跟隨的列車（不是高速列車）在 60 倍速以下、5 km/h 以上行駛時循環播放，越快越大聲、音調越高（決策 343），跟「音效」的音量 |
| `run-highspeed.caf` | 8 秒、可無縫循環的高速列車行駛聲：照 KTX 車廂連接處錄音的頻譜塑形的雜訊，沒有接縫聲；IMA4 | 同上，跟隨的是高速列車時（決策 343） |
| `run-diesel.caf` | 8 秒、可無縫循環的柴油客車起步加速聲：照キハ40 系錄音加速段的底噪頻譜塑形的雜訊，疊上引擎 38.25 Hz 的 12 個諧波（照量到的大小，基頻微微晃動），每 1.6 秒一處鐵軌接縫；IMA4 | 跟隨的是柴油車（決策 567）、5 km/h 以上、加速或保持速度時；越快越大聲、引擎越高，跟「音效」的音量 |
| `run-diesel-idle.caf` | 4 秒、可無縫循環的柴油引擎怠轉：同上，照停車怠轉段，33.75 Hz，沒有接縫聲；IMA4 | 同上，5 km/h 以下（停站時也播） |
| `run-diesel-coast.caf` | 8 秒、可無縫循環的柴油客車惰行聲：同上，照惰行到停車那段，引擎回到 33.75 Hz 的怠轉，有接縫聲；IMA4 | 同上，5 km/h 以上、在減速（惰行或煞車）時 |
| `run-motor-power-04.caf` … `run-motor-power-68.caf`（8 個：4、6、9、14、20、30、45、68 km/h） | 2 秒、可無縫循環的電車馬達聲（VVVF 變頻器的聲音），起步加速時：照 313 系錄音在那個速度量到的音（每個是正弦波，照量到的大小，整數圈），沒有雜訊與接縫聲（車輪是 `run-electric.caf`）；30 與 45 km/h 照時間追線量（決策 1412）；IMA4 | 跟隨的是電車（電聯車、捷運、高鐵、標準車；決策 664）、1 km/h 以上、加速時；播最接近速度的那個、速率是速度除以它的速度（0.5–2 倍），所以音高跟著速度；保持速度時小 10 dB；疊在車輪聲上，跟「音效」的音量 |
| `run-motor-brake-04.caf` … `run-motor-brake-68.caf`（8 個） | 同上，照煞車到停車那段 | 同上，煞車時；惰行（高鐵）時不播 |
| `rain-steady.caf` | 8 秒、可無縫循環的雨聲：照台北、淡水三段雨聲錄音的頻譜塑形的雜訊，音量照錄音每半秒的起伏（標準差 1.8 dB）緩緩漂動；IMA4 | 地圖下雨時循環播放（雷雨時大聲，下雨小 6 dB），跟「音效」的音量（決策 346） |
| `rain-typhoon.caf` | 12 秒、可無縫循環的颱風風雨聲：照淡水颱風錄音的頻譜塑形的雜訊，一陣一陣的風（每半秒的起伏標準差 3 dB、約一秒一陣）；IMA4 | 颱風吹過地圖時循環播放（決策 346） |
| `thunder.caf` | 10 秒的一聲雷：照三段雷聲錄音第一秒頻譜的「霹」，下面是照隆隆聲頻譜、每 1.5 到 2 秒滾一次、照量到的速度（每秒 −1.2 dB）消失的雷鳴，最後 1.5 秒淡出；IMA4（單次，不循環） | 雷雨與颱風時，地圖每道閃電之後 1 到 4 秒（越遠越小聲、越低沉，決策 346） |
| `garbage-truck.caf` | 9.5 秒、可無縫循環的垃圾車音樂：貝多芬〈給愛麗絲〉（公有領域）開頭兩句，音符照參考庫台灣 3D 城市 `garbage-truck.js`，一個八分音符 0.19 秒；每個音是方波（奇次泛音到 6 kHz），12 ms 起音、到音尾降到一半、25 ms 放開，整段稍微推進軟削波，再濾成車頂喇叭的頻帶（400 Hz–3.2 kHz，1.6 kHz 附近稍亮）；全部合成，沒有錄音；IMA4 | 3D 拉近時，傍晚 18:00–21:00 街上有垃圾車在附近就循環播放，越遠越小聲、左右跟著車的位置（決策 437），跟「音效」的音量 |

## 來源與授權

全部由這支腳本用正弦波與固定種子的雜訊產生，沒有取樣、現成錄音或第三方音源（冬季曲與垃圾車的曲子是公有領域的作品，自己重新編寫）（行駛聲只用了錄音量到的頻譜數字，見下），是本專案自己的素材。都會轉運鈴的音高與節奏照搬作者的參考庫（`a91453/railway-reference-private` 的 `Ci/reference_snapshot/lib/audio/airport-pa/chime.mjs`，也是合成的、沒有音檔）。`mml-core/core.js` 是作者的 `a91453/mml-tools`（MIT），授權在 `mml-core/LICENSE`。

行駛聲（決策 343）照真實錄音的頻譜合成，錄音本身不提交、不打包。`measure_running_spectrum.py` 量錄音一段的三分之一八度頻帶中位數（每 2 秒一窗），結果寫在 `make_game_audio.py` 的 `RUNNING_SPECTRA`；重產不需要錄音。量的錄音（都在 radio aporee ::: maps，Internet Archive 上）：

| 錄音 | 錄音者 | 授權 | 量的段落 | 用在 |
| --- | --- | --- | --- | --- |
| [KTX high speed train to Busan](https://archive.org/details/aporee_65051_75140)（2024-08-10，車廂連接處，`KTX.mp3`） | abyssence | 公眾領域（Public Domain Mark 1.0） | 0–826 秒（全段） | `run-highspeed.caf` |
| [Guishan, Taoyuan - On the train](https://archive.org/details/aporee_17319_20158)（2012-02-01，`SoundMap2012020110.ogg`） | 吳燦政（Wu, Tsan-Cheng） | 公眾領域（Public Domain Mark 1.0） | 0–166 秒（全段） | `run-electric.caf`，兩段的平均 |
| [Banqiao District, New Taipei City - In the train compartment](https://archive.org/details/aporee_34085_39187)（2016-10-19，`soundmap201610191.ogg`） | 吳燦政（Wu, Tsan-Cheng） | CC BY 3.0 | 0–140 秒（行駛中；之後停站） | 同上 |

```sh
python3 -I tools/audio/measure_running_spectrum.py KTX.mp3 0 826
python3 -I tools/audio/measure_running_spectrum.py SoundMap2012020110.ogg 0 166 soundmap201610191.ogg 0 140
```

柴油車的行駛聲（決策 567）也一樣，量的是月本國（ごとりん）「てつおん素材 Lite」的「キハ40系旧国鉄一般形気動車(更新車)」（キハ41 2000 番台，播但線），在 [Simulation Country GAPAN 月本國](https://gepponkoku.nation.jp) 的 `tetsuon/lite.html`。網站的條款（`homusho.html` 與「ゲーム素材屋さんに100の質問」）：商用、加工都可以，未加工素材不能轉載，公開的作品要寫網站名「Simulation Country GAPAN 月本國」與網址 `https://gepponkoku.nation.jp`；細節在決策 567。`measure_diesel_engine.py` 量引擎的基頻（25–90 Hz，取到 0.125 Hz）、12 個諧波高出底噪多少，與底噪的三分之一八度頻帶（每 4 秒一窗的中位數），結果寫在 `make_game_audio.py` 的 `DIESEL_ENGINES`：

| 錄音（`.ogg`） | 量的段落 | 用在 |
| --- | --- | --- |
| `dc40r_stn`（停車中・怠轉，2 秒循環） | 0–2 秒（全段） | `run-diesel-idle.caf` |
| `dc40r_go-a`（發車→加速） | 26–38 秒（基頻最穩、最高的一段） | `run-diesel.caf` |
| `dc40r_i-stop`（惰行→停車） | 0–32 秒 | `run-diesel-coast.caf` |

```sh
python3 -I tools/audio/measure_diesel_engine.py dc40r_stn.ogg 0 2
python3 -I tools/audio/measure_diesel_engine.py dc40r_go-a.ogg 26 38
python3 -I tools/audio/measure_diesel_engine.py dc40r_i-stop.ogg 0 32
```

資料來源頁的「聲音」多了一筆（`DataSourceCredits` 的 `dieselSound`），寫素材名、網站名與網址。

電車的馬達聲（決策 664）照同一個網站、同樣的條款，量「てつおん素材 Lite」的「313系(3000番台)近郊型直流電車(IGBT-VVVF)」（御殿場線，2 輛編成）。`measure_motor_sound.py` 量每個做循環的速度（`BANDS`）聽到的音：錄音每 1/8 秒取 0.5 秒一窗，速度在那個速度 4% 以內的窗（不夠就取最近的 3 窗），每窗的頻譜先照速度比伸縮，讓跟著速度的音對齊，取中位數；比約 30 Hz 寬的中位數濾波高 6 dB 的峰是一個音，最多 12 個、不比最響的小 15 dB 以上；音的大小與合起來的大小都以錄音在那裡的整體（60 Hz–8 kHz）為 0 dB。結果在 `make_game_audio.py` 的 `MOTOR_TONES`。

決策 1412：起步加速時變頻器的線升得比速度快、換調變模式時跳一段，照速度伸縮會把它們抹掉（664 量起步 45 km/h 聽不出音、30 km/h 只量到基頻的 12 倍）。`--track` 改照時間追線：在列車經過那個速度的那一刻前後半秒，每 1/32 秒取 0.25 秒一窗，試每秒 −240 到 +240 Hz（每 4 Hz 一階）的斜率，把每窗頻譜照斜率乘上離那一刻的時間平移、取中位數，每個頻率留最響的斜率；挑音的規則同上，底噪的中位數濾波約 60 Hz 寬（窗短一半，頻格寬一倍）。只有追線聽到的最響的音比照速度伸縮的大 3 dB 以上的速度才換：起步 30 km/h（740 Hz −2 dB 對 242 Hz −11 dB）與 45 km/h（原本沒有）；其他照舊。煞車那段兩種都量得到的五個速度（9–68 km/h）音一致，追線讀的整體大小平均高 1.7 dB，所以寫進去的 `level` 減 1.7 dB；30 km/h 再壓到和 664 最響的循環（起步 6 km/h，−15.4 LUFS）一樣響。

錄音每個時刻的速度在命令列給（`秒:km/h`，之間連直線）：從馬達自己的基頻讀（`--fundamental` 每半秒印一次；它的 2、4、8、12 倍音一直跟著速度，煞車那段從 58 Hz 直線降到 48.6 秒停車），乘上每 Hz 1.49 km/h（推估：313 系的齒輪比約 6.5、車輪約 860 mm，基頻當作馬達每秒轉數）。

| 錄音（`.ogg`） | 速度（秒:km/h） | 用在 |
| --- | --- | --- |
| `313-3k_go-top`（發車→最高速，41 秒） | 3.2:0、14.75:42.8、21:52.9、30:73.8、35:83.4、40:90.9 | `run-motor-power-*.caf` |
| `313-3k_top-stop`（最高速→停車，52 秒） | 0.5:86.4、48.6:0 | `run-motor-brake-*.caf` |

```sh
python3 -I tools/audio/measure_motor_sound.py --fundamental 313-3k_go-top.ogg
python3 -I tools/audio/measure_motor_sound.py 313-3k_go-top.ogg 3.2:0 14.75:42.8 21:52.9 30:73.8 35:83.4 40:90.9
python3 -I tools/audio/measure_motor_sound.py 313-3k_top-stop.ogg 0.5:86.4 48.6:0
python3 -I tools/audio/measure_motor_sound.py --track 313-3k_go-top.ogg 3.2:0 14.75:42.8 21:52.9 30:73.8 35:83.4 40:90.9
python3 -I tools/audio/measure_motor_sound.py --track 313-3k_top-stop.ogg 0.5:86.4 48.6:0
```

資料來源頁的「聲音」多了一筆（`DataSourceCredits` 的 `motorSound`）。

板橋那段是 CC BY 3.0：遊戲的資料來源頁（`DataSourceCredits` 的「聲音」）寫明錄音者、標題、授權與連結，並說明遊戲的聲音是照它重新合成的。研究文件 §7.2 列的 OtoLogic 與 Freesound 在這個環境打不開（403），維基共享資源的原檔一直回 429，所以改用這三段。

雨聲、颱風與雷聲（決策 346）也一樣：只取錄音的數字，錄音本身不提交、不打包。雨與颱風用同一支 `measure_running_spectrum.py` 量（結果在 `WEATHER_SPECTRA`）；雷聲用 `measure_thunder.py`：給每聲雷開始的秒數與之前一段沒有雷的雨，量雷聲第一秒與 2 到 10 秒後的隆隆聲各自高出雨聲多少（三分之一八度，每 0.25 秒一窗），以及每秒最大的那 0.25 秒照直線消失的速度（結果在 `THUNDER`）。雨聲每半秒起伏的大小與快慢（`WEATHER_SWING`）是同樣的錄音每半秒的音量算的標準差與自相關。量的錄音都是吳燦政（Wu, Tsan-Cheng）錄的、CC BY 3.0，都在 radio aporee ::: maps：

| 錄音 | 量的段落 | 用在 |
| --- | --- | --- |
| [富陽自然生態公園, 大安區,Taipei City - Rain and Thunder](https://archive.org/details/aporee_28503_32842)（2015-07-04，`SoundMap201507044.mp3`） | 0–219 秒（全段） | `rain-steady.caf`，三段的平均 |
| [Taipei Railway Workshop, Taiwan - Thunderstorm](https://archive.org/details/aporee_24967_28963)（2014-09-24，臺北機廠，`SoundMap201409241.mp3`） | 0–80 秒（之後打雷） | 同上 |
| [大仁街, Tamsui District - Rain and Thunder](https://archive.org/details/aporee_27593_31908)（2015-04-21，`SoundMap201504211.mp3`） | 雨 0–74 秒；雷 75.4 秒起（雨 0–74 秒） | 同上；`thunder.caf` |
| [No.20, Daren St., Tamsui Dist., New Taipei City - typhoon](https://archive.org/details/aporee_29264_34673)（2015-09-28，`soundmap201509281.mp3`） | 0–268 秒（全段） | `rain-typhoon.caf` |
| [敦安公園, 大安區, Taipei City - Thunder sound](https://archive.org/details/aporee_28950_33339)（2015-07-23，`SoundMap2015072319.mp3`） | 雷 31.9 秒起（雨 18–23 秒） | `thunder.caf`，三聲的平均 |
| [松山文創園區,Taipei City - Thunder](https://archive.org/details/aporee_33407_38419)（2016-09-09，`soundmap201609091.mp3`） | 雷 46.2 秒起（雨 10–38 秒） | 同上 |

```sh
python3 -I tools/audio/measure_running_spectrum.py SoundMap201507044.mp3 0 219 SoundMap201409241.mp3 0 80 SoundMap201504211.mp3 0 74
python3 -I tools/audio/measure_running_spectrum.py soundmap201509281.mp3 0 268
python3 -I tools/audio/measure_thunder.py SoundMap201504211.mp3 75.4 0 74 SoundMap2015072319.mp3 31.9 18 23 soundmap201609091.mp3 46.2 10 38
```

資料來源頁的「聲音」多了一筆（`DataSourceCredits` 的 `weatherSound`），寫六段的標題、錄音者、授權與連結。

主題曲 64 小節、3/4 拍、150 bpm，3,686,400 個取樣，是 64 個取樣的整數倍（57,600 個），所以 CAF 結尾沒有補零；`sampled_loop()` 會檢查這一點。冬季曲 56 小節、120 bpm，5,376,000 個取樣（84,000 個），雖然只播一遍，`sampled_once()` 一樣檢查。改節奏或長度時，要保持這個條件，否則循環會有短暫的空隙。行駛聲每段 384,000 個取樣（8 秒；柴油的怠轉 192,000 個，4 秒），雨聲 8 秒、颱風 12 秒、雷聲 10 秒，也都是整數倍；而且從零點附近開始：IMA4 的封包從靜音解起，離零點開始的循環每一圈都會「喀」一聲。

## 駕駛室與軌道環境音效包（決策 1180）

`TRAIN-SIM-AUDIO-PACK` 在不動既有 15 個電聯車馬達聲、3 個柴油引擎聲、既有行駛聲與配樂下，補齊 8 個聲音（7 個程式合成 + 1 個作者自有錄音轉檔）：

| 檔名 | 類型 | 說明 |
| --- | --- | --- |
| `notch-click.wav` | `sound` | 手動駕駛電門／軔機切換段位喀噠聲（雙棘爪金屬敲擊 + 桿身模態） |
| `air-brake.wav` | `sound` | 手動駕駛進軔排氣嘶聲（含微弱 1470 Hz 閥笛） |
| `brake-release.wav` | `sound` | 手動駕駛鬆軔排氣嘶聲（高頻較亮、快速消散） |
| `run-bridge.caf` | `running` | 過鐵橋低頻轟鳴循環（4 秒 = 192,000 取樣，73% 能量在 250 Hz 以下，疊加鋼梁模態） |
| `passing-wind.wav` | `sound` | 對向會車氣動風壓與車身風切（非對稱車頭正負壓波 + 都卜勒亮度滑落） |
| `door-lock.wav` | `sound` | 跟車停站發車前關門鎖聲（雙段鎖舌敲擊，1.5 kHz 以上衰減） |
| `rain-cab.caf` | `weather` | 駕駛室雨聲循環（8 秒 = 384,000 取樣，高頻被車頂與擋風玻璃隔音，集中 250 Hz–1.5 kHz） |
| `crowd-murmur.caf` | `ambience` | 車站月台背景人聲循環（15.5 秒 = 744,000 取樣，作者既有創作轉為 48 kHz 無縫 IMA4 循環） |

只重新產出這 8 個檔並更新 `manifest.json`（不改動其餘 69 個既有檔案）：

```sh
python3 tools/audio/make_game_audio.py --pack-1180 RailwayGameApp/Resources/Audio
```

## 五語系車內廣播共用音庫（決策 1228）

車內廣播共用片語音庫獨立放在 `Sources/GamePresentation/Resources/CabAnnouncer/`（不混入 `make_game_audio.py` 管理的 `RailwayGameApp/Resources/Audio/`），由 `Package.swift` 以 `.copy("Resources/CabAnnouncer")` 打包進 `GamePresentation` 資源 bundle（`Bundle.module`），讓 Linux／macOS SwiftPM 測試與 iOS App 共用同一份 87 個音檔（總計 1,442,737 bytes，約 1.376 MB）。

- **統一規格**：AAC（`.m4a`）、單聲道（1 ch）、24,000 Hz、64 kbps，有效語音 RMS 正規化至 −15.0 dB（±1.5 dB）並以 −1.5 dBTP 真峰值限制（參考 `loudnorm=I=-16:TP=-1.5:LRA=7`）。
- **播放與 PA 濾波**：`CabAnnouncerSpeaker` 以單一 `AVAudioEngine` + `AVAudioPlayerNode` 共用匯流排（48 kHz 立體聲）串接 280 Hz 高通濾波 + 3.6 kHz 低通濾波（`AVAudioUnitEQ`）與 12% 濕度小型車廂殘響（`AVAudioUnitReverb`，`.smallRoom`）。
- **授權與來源合規（100% MIT / Apache 2.0 / 作者自有合成語音，零真人聲紋複製、零第三方商標片語、不打包任何模型權重）**：

| 語系 | 檔數 | 總大小 | 合成管線與授權 |
| --- | --: | --: | --- |
| `ja-JP` | 23 | 429,725 B | 作者自有合成語音核心（16 句零商標基礎片語）＋ `Irodori-TTS-v4.1-Small-MF` / `modernbert-ja-310m` / `Semantic-DACVAE-Japanese-32dim`（MIT，7 句補齊片語） |
| `zh-TW` | 17 | 271,343 B | `Qwen3-TTS-12Hz-1.7B-VoiceDesign`（Apache 2.0）＋ `BreezyVoice`（Apache 2.0）＋ `Fun-CosyVoice3-0.5B`（Apache 2.0） |
| `zh-HK` | 17 | 278,141 B | `Fun-CosyVoice3-0.5B`（Apache 2.0）＋ `Qwen3-TTS-12Hz-1.7B-VoiceDesign`（Apache 2.0） |
| `fi-FI` | 14 | 262,118 B | `Chatterbox-Finnish` / `ResembleAI/chatterbox`（MIT）＋ `Qwen3-TTS-12Hz-1.7B-VoiceDesign`（Apache 2.0） |
| `en-US` | 16 | 201,410 B | `chatterbox-turbo`（MIT）＋ `Qwen3-TTS-12Hz-1.7B-VoiceDesign`（Apache 2.0） |

## 3D 環境音景、鐵道事件與旋律工作坊共用音色（決策 1243）

補齊 3D 場景自然地景層、軌道事件細節、天候變體與旋律工作坊多音色取樣，共 **44 個** 100% 作者自有原創資產（零第三方商標與版權依賴、零外部營運商車門提示音），收錄於 `RailwayGameApp/Resources/Audio/` 並登記於 `manifest.json`：

- **環境音景與稀疏點綴（14 個 `.m4a`，48 kHz 立體聲 88 kbps AAC，−22.0 LUFS）**：
  - 6 個 0.25 s 等功率無縫循環音底（`env-coastal-bed.m4a`、`env-mountain-wind.m4a`、`env-countryside-wind.m4a`、`env-valley-birds.m4a`、`env-stream-bed.m4a`、`env-night-crickets.m4a`），依 `BiomeAmbienceSound`（`zone × period`、`mountain` 副風層與山岳／雪國過橋水聲層）於 3D 視角 `≤ 60×` 播放（駕駛室 `0.45×`，雨天／颱風壓低 `-9 dB`；`.metro` 交由既有 `PlatformAmbienceSound`）。
  - 8 個每 `18–45 s` 稀疏觸發的自然點綴（`env-wave-01..03.m4a`、`env-bird-01..04.m4a`、`env-owl-01.m4a`）。
- **3D 鐵道事件與天候補充（15 個 `.m4a`，48 kHz）**：
  - 12 個單聲道（64 kbps）軌道／車體事件：`rail-tunnel-entry.m4a`（進隧道氣壓轟鳴）、`rail-crossing-bell.m4a`（平交道警鈴）、`rail-squeal-ext-01..03.m4a` 與 `rail-squeal-int-01..02.m4a`（車外／車內小半徑彎道輪緣尖嘯）、`rail-turnout-01..02.m4a`（通過道岔）、`rail-compressor.m4a`（停站空壓機）、`rail-air-purge.m4a`（停妥後剎車氣缸排氣）、`rail-stop-settle.m4a`（停穩懸吊回彈）。
  - 3 個天候補充：`rain-cab-light.m4a`（輕雨時駕駛室擋風玻璃細雨循環，暴雨與颱風維持 `rain-cab.caf`），以及 `thunder-02.m4a`、`thunder-03.m4a`（已裁除前導靜音，與 `thunder.caf` 輪播）。
- **旋律工作坊與 1 小節廣播提示音音色取樣（15 個 `.wav`，32 kHz 16-bit 單聲道 PCM，v2 音樂性母帶精修）**：
  - `.stationBell`：`melody-bell-{74,78,82,86,90,93,96}.wav`（雙頻段時變衰減明亮鐘鳴，`damping = 0.12 s`）。
  - `.feltPiano`：`melody-felt-{74,78,82,86,90,93,96}.wav`（多源木質毛氈觸鍵，`damping = 0.14 s`）。
  - `.clockwork`：共用 `melody-bell-{74..96}.wav`，於音符起點混入高通塑形 `melody-clockwork-click.wav`（`mix gain = 0.52`），並套用一階高通 `alpha = 0.86`（makeup `1.15`）、發音期主動彈撥衰減 `active_decay_seconds = 0.24 s` 與快速阻尼 `damping = 0.045 s`，零額外多音取樣；與既有 `.piano`（`melody-piano-{74..96}.wav`）共用 `PlayerMelodySynth.Timbre` 並僅存於裝置端 `UserDefaults`。

## 都會／港灣環境音底與營建施工音效（決策 1652）

補齊 3D `.metro` 都會環境底、港灣／都會水域橋梁層、都會與港灣稀疏點綴及拆除／營建重擊回饋，共 **8 個** 作者自有資產（總容量 `724,969 B`，約 `0.69 MB`），收錄於 `RailwayGameApp/Resources/Audio/` 並登記於 `placed.json` 與 `manifest.json`：

- **都會／港灣環境音景（5 個 `.m4a`，48 kHz 立體聲 90–92 kbps AAC，雙通 `loudnorm` 至 −22.0 ± 0.1 LUFS）**：
  - 2 個 1.5 s 等功率交叉淡化無縫循環音底：`env-urban-bed.m4a`（都會車流空氣底，8.555 s，−22.05 LUFS，`loopSeam = 0.00421`）與 `env-harbor-bed.m4a`（港灣水岸浪湧底，18.155 s，−22.05 LUFS，`loopSeam = 0.00967`），支援 `.metro` 啟用主環境底、於 120 m 月台人聲範圍內自動平順閃避最高 −6 dB，並於港灣地名或都會跨水橋梁切換／疊加港灣層。
  - 3 個每 `18–45 s` 稀疏觸發點綴：`env-urban-accent-01.m4a`（遠距都會車輛通過，3.044 s，−22.02 LUFS）、`env-urban-accent-02.m4a`（都會風流與街廓空氣，4.640 s，−22.04 LUFS）、`env-harbor-accent-01.m4a`（港灣碼頭索具風鳴，4.840 s，−22.06 LUFS）。
- **營建／拆除／重型放置短音效（3 個 `.wav`，48 kHz 16-bit 單聲道 PCM，峰值限制 −3.5 dBFS，裁淨首尾靜音）**：
  - `works-demolish.wav`（建築／車站／站內商業／貨運場拆除崩落，1.887 s）、`works-dismantle.wav`（軌道／月台／道路拆除敲擊，0.437 s）、`works-heavy-place.wav`（貨運場／真實線機廠／道路鋪設沉穩落地，0.478 s）。



