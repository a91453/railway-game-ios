# OCEAN-PARK-LOOK 交接（決策 1113）

2026-12-03，雲端工作串「讓香港海洋公園更像樣」，分支 `claude/project-thread-7gnxzn`。

做完的：海洋劇場、水上樂園九條滑梯、小型雲霄飛車、海盜船、兩座旋轉鞦韆、轉轉車、旋轉木馬，八件登錄地標；
園內 12 層以下的建物改成園區的白、淺藍牆與藍、青、紅頂，大館銀灰頂。細節在 `docs/decisions/1113.md`。

重產：`python3 -I tools/landmarks/ocean_park_dress.py --out <dir> --swift Sources/GamePresentation/Map3DOceanParkRidesMesh.swift --registrations Sources/GamePresentation/Map3DOceanParkRides.swift`，
再 `LANDMARK_LOCKS_WRITE=1 swift test --skip-build --filter 'Map3DLandmarkRegistryTests.testEveryRegisteredLandmarkIsAsLocked'` 重寫鎖。

## 留下來的

1. **會動**：旋轉鞦韆、轉轉車、旋轉木馬、海盜船都靜止。決策 1110 的轉動元件可以接（輪子那種繞軸轉）；
   海盜船要擺動、轉轉車要兩軸，元件得加。
2. **高度是估的**：OSM 沒有這些設施的高度，照片估（鞦韆 9／14 m、轉轉車 17.5 m、滑梯起點 11 m）。
3. **其他設施**：越礦飛車、急流、極地館、熊貓館等仍是城市建物畫法（只換配色）。工作室可以照 OSM 輪廓做。
4. **審查**：這八件由程式產生，還沒有另一家 AI 對照片審（model-look §4 新建築要兩輪）。總覽圖在素材庫
   `game-art-previews/docs/art/hk-ocean-park-rides-2026-12/revision-1/`。
5. **滑梯急彎**：管子在很急的彎摺到，從上面看得到 0.31 m² 管內面（`landmark_check.py` 上限 0.25）。
6. **實機畫面**：Linux 只驗了擺放、規則、預覽圖；Simulator 與實機的樣子要看 TestFlight。
