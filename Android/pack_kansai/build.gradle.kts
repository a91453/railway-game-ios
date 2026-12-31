// Decision 2232: Google Play Asset Delivery on-demand asset pack for Kansai
// (carries scene3d/kansai_pack.m3da, scene3d/kansai_anchors.json, and mappacks/kansai*/*.pmtiles).
plugins {
    id("com.android.asset-pack")
}

assetPack {
    packName.set("pack_kansai")
    dynamicDelivery {
        deliveryType.set("on-demand")
    }
}
