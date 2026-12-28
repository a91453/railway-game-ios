# 3D 地圖的街道車輛

`pack_street_vehicles.py` 在建置時把 `Sources/Map3DMeshData/` 的車輛模型打包成
`street/vehicles.bin`（`app/build.gradle.kts` 的 `streetVehicleMeshes`），倉庫裡不放第二份。
規則與出處見決策 2335。

## `buses.bin`

低地板公車、遊覽車、中型巴士在 iOS 是 Swift 程式碼一塊一塊蓋出來的，沒有編碼好的模型檔可讀，
所以把它們蓋出來的樣子存成這個檔。那三款公車的 Swift 改了，就重新匯出一次：把下面這段暫時放進
`Tests/GamePresentationStandaloneTests/`，跑
`BUSES_OUT=<輸出檔> swift test --filter ExportStreetBuses`，用輸出檔換掉 `buses.bin`，再刪掉它。

```swift
import Foundation
@testable import GamePresentation
import XCTest

final class ExportStreetBuses: XCTestCase {
    func testExport() throws {
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["BUSES_OUT"])
        var out = Data()
        func u16(_ n: Int) { out.append(UInt8(n & 255)); out.append(UInt8(n >> 8 & 255)) }
        func u32(_ n: UInt32) { for shift: UInt32 in [0, 8, 16, 24] { out.append(UInt8(n >> shift & 255)) } }
        for (name, model) in [
            ("bus-low-floor", Map3DLowFloorBus.routeModel()), ("bus-coach", Map3DCoachBus.model()), ("bus-midi", Map3DMidiBus.model()),
        ] {
            var paints: [[UInt32]] = [], points: [[Int]] = [], index: [[Int]: Int] = [:], faces: [(Int, Int, Int, Int)] = []
            for start in stride(from: 0, to: model.vertices.count, by: 3) {
                let corners = Array(model.vertices[start..<start + 3])
                let paint = [corners[0].color, corners[0].glows ? 1 : 0]
                let painted = paints.firstIndex(of: paint) ?? { paints.append(paint); return paints.count - 1 }()
                let at = corners.map { corner -> Int in
                    let point = [corner.x, corner.y, corner.z].map { Int(($0 * 1000).rounded()) }
                    if let known = index[point] { return known }
                    points.append(point)
                    index[point] = points.count - 1
                    return points.count - 1
                }
                if Set(at).count == 3 { faces.append((at[0], at[1], at[2], painted)) }
            }
            out.append(UInt8(name.utf8.count))
            out.append(contentsOf: name.utf8)
            out.append(UInt8(paints.count))
            for paint in paints { u32(paint[0]); out.append(UInt8(paint[1])) }
            u16(points.count)
            for point in points { for n in point { u16(Int(UInt16(bitPattern: Int16(n)))) } }
            u16(faces.count)
            for face in faces { u16(face.0); u16(face.1); u16(face.2); out.append(UInt8(face.3)) }
        }
        try out.write(to: URL(fileURLWithPath: path))
    }
}
```
