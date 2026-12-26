// Decision 2232: Google Play Asset Delivery on-demand asset pack for Hong Kong
// (carries scene3d/hongKong_pack.m3da, scene3d/hongKong_anchors.json, and mappacks/hongkong/*.pmtiles).
plugins {
    id("com.android.asset-pack")
}

assetPack {
    packName.set("pack_hongkong")
    dynamicDelivery {
        deliveryType.set("on-demand")
    }
}
