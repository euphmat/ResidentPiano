import Foundation
import ResidentPianoCore

/// 音源のダウンロードを 1 つずつ順番に進める。メインスレッドから使う。
/// 頼まれた楽器は、取り終えるか取りやめるまで設定に残し、途中で終了しても次の起動で続ける。
@MainActor
final class DownloadCenter {
    enum State: Equatable {
        case waiting
        case running(Double)
        case failed(String)
    }

    private(set) var states: [String: State] = [:]
    /// 状態が変わった楽器を知らせる。
    var onChange: ((Instrument) -> Void)?
    var onInstalled: ((Instrument) -> Void)?

    private let library: InstrumentLibrary
    private let settings: Settings
    private var queue: [Instrument] = []
    private var current: (instrument: Instrument, task: Task<Void, Never>)?

    init(library: InstrumentLibrary, settings: Settings) {
        self.library = library
        self.settings = settings
    }

    var isBusy: Bool { current != nil }

    /// 前に動いていたときに取り終えられなかった楽器を、続きから取る。
    func resumeUnfinished() {
        let unfinished = settings.unfinishedDownloads.compactMap { library.instrument(id: $0) }
        settings.unfinishedDownloads = []
        unfinished.forEach(start)
    }

    func start(_ instrument: Instrument) {
        guard current?.instrument.id != instrument.id, !queue.contains(instrument), !library.isInstalled(instrument) else { return }
        queue.append(instrument)
        settings.unfinishedDownloads = settings.unfinishedDownloads.filter { $0 != instrument.id } + [instrument.id]
        set(.waiting, for: instrument)
        startNext()
    }

    func cancel(_ instrument: Instrument) {
        if let current, current.instrument.id == instrument.id {
            current.task.cancel()
        } else {
            queue.removeAll { $0.id == instrument.id }
            forget(instrument)
            set(nil, for: instrument)
        }
    }

    private func startNext() {
        guard current == nil, !queue.isEmpty else { return }
        let instrument = queue.removeFirst()
        set(.running(0), for: instrument)
        // 通信の道具は使うときだけ作り、終われば捨てる。
        let downloader = InstrumentDownloader(library: library)
        let progress: @Sendable (Double) -> Void = { [weak self] fraction in
            Task { @MainActor in self?.advance(instrument, to: fraction) }
        }
        let task = Task { [weak self] in
            var result: State?
            do {
                try await downloader.install(instrument, progress: progress)
            } catch is CancellationError {
                result = nil
            } catch let error as URLError where error.code == .cancelled {
                result = nil
            } catch {
                result = .failed(error.localizedDescription)
            }
            self?.finish(instrument, result)
        }
        current = (instrument, task)
    }

    private func advance(_ instrument: Instrument, to fraction: Double) {
        guard current?.instrument.id == instrument.id, case .running(let shown) = states[instrument.id] else { return }
        // 1% ごとにだけ描き直す。
        if fraction - shown >= 0.01 || fraction >= 1 { set(.running(fraction), for: instrument) }
    }

    private func finish(_ instrument: Instrument, _ result: State?) {
        current = nil
        // 失敗したものは残し、次の起動でもう一度試す。
        if result == nil { forget(instrument) }
        set(result, for: instrument)
        if library.isInstalled(instrument) { onInstalled?(instrument) }
        startNext()
    }

    private func forget(_ instrument: Instrument) {
        settings.unfinishedDownloads.removeAll { $0 == instrument.id }
    }

    private func set(_ state: State?, for instrument: Instrument) {
        states[instrument.id] = state
        onChange?(instrument)
    }
}
