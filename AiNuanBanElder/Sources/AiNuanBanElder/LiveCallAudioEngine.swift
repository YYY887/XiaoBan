@preconcurrency import AVFoundation
import Combine
import Foundation
import LiveKit
import SwiftUI

private struct LiveKitTokenResponse: Decodable {
    let url: String
    let token: String
}

@MainActor
final class LiveCallAudioEngine: NSObject, ObservableObject, RoomDelegate {
    @Published var isConnected = false
    @Published var isMuted = false
    @Published var isVideoEnabled = false
    @Published var remoteVideoTrack: VideoTrack?
    @Published var localVideoTrack: VideoTrack?

    private var room: Room?
    private var connectTask: Task<Void, Never>?
    private var lastTokenURL: URL?
    private var onRemoteHangupHandler: (@MainActor () -> Void)?

    func start(baseURL: String, elderId: String, channel: String = "default", onRemoteHangup: @escaping @MainActor () -> Void) {
        stop()
        onRemoteHangupHandler = onRemoteHangup
        isConnected = true
        isMuted = false
        isVideoEnabled = false

        let cleanBase = baseURL.hasSuffix("/") ? String(baseURL.dropLast()) : baseURL
        let encodedElder = elderId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? elderId
        let encodedChannel = channel.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? channel
        guard let tokenURL = URL(string: "\(cleanBase)/api/livekit/token?elder_id=\(encodedElder)&role=elder&channel=\(encodedChannel)") else {
            return
        }
        lastTokenURL = tokenURL
        startConnectLoop(tokenURL: tokenURL)
    }

    private func startConnectLoop(tokenURL: URL) {
        connectTask?.cancel()
        connectTask = Task { [weak self] in
            guard let self else { return }
            var attempt = 0
            while !Task.isCancelled, self.isConnected {
                attempt += 1
                do {
                    let (data, _) = try await URLSession.shared.data(from: tokenURL)
                    let resp = try JSONDecoder().decode(LiveKitTokenResponse.self, from: data)
                    guard !Task.isCancelled, self.isConnected else { return }

                    LiveKit.AudioManager.shared.audioSession.isSpeakerOutputPreferred = true
                    let lkRoom = Room(delegate: self)
                    self.room = lkRoom

                    try await lkRoom.connect(url: resp.url, token: resp.token)
                    guard !Task.isCancelled, self.isConnected else {
                        await lkRoom.disconnect()
                        return
                    }

                    _ = try? await lkRoom.localParticipant.setMicrophone(enabled: !self.isMuted)
                    if self.isVideoEnabled {
                        _ = try? await lkRoom.localParticipant.setCamera(enabled: true)
                    }
                    self.syncTracks()
                    return
                } catch {
                    print("[LiveKit-Elder] connect attempt \(attempt) error: \(error)")
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                }
            }
        }
    }

    func toggleMute() {
        isMuted.toggle()
        let enabled = !isMuted
        let lkRoom = room
        Task {
            try? await lkRoom?.localParticipant.setMicrophone(enabled: enabled)
        }
    }

    func toggleVideo() {
        isVideoEnabled.toggle()
        let enabled = isVideoEnabled
        let lkRoom = room
        Task { [weak self] in
            _ = try? await lkRoom?.localParticipant.setCamera(enabled: enabled)
            await MainActor.run {
                self?.syncTracks()
            }
        }
    }

    func sendHangupAndStop() {
        stop()
    }

    func stop() {
        connectTask?.cancel()
        connectTask = nil
        let oldRoom = room
        room = nil
        onRemoteHangupHandler = nil
        isConnected = false
        isMuted = false
        isVideoEnabled = false
        remoteVideoTrack = nil
        localVideoTrack = nil

        if let oldRoom {
            Task {
                await oldRoom.disconnect()
            }
        }
    }

    private func syncTracks() {
        guard let lkRoom = room else {
            localVideoTrack = nil
            remoteVideoTrack = nil
            return
        }
        localVideoTrack = lkRoom.localParticipant.localVideoTracks.first(where: { !$0.isMuted })?.track as? VideoTrack
        remoteVideoTrack = lkRoom.remoteParticipants.values
            .compactMap { participant in
                participant.videoTracks.first(where: { !$0.isMuted })?.track as? VideoTrack
            }
            .first
    }

    nonisolated func room(_ room: Room, participant: RemoteParticipant, didSubscribeTrack publication: RemoteTrackPublication) {
        Task { @MainActor [weak self] in self?.syncTracks() }
    }

    nonisolated func room(_ room: Room, participant: RemoteParticipant, didUnsubscribeTrack publication: RemoteTrackPublication) {
        Task { @MainActor [weak self] in self?.syncTracks() }
    }

    nonisolated func room(_ room: Room, participant: LocalParticipant, didPublishTrack publication: LocalTrackPublication) {
        Task { @MainActor [weak self] in self?.syncTracks() }
    }

    nonisolated func room(_ room: Room, participant: LocalParticipant, didUnpublishTrack publication: LocalTrackPublication) {
        Task { @MainActor [weak self] in self?.syncTracks() }
    }

    nonisolated func room(_ room: Room, participant: Participant, trackPublication: TrackPublication, didUpdateIsMuted isMuted: Bool) {
        Task { @MainActor [weak self] in self?.syncTracks() }
    }

    nonisolated func room(_ room: Room, participantDidDisconnect participant: RemoteParticipant) {
        Task { @MainActor [weak self] in
            self?.syncTracks()
        }
    }

    nonisolated func room(_ room: Room, didDisconnectWithError error: LiveKitError?) {
        Task { @MainActor [weak self] in
            guard let self, self.isConnected, error != nil else { return }
            if let oldRoom = self.room, oldRoom === room {
                self.room = nil
                self.remoteVideoTrack = nil
                self.localVideoTrack = nil
                if let url = self.lastTokenURL {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard self.isConnected else { return }
                    self.startConnectLoop(tokenURL: url)
                }
            }
        }
    }
}
