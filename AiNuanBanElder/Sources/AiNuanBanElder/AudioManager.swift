import AudioToolbox
import AVFoundation
import Combine
import Foundation
import UserNotifications

@MainActor
final class AudioManager: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var isRecording = false
    @Published var isSpeaking = false
    @Published var isPlayingMusic = false
    @Published var isMusicPaused = false
    @Published var musicCurrentTime: Double = 0
    @Published var musicDuration: Double = 0
    @Published var micLevel: Double = 0.0

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var musicPlayer: AVPlayer?
    private var musicTimeObserver: Any?
    private var meterTimer: Timer?
    private var recordedURL: URL?

    private var sessionConfigured = false

    func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try? session.setActive(true)
        try? session.overrideOutputAudioPort(.speaker)
        sessionConfigured = true
    }

    func startRecording() -> Bool {
        stopPlayback()
        pauseMusicForSpeech()
        configureAudioSession()

        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("elder_voice.wav")
        recordedURL = tempURL

        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: 16000.0,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]

        do {
            let rec = try AVAudioRecorder(url: tempURL, settings: settings)
            rec.isMeteringEnabled = true
            rec.prepareToRecord()
            rec.record()
            recorder = rec
            isRecording = true
            micLevel = 0.05

            meterTimer?.invalidate()
            meterTimer = Timer.scheduledTimer(withTimeInterval: 0.06, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let r = self.recorder, r.isRecording else { return }
                    r.updateMeters()
                    let db = r.averagePower(forChannel: 0) // -160 .. 0
                    let normalized = max(0.0, min(1.0, Double((db + 50.0) / 45.0)))
                    self.micLevel = normalized
                }
            }
            return true
        } catch {
            isRecording = false
            return false
        }
    }

    func stopRecording() -> Data? {
        meterTimer?.invalidate()
        meterTimer = nil
        recorder?.stop()
        recorder = nil
        isRecording = false
        micLevel = 0.0

        guard let url = recordedURL else { return nil }
        return try? Data(contentsOf: url)
    }

    func playWAVData(_ data: Data) {
        stopPlayback()
        configureAudioSession()
        do {
            let p = try AVAudioPlayer(data: data)
            p.delegate = self
            p.prepareToPlay()
            p.play()
            player = p
            isSpeaking = true
        } catch {
            isSpeaking = false
        }
    }

    func playRemoteAudio(urlString: String) async {
        guard let url = URL(string: urlString) else { return }
        stopPlayback()
        configureAudioSession()
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let p = try AVAudioPlayer(data: data)
            p.delegate = self
            p.prepareToPlay()
            if p.play() {
                player = p
                isSpeaking = true
            }
        } catch {
            isSpeaking = false
        }
    }

    func playMusic(urlString: String) {
        guard let url = URL(string: urlString) else { return }
        stopMusic()
        configureAudioSession()
        let item = AVPlayerItem(url: url)
        let mp = AVPlayer(playerItem: item)
        mp.volume = 1.0
        mp.play()
        musicPlayer = mp
        isPlayingMusic = true
        isMusicPaused = false
        musicCurrentTime = 0
        musicDuration = 0

        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        musicTimeObserver = mp.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.musicCurrentTime = CMTimeGetSeconds(time)
                if let dur = mp.currentItem?.duration, dur.isNumeric {
                    self.musicDuration = max(0, CMTimeGetSeconds(dur))
                }
            }
        }
    }

    func toggleMusicPlayPause() {
        guard let mp = musicPlayer else { return }
        if isMusicPaused {
            mp.play()
            isMusicPaused = false
        } else {
            mp.pause()
            isMusicPaused = true
        }
    }

    func pauseMusicForSpeech() {
        guard isPlayingMusic, !isMusicPaused else { return }
        musicPlayer?.pause()
        isMusicPaused = true
    }

    func seekMusic(by seconds: Double) {
        guard let mp = musicPlayer else { return }
        let target = max(0, musicCurrentTime + seconds)
        let cm = CMTime(seconds: target, preferredTimescale: 600)
        mp.seek(to: cm)
        musicCurrentTime = target
    }

    func stopMusic() {
        if let obs = musicTimeObserver {
            musicPlayer?.removeTimeObserver(obs)
            musicTimeObserver = nil
        }
        musicPlayer?.pause()
        musicPlayer = nil
        isPlayingMusic = false
        isMusicPaused = false
        musicCurrentTime = 0
        musicDuration = 0
    }

    func stopPlayback() {
        player?.stop()
        player = nil
        isSpeaking = false
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.isSpeaking = false
        }
    }
}

@MainActor
final class ElderRingtonePlayer {
    static let shared = ElderRingtonePlayer()
    private var player: AVAudioPlayer?

    func startRinging() {
        if player?.isPlaying == true { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try? session.setActive(true)
        try? session.overrideOutputAudioPort(.speaker)
        if let url = Bundle.module.url(forResource: "ringtone", withExtension: "mp3"),
           let p = try? AVAudioPlayer(contentsOf: url) {
            p.volume = 1.0
            p.numberOfLoops = -1
            p.prepareToPlay()
            p.play()
            player = p
        } else {
            AudioServicesPlaySystemSound(1005)
        }
    }

    func stopRinging() {
        player?.stop()
        player = nil
    }

    func playMessageChime() {
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try? session.setActive(true)
        try? session.overrideOutputAudioPort(.speaker)
        if let url = Bundle.module.url(forResource: "msg_chime", withExtension: "mp3"),
           let p = try? AVAudioPlayer(contentsOf: url) {
            p.volume = 0.85
            p.prepareToPlay()
            p.play()
            player = p
        } else {
            AudioServicesPlaySystemSound(1007)
        }
    }

    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func postLocalNotification(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}
