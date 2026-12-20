import Foundation

extension StationKitBuilder {
    mutating func commercialBuilding(_ part: Map3DCommercialKit.Part) {
        switch part {
        case .departmentStore:
            // 1F-2F Podium with dark plinth, arcade colonnade and warm display windows
            box(0, 0, 0, 19, 23, 7.0, Self.commWarmWhite)
            box(0, 0, 0, 19.4, 23.4, 0.45, Self.commDarkRoof)
            pane(9.55, 0.45, -5.5, 6.0, 3.2)
            pane(9.55, 0.45, 5.5, 6.0, 3.2)
            for pz: Float in [-10, -5, 0, 5, 10] {
                box(9.6, 0.45, pz, 0.45, 0.45, 6.5, Self.commConcrete)
            }
            pane(9.55, 0.45, 0, 3.6, 3.2)
            commAwning(10.6, 4.2, 0, length: 2.5, width: 9.0, rise: 0.25, color: Self.commBlue)
            for pz: Float in [-4, 4] {
                beam(Map3DPoint(9.7, 5.8, pz), Map3DPoint(11.8, 4.4, pz), 0.06, Self.steel)
            }

            // 3F-5F Main shopping block with architectural sunshade fins
            box(-0.5, 7.0, 0, 16.5, 20.5, 9.0, Map3DPalette.tileWhite)
            for i in -8...8 {
                box(7.85, 7.5, Float(i) * 1.1, 0.22, 0.08, 8.0, Map3DPalette.counters[0])
            }
            commWindowBand(-0.5, 7.2, 0, length: 16.5, width: 20.5, floors: 3, bays: 5, frameColor: Self.commDark, glassColor: Self.commDarkGlass)

            // Rooftop terrace, parapet, water tank and LED billboard
            box(-0.5, 16.0, 0, 16.8, 20.8, 0.4, Self.commConcrete)
            box(-0.5, 16.4, 0, 16.2, 20.2, 0.65, Map3DPalette.roof)
            box(5.5, 16.4, 0, 0.08, 14.0, 1.0, Self.glass)
            box(-3.5, 16.4, 4.5, 5.0, 6.5, 3.2, Self.commConcrete)
            commWaterTank(-3.5, 16.4, -4.5, radius: 1.1, height: 1.6)
            box(6.2, 16.4, -7.0, 0.35, 6.0, 3.5, Self.steel)
            box(6.4, 16.6, -7.0, 0.05, 5.6, 3.1, Self.commYellow)

        case .cinema:
            box(0, 0, 0, 17, 15, 12, Self.commWarmWhite)
            box(8.55, 0, 0, 0.45, 9.0, 14.5, Self.commCyan)
            box(8.65, 0, 0, 0.55, 5.0, 16.0, Self.commRed)
            box(8.75, 0, 0, 0.65, 2.2, 17.2, Self.commYellow)

            box(10.0, 4.2, 0, 3.2, 11.0, 0.55, Self.commDarkRoof)
            box(10.0, 4.0, 0, 3.0, 10.6, 0.15, Self.commWarmGlow)
            beam(Map3DPoint(8.8, 8.5, -4.5), Map3DPoint(11.2, 4.7, -4.5), 0.08, Self.steel)
            beam(Map3DPoint(8.8, 8.5, 4.5), Map3DPoint(11.2, 4.7, 4.5), 0.08, Self.steel)

            box(10.2, 7.5, 0, 0.45, 0.85, 7.5, Self.commCrimson)
            box(10.45, 7.8, 0, 0.10, 0.65, 6.8, Self.commWarmGlow)

            for pz: Float in [-3.8, 0, 3.8] {
                box(8.6, 1.2, pz, 0.18, 1.8, 2.4, Self.commDarkRoof)
                let posterColor = pz < -1 ? Self.commBlue : pz > 1 ? Self.commMint : Self.commRed
                box(8.7, 1.35, pz, 0.05, 1.5, 2.1, posterColor)
            }

            box(9.2, 0, 0, 1.6, 2.4, 2.6, Self.commDarkWood)
            pane(9.95, 1.1, 0, 1.8, 1.3)
            box(0, 12.0, 0, 17.5, 15.5, 0.35, Map3DPalette.roof)

        case .supermarket:
            break // The studio's (Map3DCommercialWave2, decision 1669).

        case .cornerOffice:
            break // The studio's (Map3DCommercialPilot, decision 1393).

        case .yellowCafe:
            break // The studio's (Map3DCommercialWave2, decision 1669).

        case .gasStation:
            break // The studio's (Map3DCommercialWave2, decision 1669).

        case .parkingGarage:
            box(0, 0, 0, 18, 16, 9.5, Self.commConcrete)
            for floor in 0..<3 {
                let fy: Float = 0.5 + Float(floor) * 3.0
                box(0, fy, 0, 18.2, 16.2, 0.9, Self.steel)
                for sx: Float in [-8.5, 0, 8.5] {
                    for sz: Float in [-7.5, 7.5] {
                        box(sx, fy, sz, 0.8, 0.8, 3.0, Self.commConcrete)
                    }
                }
            }
            box(9.2, 0, 2.5, 0.45, 0.45, 1.2, Self.commYellow)
            pane(9.05, 1.5, 4.5, 2.0, 1.2)
            box(9.2, 0.85, 0.8, 0.08, 2.6, 0.15, Self.commRed)
            stairs(-8.5, 0, -8.5, run: 6.0, width: 3.2, rise: 3.0)
            for pz: Float in [-6.0, 6.0] {
                cylinder(0, 9.5, pz, radius: 0.08, height: 3.2, color: Self.steel, sides: 6)
                box(0, 12.6, pz, 0.65, 0.35, 0.2, Self.commWarmGlow)
            }

        case .commercialHotel:
            box(0, 0, 0, 15, 14, 16, Self.commWarmWhite)
            box(0, 0, 0, 15.4, 14.4, 0.45, Self.commDarkRoof)
            pane(7.55, 0.45, 0, 9.5, 3.4)

            box(9.6, 3.8, 0, 4.0, 10.0, 0.45, Self.commDarkRoof)
            for pz: Float in [-4.2, 4.2] {
                box(11.2, 0, pz, 0.45, 0.45, 3.8, Self.commChrome)
            }

            commWindowBand(0, 4.2, 0, length: 15, width: 14, floors: 3, bays: 4, frameColor: Self.commDark, glassColor: Self.glass)
            box(0, 16.0, 0, 15.6, 14.6, 0.65, Self.commConcrete)
            box(5.0, 16.65, 0, 0.35, 8.5, 1.8, Self.commBlue)
            box(5.2, 16.85, 0, 0.05, 8.0, 1.4, Self.commWarmGlow)
            commWaterTank(-3.5, 16.65, 3.0, radius: 0.95, height: 1.4)

        case .bankBranch:
            break // The studio's (Map3DCommercialPilot, decision 1393).

        case .stackedShopHouse:
            break // The studio's (Map3DCommercialWave2, decision 1669).

        case .warehouseStore:
            box(0, 0, 0, 18, 22, 8.5, Self.commConcrete)
            box(0, 6.5, 0, 18.4, 22.4, 1.8, Self.commBlue)
            box(9.25, 7.1, 0, 0.05, 14.0, 0.9, Self.commRed)

            pane(9.05, 0.45, 4.5, 8.5, 4.8)
            commAwning(10.2, 5.2, 4.5, length: 2.4, width: 10.0, rise: 0.35, color: Self.commBlue)

            box(9.05, 0.85, -6.5, 0.15, 5.5, 3.8, Map3DPalette.tankStand)
            box(9.8, 0, -6.5, 1.8, 6.5, 0.85, Self.commConcrete)

            box(0, 8.5, 0, 18.5, 22.5, 0.35, Map3DPalette.roof)
            cylinder(-4.0, 8.85, 4.0, radius: 1.2, height: 1.2, color: Self.steel, sides: 8)
            cylinder(-4.0, 8.85, -4.0, radius: 1.2, height: 1.2, color: Self.steel, sides: 8)

        case .metroEntrance:
            break // The studio's (Map3DCommercialPilot, decision 1393).

        default:
            break
        }
    }
}
