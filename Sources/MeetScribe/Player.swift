import AVFoundation

/// Plays one stretch of a meeting. Both tracks run together, as the call sounded.
@MainActor
final class Player: ObservableObject {
    @Published private(set) var meetingID: String?
    @Published private(set) var start: Double?
    private var players: [AVAudioPlayer] = []
    private var timer: Timer?

    func toggle(meetingID id: String, folder: URL, from: Double, to: Double) {
        let same = meetingID == id && start == from
        stop()
        guard !same else { return }
        players = AudioStore.tracks.compactMap { try? AVAudioPlayer(contentsOf: AudioStore.url(folder, $0)) }
            .filter { from < $0.duration }
        guard let first = players.first else { return }
        for player in players { player.currentTime = from; player.prepareToPlay() }
        let together = first.deviceCurrentTime + 0.05
        players.forEach { $0.play(atTime: together) }
        meetingID = id
        start = from
        timer = Timer.scheduledTimer(withTimeInterval: to - from + 0.4, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.stop() }
        }
    }

    func stop() {
        timer?.invalidate()
        players.forEach { $0.stop() }
        players = []
        meetingID = nil
        start = nil
    }
}
