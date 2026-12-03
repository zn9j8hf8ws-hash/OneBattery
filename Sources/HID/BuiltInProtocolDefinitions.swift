import Foundation

enum BuiltInProtocolDefinitions {
    static let vgnF1 = ProtocolDeviceDefinition(
        id: "vgn-f1-compx17",
        adapter: .compx17,
        name: "VGN F1",
        kind: .mouse,
        verificationLevel: .A,
        match: ProtocolDeviceMatch(
            vendorId: "3554",
            productId: "F503",
            usagePage: "FF05",
            usage: nil,
            inputBytes: 17,
            outputBytes: 17,
            productNameContains: "VGN"),
        evidenceReference: "Resources/fixtures/vgn_f1.json; local hardware 2026-11-19",
        unverified: ["充电边界的完整验证", "休眠与唤醒行为", "厂商软件共存"])

    static let mchoseK99 = ProtocolDeviceDefinition(
        id: "mchose-k99-v3-glw",
        adapter: .mchoseGLW,
        name: "MCHOSE K99 V3",
        kind: .keyboard,
        verificationLevel: .A,
        match: ProtocolDeviceMatch(
            vendorId: "3837",
            productId: "3033",
            usagePage: "0001",
            usage: "0000",
            inputBytes: 64,
            outputBytes: 64,
            productNameContains: "K99"),
        evidenceReference: "Resources/fixtures/k99_v3.json; local hardware 2026-11-19",
        unverified: ["满电与充电映射", "睡眠响应", "厂商软件共存"])

    static let aulaV9Pro = ProtocolDeviceDefinition(
        id: "aula-v9pro-mouse",
        adapter: .aulaMouse,
        name: "AULA V9Pro+",
        kind: .mouse,
        verificationLevel: .C,
        match: ProtocolDeviceMatch(
            vendorId: "320F",
            productId: "22BA",
            usagePage: "FF1C",
            usage: "0092",
            inputBytes: 64,
            outputBytes: 64,
            productNameContains: "AULA-V9Pro+"),
        evidenceReference: "MyFinder AULA protocol evidence and synthetic fixture",
        unverified: ["目标实机读取", "休眠与唤醒", "厂商软件共存"])

    static let g3mPro = ProtocolDeviceDefinition(
        id: "hecate-g3m-pro",
        adapter: .g3m,
        name: "HECATE G3M PRO",
        kind: .mouse,
        verificationLevel: .C,
        match: ProtocolDeviceMatch(
            vendorId: "320F",
            productId: "706E",
            usagePage: "FF1C",
            usage: "0092",
            inputBytes: 64,
            outputBytes: 64,
            productNameContains: "G3M"),
        evidenceReference: "MyFinder HECATE G3M protocol evidence",
        unverified: ["目标实机读取", "充电状态", "休眠与唤醒"])

    static let vgnDragonfly3 = ProtocolDeviceDefinition(
        id: "vgn-dragonfly3-se",
        adapter: .vgnDragonfly3,
        name: "VGN Dragonfly3 SE",
        kind: .mouse,
        verificationLevel: .C,
        match: ProtocolDeviceMatch(
            vendorId: "391D",
            productId: "1A01",
            usagePage: "FF01",
            usage: "0010",
            inputBytes: 64,
            outputBytes: 64,
            productNameContains: nil),
        evidenceReference: "VGN HUB-derived Dragonfly3 protocol notes",
        unverified: ["目标实机读取", "充电状态", "冷启动"])

    static let flydigiApex5 = ProtocolDeviceDefinition(
        id: "flydigi-apex5",
        adapter: .flydigi,
        name: "Flydigi APEX5",
        kind: .gamepad,
        verificationLevel: .C,
        match: ProtocolDeviceMatch(
            vendorId: "37D7",
            productId: "2501",
            usagePage: "FFA0",
            usage: "0001",
            inputBytes: 32,
            outputBytes: 32,
            productNameContains: "APEX5"),
        evidenceReference: "MyFinder Flydigi APEX5 protocol evidence",
        unverified: ["目标实机读取", "充电状态", "厂商软件共存"])

