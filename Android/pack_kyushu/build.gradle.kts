// Decision 2232: Google Play Asset Delivery on-demand asset pack for Kyushu-Yamaguchi
// (carries scene3d/kyushu_pack.m3da, scene3d/kyushu_anchors.json, and mappacks/fukuoka*/*.pmtiles).
plugins {
    id("com.android.asset-pack")
}

assetPack {
    packName.set("pack_kyushu")
    dynamicDelivery {
        deliveryType.set("on-demand")
    }
}
