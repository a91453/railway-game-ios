// Decision 1944: what VoiceOver reads on the 3D map where the picture alone
// said it: the driving panel's speed (its limit and going over it were
// drawn, not read) and the map itself.

extension ManualDrive.Reading {
    /// The name of the driving panel's speed figure.
    public static func speedTitle(in language: DisplayLanguage) -> String {
        language.text("Speed", "時速")
    }

    /// The figure with what is drawn round it: "82 km/h, limit 75 km/h,
    /// over the limit" (the limit's sign, the figure turned red).
    public func speedValue(in language: DisplayLanguage) -> String {
        var text = "\(speed) km/h"
        if let limit { text += language.text(", limit \(limit) km/h", "，限速 \(limit) km/h") }
        if isOverspeed { text += language.text(", over the limit", "，已超速") }
        return text
    }
}

extension Map3DFollow {
    /// The 3D map's own name: "3D Map", with the place under the camera
    /// when there is one ("3D Map, Current location: Zuoying").
    public static func mapLabel(place: CurrentPlaceName?, in language: DisplayLanguage) -> String {
        let title = language.text("3D Map", "3D 地圖")
        guard let place else { return title }
        return title + language.text(", ", "，") + place.accessibilityLabel(in: language)
    }
}
