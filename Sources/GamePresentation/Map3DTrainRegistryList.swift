// Decision 782: every registered train (``Map3DTrainRegistration``), one
// line each. A new train adds its line at the end and changes nothing
// else in this file: `.gitattributes` merges it with `merge=union`, so two
// trains added on two branches keep both lines instead of conflicting.
// `Map3DTrainRegistryTests` checks the list against the registrations in
// the sources and their lock files.
extension Map3DTrainRegistry {
    static let trains: [Map3DTrainRegistration] = [
        Map3DMTRAirportLine.registration,
        Map3DMTRUrbanLine.registration,
        Map3DFreightWagons.registration,
        Map3DMTRTuenMaLine.registration,
        Map3DMTRSouthIslandLine.registration,
        Map3DMTRDisneylandLine.registration,
        Map3DMTREastRailLine.registration,
        Map3DFinlandSr2.registration,
        Map3DFukuokaAirportLine.registration,
        Map3DFukuokaKaizukaLine.registration,
        Map3DFukuokaNanakumaLine.registration,
        Map3DFinlandSr3.registration,
        Map3DFinlandSleeper.registration,
        Map3DEMU100.registration,
        Map3DGuidedMonorail.registration,
        Map3DGuidedMaglev.registration,
        Map3DGuidedSkyrail.registration,
        Map3DHKPeakTram.registration,
        Map3DSteamCoach.registration,
        Map3DKeikyuNew1000.registration,
        Map3DKyushuN700.registration,
        Map3DN700S.registration,
        Map3DSeries700.registration,
        Map3DKyushu800.registration,
        Map3DN700ST.registration,
        Map3DN700SKamome.registration,
        Map3DKyushu885.registration,
        Map3DKyushu787.registration,
        Map3DKumamotoTram.registration,
        Map3DNagasakiTram.registration,
        Map3DKagoshimaTram.registration,
        Map3DKyushuTamatebako.registration,
        Map3DKyushuYufuinNoMori.registration,
        Map3DKyushuAsoboy.registration,
        Map3DKyushu815.registration,
        Map3DKyushu883.registration,
        Map3DKyushuKiha185.registration,
        Map3DKyushuKiha200.registration,
        Map3DJRWest223.registration,
        Map3DHankyu2300.registration,
        Map3DOsakaMetro30000.registration,
    ]
}
