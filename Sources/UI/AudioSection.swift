import SwiftUI
import CoreAudio

@MainActor
final class AudioViewModel: ObservableObject {
    @Published var devices: [AudioController.OutputDevice] = []
    @Published var selectedID: AudioDeviceID = 0
    @Published var volume: Double = 0
    @Published var muted = false

    func load() {
        devices = AudioController.outputDevices()
        if let def = AudioController.defaultOutputDevice() {
            selectedID = def
            volume = Double(AudioController.volume(for: def))
            muted = AudioController.isMuted(def)
        }
    }

    func select(_ id: AudioDeviceID) {
        AudioController.setDefaultOutput(id)
        selectedID = id
        volume = Double(AudioController.volume(for: id))
        muted = AudioController.isMuted(id)
    }

    func changeVolume(_ value: Double) {
        volume = value
        AudioController.setVolume(Float(value), for: selectedID)
        if muted && value > 0 {
            muted = false
            AudioController.setMuted(false, for: selectedID)
        }
    }

    func toggleMute() {
        muted.toggle()
        AudioController.setMuted(muted, for: selectedID)
    }
}

struct AudioSection: View {
    @StateObject private var vm = AudioViewModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("音频输出")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }

            Picker("", selection: Binding(
                get: { vm.selectedID },
                set: { vm.select($0) })) {
                ForEach(vm.devices, id: \.id) {
                    Text($0.name).tag($0.id)
                }
            }
            .labelsHidden()
            .frame(maxWidth: .infinity)
            .pickerStyle(.menu)

            HStack(spacing: 8) {
                Button {
                    vm.toggleMute()
                } label: {
                    Image(systemName: vm.muted
                          ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 13))
                }
                .buttonStyle(.plain)

                Slider(value: Binding(
                    get: { vm.volume },
                    set: { vm.changeVolume($0) }))
                    .frame(height: 18)

                Text("\(Int(vm.volume * 100))")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .frame(width: 28, alignment: .trailing)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(NSColor.controlBackgroundColor).opacity(0.55))
        )
        .onAppear { vm.load() }
    }
}
