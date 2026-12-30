extension GameWorld {
    /// The ID the next line opened will have (decision 2452): not one more
    /// than the largest there is, where the last lines were removed.
    public var nextLineIDPreview: LineID { LineID(rawValue: lineIDsHandedOut) }
}