    static let deluxM900 = ProtocolDeviceDefinition(
        id: "delux-gh8k-m900",
        adapter: .delux17,
        name: "DELUX GH8K / M900 Ultra",
        kind: .mouse,
        verificationLevel: .C,
        match: ProtocolDeviceMatch(
            vendorId: "3554",
            productId: "FB26",
            usagePage: "FF02",
            usage: "0002",
            inputBytes: 17,
            outputBytes: 17,
            productNameContains: nil),
        evidenceReference: "MyFinder DELUX GH8K/M900 protocol evidence",
        unverified: ["目标实机读取", "充电字段含义", "冷启动"])

    static let weikavNut75 = ProtocolDeviceDefinition(
        id: "weikav-nut75",
        adapter: .weikavNut75,
        name: "WEIKAV NUT75",
        kind: .keyboard,
        verificationLevel: .C,
        match: ProtocolDeviceMatch(
            vendorId: "0C45",
            productId: "FEF9",
            usagePage: "FF60",
            usage: "0061",
            inputBytes: 64,
            outputBytes: 64,
            productNameContains: "NUT75 2.4G"),
        evidenceReference: "MyFinder WEIKAV NUT75 protocol notes",
        unverified: ["目标实机读取", "充电状态", "休眠响应"])

    static let razerFeature = ProtocolDeviceDefinition(
        id: "razer-feature-family",
        adapter: .razerFeature,
        name: "Razer device",
        kind: .mouse,
        verificationLevel: .C,
        match: ProtocolDeviceMatch(
            vendorId: "1532",
            productId: "*",
            featureBytes: 91),
        evidenceReference: "BatteryHub Rust razer.rs and OpenRazer protocol facts",
        unverified: ["具体型号覆盖", "目标实机读取", "Synapse 共存", "休眠响应"])

    static let hyperXCloudIIPrimary = ProtocolDeviceDefinition(
        id: "hyperx-cloud2-0696",
        adapter: .hyperXCloudII,
        name: "HyperX Cloud II Wireless",
        kind: .headphone,
        verificationLevel: .C,
        match: ProtocolDeviceMatch(
            vendorId: "03F0",
            productId: "0696",
            usagePage: "FF90",
            usage: "0303",
            inputBytes: 20,
            outputBytes: 52),
        evidenceReference: "MyFinder hyperx.py / HeadsetControl protocol facts",
        unverified: ["macOS 实机读取", "休眠与重连", "厂商软件共存"],
        mergeGroup: "hyperx-cloud2")

    static let hyperXCloudIIAlternate = ProtocolDeviceDefinition(
        id: "hyperx-cloud2-018b",
        adapter: .hyperXCloudII,
        name: "HyperX Cloud II Wireless",
        kind: .headphone,
        verificationLevel: .C,
        match: ProtocolDeviceMatch(
            vendorId: "03F0",
            productId: "018B",
            usagePage: "FF90",
            usage: "0303",
            inputBytes: 20,
            outputBytes: 52),
        evidenceReference: "MyFinder hyperx.py / HeadsetControl protocol facts",
        unverified: ["macOS 实机读取", "休眠与重连", "厂商软件共存"],
        mergeGroup: "hyperx-cloud2")

    static let hyperXCloudIII05B7 = ProtocolDeviceDefinition(
        id: "hyperx-cloud3-05b7",
        adapter: .hyperXCloudIII,
        name: "HyperX Cloud III Wireless",
        kind: .headphone,
        verificationLevel: .C,
        match: ProtocolDeviceMatch(
            vendorId: "03F0",
            productId: "05B7",
            usagePage: "FF13",
            usage: "0001",
            inputBytes: 64,
            outputBytes: 62),
        evidenceReference: "MyFinder hyperx_cloud3.py / HyperHeadset protocol facts",
        unverified: ["macOS 实机读取", "休眠与重连", "厂商软件共存"],
        mergeGroup: "hyperx-cloud3")

    static let hyperXCloudIII0C9D = ProtocolDeviceDefinition(
        id: "hyperx-cloud3-0c9d",
        adapter: .hyperXCloudIII,
        name: "HyperX Cloud III Wireless",
        kind: .headphone,
        verificationLevel: .C,
        match: ProtocolDeviceMatch(
            vendorId: "03F0",
            productId: "0C9D",
            usagePage: "FF13",
            usage: "0001",
            inputBytes: 64,
            outputBytes: 62),
        evidenceReference: "MyFinder hyperx_cloud3.py / HyperHeadset protocol facts",
        unverified: ["macOS 实机读取", "休眠与重连", "厂商软件共存"],
        mergeGroup: "hyperx-cloud3")

