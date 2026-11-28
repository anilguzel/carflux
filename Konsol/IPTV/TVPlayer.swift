import AVFoundation
import UIKit
import Combine
import MediaPlayer

/// Canlı TV oynatıcısı (AVPlayer). Görüntü araç ekranında AVPlayerLayer ile çizilir;
/// sürüşte görüntü kapanır, ses devam eder.
final class TVPlayer: ObservableObject {
    static let shared = TVPlayer()

    let player = AVPlayer()
    @Published private(set) var channel: TVChannel?
    @Published private(set) var isPlaying = false
    @Published private(set) var buffering = false
    @Published private(set) var failed = false
    /// Ses kaynağı TV mi (direksiyon tuşları buna göre yönlenir).
    @Published private(set) var active = false
    private(set) var playlist: [TVChannel] = []
    private var bag = Set<AnyCancellable>()
    private var statusObs: NSKeyValueObservation?

    init() {
        player.publisher(for: \.timeControlStatus)
            .receive(on: RunLoop.main)
            .sink { [weak self] s in
                self?.isPlaying = (s == .playing)
                self?.buffering = (s == .waitingToPlayAtSpecifiedRate)
            }
            .store(in: &bag)
    }

    func play(_ c: TVChannel, in list: [TVChannel]? = nil) {
        if let list, !list.isEmpty { playlist = list }
        channel = c
        failed = false
        active = true
        CarSession.shared.browser.pause()
        let item = AVPlayerItem(url: c.url)
        // Canlı yayında az ileri arabellek yeter (bellek ve veri tasarrufu).
        item.preferredForwardBufferDuration = 8
        statusObs = item.observe(\.status) { [weak self] it, _ in
            DispatchQueue.main.async { self?.failed = (it.status == .failed) }
        }
        player.replaceCurrentItem(with: item)
        player.play()
        IPTVService.shared.markPlayed(c)
        updateNowPlaying()
    }

    func playPause() {
        guard let c = channel else { return }
        // Arka plana alınırken yayın bırakıldıysa kanalı yeniden aç.
        if player.currentItem == nil { play(c); return }
        if player.timeControlStatus == .paused {
            active = true
            CarSession.shared.browser.pause()
            // Canlı yayında kaldığı yerden değil, canlıdan devam.
            if let item = player.currentItem, let r = item.seekableTimeRanges.last?.timeRangeValue {
                player.seek(to: CMTimeRangeGetEnd(r))
            }
            player.play()
        } else {
            player.pause()
        }
    }

    func pause() { player.pause() }

    /// Bellek yenilemesi: oynuyorsa aynı kanalı temiz arabellekle yeniden aç.
    func restart() {
        guard let c = channel else { return }
        let wasPlaying = active && isPlaying
        player.replaceCurrentItem(with: nil)
        statusObs = nil
        if wasPlaying { play(c) }
    }

    /// Başka kaynağa geçince yayını tamamen bırak: canlı yayın arabelleği bellekte tutulmasın.
    /// Kanal hatırlanır; oynat'a basınca canlıdan yeniden açılır.
    func deactivate() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        statusObs = nil
        active = false
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        channel = nil
        active = false
    }

    func step(_ delta: Int) {
        let list = playlist.isEmpty ? IPTVService.shared.channels : playlist
        guard let c = channel, let i = list.firstIndex(of: c), !list.isEmpty else { return }
        play(list[(i + delta + list.count) % list.count])
    }

    private func updateNowPlaying() {
        guard let c = channel else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: c.name,
            MPMediaItemPropertyArtist: "Konsol TV",
            MPNowPlayingInfoPropertyIsLiveStream: true,
        ]
    }
}

/// Araç ekranındaki oynatıcı görünümü.
final class TVPlayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    init(player: AVPlayer) {
        super.init(frame: .zero)
        backgroundColor = .black
        playerLayer.player = player
        playerLayer.videoGravity = .resizeAspect
    }
    required init?(coder: NSCoder) { fatalError() }
}
