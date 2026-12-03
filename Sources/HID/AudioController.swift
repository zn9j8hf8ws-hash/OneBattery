import Foundation
import CoreAudio
import AppKit

// 系统级音量与输出路由，基于 CoreAudio 公开接口，无需权限。
enum AudioController {
    struct OutputDevice {
        let id: AudioDeviceID
        let name: String
        let uid: String
    }

    // MARK: 设备列表

    static func outputDevices() -> [OutputDevice] {
        var size = UInt32(0)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else {
            return []
        }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else {
            return []
        }

        return ids.filter { hasOutput($0) }.map {
            OutputDevice(id: $0, name: deviceName($0), uid: deviceUID($0))
        }
    }

    static func defaultOutputDevice() -> AudioDeviceID? {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id) == noErr else {
            return nil
        }
        return id
    }

    static func setDefaultOutput(_ id: AudioDeviceID) {
        var device = id
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil,
            UInt32(MemoryLayout<AudioDeviceID>.size), &device)
    }

    // MARK: 音量 / 静音

    static func volume(for id: AudioDeviceID) -> Float {
        var scalar = Float(0)
        var size = UInt32(MemoryLayout<Float>.size)
        var addr = volumeAddress(selector: kAudioDevicePropertyVolumeScalar, id: id)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &scalar) == noErr else {
            return 0
        }
        return scalar
    }

    static func setVolume(_ value: Float, for id: AudioDeviceID) {
        var scalar = max(0, min(1, value))
        var addr = volumeAddress(selector: kAudioDevicePropertyVolumeScalar, id: id)
        AudioObjectSetPropertyData(id, &addr, 0, nil,
                                   UInt32(MemoryLayout<Float>.size), &scalar)
    }

    // 主元素不支持音量属性时，退到通道 1
    private static func volumeAddress(selector: AudioObjectPropertySelector,
                                      id: AudioDeviceID) -> AudioObjectPropertyAddress {
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        if !AudioObjectHasProperty(id, &addr) {
            addr.mElement = 1
        }
        return addr
    }

    static func isMuted(_ id: AudioDeviceID) -> Bool {
        var muted = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = volumeAddress(selector: kAudioDevicePropertyMute, id: id)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &muted) == noErr else {
            return false
        }
        return muted != 0
    }

    static func setMuted(_ value: Bool, for id: AudioDeviceID) {
        var muted: UInt32 = value ? 1 : 0
        var addr = volumeAddress(selector: kAudioDevicePropertyMute, id: id)
        AudioObjectSetPropertyData(id, &addr, 0, nil,
                                   UInt32(MemoryLayout<UInt32>.size), &muted)
    }

    // MARK: 私有辅助

    private static func hasOutput(_ id: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr, size > 0 else {
            return false
        }
        var buf = [UInt8](repeating: 0, count: Int(size))
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &buf) == noErr else {
            return false
        }
        let list = buf.withUnsafeBytes {
            $0.bindMemory(to: AudioBufferList.self).baseAddress
        }
        return (list?.pointee.mNumberBuffers ?? 0) > 0
    }

    private static func deviceName(_ id: AudioDeviceID) -> String {
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let result = withUnsafeMutablePointer(to: &name) {
            AudioObjectGetPropertyData(id, &addr, 0, nil, &size, $0)
        }
        if result == noErr, let name {
            return name.takeUnretainedValue() as String
        }
        return "设备 \(id)"
    }

    private static func deviceUID(_ id: AudioDeviceID) -> String {
        var uid: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let result = withUnsafeMutablePointer(to: &uid) {
            AudioObjectGetPropertyData(id, &addr, 0, nil, &size, $0)
        }
        if result == noErr, let uid {
            return uid.takeUnretainedValue() as String
        }
        return "\(id)"
    }
}