    static let hyperXCloudIII0FCC = ProtocolDeviceDefinition(
        id: "hyperx-cloud3-0fcc",
        adapter: .hyperXCloudIII,
        name: "HyperX Cloud III Wireless",
        kind: .headphone,
        verificationLevel: .C,
        match: ProtocolDeviceMatch(
            vendorId: "03F0",
            productId: "0FCC",
            usagePage: "FF13",
            usage: "0001",
            inputBytes: 64,
            outputBytes: 62),
        evidenceReference: "MyFinder hyperx_cloud3.py / HyperHeadset protocol facts",
        unverified: ["macOS 实机读取", "休眠与重连", "厂商软件共存"],
        mergeGroup: "hyperx-cloud3")

    static let hyperXCloudIICorePrimary = ProtocolDeviceDefinition(
        id: "hyperx-cloud2-core-0995",
        adapter: .hyperXCloudIII,
        name: "HyperX Cloud II Core Wireless",
        kind: .headphone,
        verificationLevel: .C,
        match: ProtocolDeviceMatch(
            vendorId: "03F0",
            productId: "0995",
            usagePage: "FF13",
            usage: "0001",
            inputBytes: 64,
            outputBytes: 62),
        evidenceReference: "MyFinder hyperx_cloud3.py Cloud II Core branch",
        unverified: ["macOS 实机读取", "休眠与重连", "厂商软件共存"],
        mergeGroup: "hyperx-cloud2-core")

    static let hyperXCloudIICoreAlternate = ProtocolDeviceDefinition(
        id: "hyperx-cloud2-core-0795",
        adapter: .hyperXCloudIII,
        name: "HyperX Cloud II Core Wireless",
        kind: .headphone,
        verificationLevel: .C,
        match: ProtocolDeviceMatch(
            vendorId: "03F0",
            productId: "0795",
            usagePage: "FF13",
            usage: "0001",
            inputBytes: 64,
            outputBytes: 62),
        evidenceReference: "MyFinder hyperx_cloud3.py Cloud II Core branch",
        unverified: ["macOS 实机读取", "休眠与重连", "厂商软件共存"],
        mergeGroup: "hyperx-cloud2-core")

    static let logitechHIDPPLong = ProtocolDeviceDefinition(
        id: "logitech-hidpp-long",
        adapter: .logitechHIDPP,
        name: "Logitech wireless device",
        kind: .mouse,
        verificationLevel: .C,
        match: ProtocolDeviceMatch(
            vendorId: "046D",
            productId: "*",
            usagePage: "FF00",
            usage: "0002",
            inputBytes: 20,
            outputBytes: 20),
        evidenceReference: "MyFinder logitech.py / Logitech HID++ 2.0",
        unverified: ["具体型号覆盖", "macOS 实机读取", "G HUB 共存"])

    static let logitechHIDPPHeadset = ProtocolDeviceDefinition(
        id: "logitech-hidpp-headset",
        adapter: .logitechHIDPP,
        name: "Logitech headset",
        kind: .headphone,
        verificationLevel: .C,
        match: ProtocolDeviceMatch(
            vendorId: "046D",
            productId: "*",
            usagePage: "FF43",
            usage: "0202",
            inputBytes: 20,
            outputBytes: 20),
        evidenceReference: "MyFinder logitech.py / Logitech HID++ 2.0",
        unverified: ["具体型号覆盖", "macOS 实机读取", "G HUB 共存"])

    static let all = [
        vgnF1,
        mchoseK99,
        aulaV9Pro,
        g3mPro,
        vgnDragonfly3,
        flydigiApex5,
        deluxM900,
        weikavNut75,
        razerFeature,
        hyperXCloudIIPrimary,
        hyperXCloudIIAlternate,
        hyperXCloudIII05B7,
        hyperXCloudIII0C9D,
        hyperXCloudIII0FCC,
        hyperXCloudIICorePrimary,
        hyperXCloudIICoreAlternate,
        logitechHIDPPLong,
        logitechHIDPPHeadset,
    ]
}
