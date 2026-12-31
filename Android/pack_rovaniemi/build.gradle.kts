// Decision 2232: Google Play Asset Delivery on-demand asset pack for Rovaniemi
// (carries scene3d/rovaniemi_pack.m3da, scene3d/rovaniemi_anchors.json, and mappacks/rovaniemi/*.pmtiles).
plugins {
    id("com.android.asset-pack")
}

assetPack {
    packName.set("pack_rovaniemi")
    dynamicDelivery {
        deliveryType.set("on-demand")
    }
}
