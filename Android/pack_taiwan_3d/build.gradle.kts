// Decision 2287: Google Play Asset Delivery install-time asset pack for Taiwan's 3D landmarks and trains
// (carries scene3d/taipeiNorth_* and scene3d/taiwanSouth_*, each a _pack.m3da and its _anchors.json).
// It comes with the game itself and is read through the AssetManager: it has no folder of its own.
plugins {
    id("com.android.asset-pack")
}

assetPack {
    packName.set("pack_taiwan_3d")
    dynamicDelivery {
        deliveryType.set("install-time")
    }
}
