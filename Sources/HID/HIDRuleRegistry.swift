import Foundation

enum HIDRuleRegistry {
    private final class State {
        let lock = NSLock()
        var loaded = false
        var pack = ProtocolPack(
            schema: 2,
            version: 1,
            generatedFrom: "OneBattery built-in",
            devices: BuiltInProtocolDefinitions.all,
            disabled: [])
        var source = "内置回退"
    }

    private static let state = State()

    static var currentPack: ProtocolPack {
        state.lock.lock()
        defer { state.lock.unlock() }
        bootstrapLocked()
        return state.pack
    }

    static var currentSource: String {
        state.lock.lock()
        defer { state.lock.unlock() }
        bootstrapLocked()
        return state.source
    }

    static func install(pack: ProtocolPack, source: String) {
        state.lock.lock()
        state.pack = pack
        state.source = source
        state.loaded = true
        state.lock.unlock()
        DeclarativeFamilyRegistry.shared.reload(pack: pack)
    }

    static func rules(_ context: HIDMatchContext) -> [HIDProtocol] {
        state.lock.lock()
        defer { state.lock.unlock() }
        bootstrapLocked()

        let disabled = Set(state.pack.disabled)
        var matched = [HIDProtocol]()
        for definition in state.pack.devices
        where !disabled.contains(definition.id) && definition.match.matches(context) {
            switch definition.adapter {
            case .compx17:
                matched.append(Compx17Protocol(definition: definition))
            case .mchoseGLW:
                matched.append(MCHOSEGLWProtocol(definition: definition))
            case .aulaMouse, .g3m, .vgnDragonfly3, .flydigi,
                 .delux17, .weikavNut75:
                matched.append(FixedReportProtocol(definition: definition))
            case .razerFeature:
                matched.append(RazerFeatureProtocol(definition: definition))
            case .declarativeFamily:
                break
            case .hyperXCloudII:
                matched.append(HyperXCloudProtocol(
                    definition: definition, variant: .cloudII))
            case .hyperXCloudIII:
                matched.append(HyperXCloudProtocol(
                    definition: definition, variant: .cloudIII))
            case .logitechHIDPP:
                matched.append(LogitechHIDPPProtocol(definition: definition))
            }
        }
        if matched.isEmpty {
            return DeclarativeFamilyRegistry.shared.protocols(matching: context)
        }
        return matched
    }

    static func rule(_ context: HIDMatchContext) -> HIDProtocol? {
        let matched = rules(context)
        return matched.count == 1 ? matched[0] : nil
    }

    private static func bootstrapLocked() {
        guard !state.loaded else { return }
        state.loaded = true
        if let active = ProtocolPackStore.loadActive() {
            state.pack = active.pack
            state.source = active.source
        }
    }

    static var availableDeviceCount: Int {
        currentPack.devices.count + DeclarativeFamilyRegistry.shared.deviceCount
    }
}
