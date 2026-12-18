import Foundation
import SwiftUI
import Darwin

struct SiteTarget: Identifiable, Codable, Equatable {
    let id: String
    var name: String
    var url: String
    var region: String // "CN" or "Global"
}

enum SiteProbeState: Equatable {
    case idle
    case probing
    case ok(Int)       // latency in ms
    case failed(String)
}

@MainActor
final class NetworkMonitor: ObservableObject {
    @Published var sites: [SiteTarget] = []
    @Published var results: [String: SiteProbeState] = [:]
    @Published var isProbingAll: Bool = false

    // Live macOS interface throughput (bytes/sec)
    @Published var liveDownBps: Double = 0
    @Published var liveUpBps: Double = 0

    // Active download speed test
    @Published var isSpeedTesting: Bool = false
    @Published var speedMbps: Double? = nil
    @Published var speedProgress: Double = 0
    @Published var speedError: String? = nil

    private let sitesKey = "NotchIsland.NetworkSites.v1"
    private var hasAutoProbed = false
    private var throughputTimer: Timer?
    private var lastRxBytes: UInt64 = 0
    private var lastTxBytes: UInt64 = 0
    private var lastSampleTime: TimeInterval = 0
    private var speedTask: Task<Void, Never>?

    static let defaultSites: [SiteTarget] = [
        SiteTarget(id: "baidu", name: "百度", url: "https://www.baidu.com", region: "CN"),
        SiteTarget(id: "bilibili", name: "B站", url: "https://www.bilibili.com", region: "CN"),
        SiteTarget(id: "taobao", name: "淘宝", url: "https://www.taobao.com", region: "CN"),
        SiteTarget(id: "google", name: "Google", url: "https://www.google.com/generate_204", region: "Global"),
        SiteTarget(id: "github", name: "GitHub", url: "https://github.com", region: "Global"),
        SiteTarget(id: "youtube", name: "YouTube", url: "https://www.youtube.com/generate_204", region: "Global"),
        SiteTarget(id: "chatgpt", name: "ChatGPT", url: "https://chatgpt.com", region: "Global"),
        SiteTarget(id: "claude", name: "Claude", url: "https://claude.ai", region: "Global"),
        SiteTarget(id: "gemini", name: "Gemini", url: "https://gemini.google.com", region: "Global")
    ]

    private let probeSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 4.5
        cfg.timeoutIntervalForResource = 5.0
        cfg.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        cfg.urlCache = nil
        cfg.httpShouldSetCookies = false
        return URLSession(configuration: cfg)
    }()

    init() {
        loadSites()
        sampleInterfaceCounters(initial: true)
        throughputTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.sampleInterfaceCounters(initial: false)
            }
        }
    }

    func cleanup() {
        throughputTimer?.invalidate()
        speedTask?.cancel()
    }

    func onTabVisible() {
        if !hasAutoProbed {
            hasAutoProbed = true
            probeAll()
        }
    }

    // MARK: - Sites Persistence

    private func loadSites() {
        if let data = UserDefaults.standard.data(forKey: sitesKey),
           let decoded = try? JSONDecoder().decode([SiteTarget].self, from: data),
           !decoded.isEmpty {
            sites = decoded
        } else {
            sites = Self.defaultSites
        }
    }

    private func saveSites() {
        if let data = try? JSONEncoder().encode(sites) {
            UserDefaults.standard.set(data, forKey: sitesKey)
        }
    }

    func addSite(name: String, rawURL: String) {
        let trimmedURL = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedURL.isEmpty else { return }
        let normalized = trimmedURL.contains("://") ? trimmedURL : "https://\(trimmedURL)"
        let host = URL(string: normalized)?.host ?? trimmedURL
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = cleanName.isEmpty ? host.replacingOccurrences(of: "www.", with: "") : cleanName
        let item = SiteTarget(id: UUID().uuidString, name: finalName, url: normalized, region: "Custom")
        sites.append(item)
        saveSites()
        probeSingle(item)
    }

    func removeSite(_ site: SiteTarget) {
        sites.removeAll { $0.id == site.id }
        results.removeValue(forKey: site.id)
        saveSites()
    }

    func resetDefaultSites() {
        sites = Self.defaultSites
        results.removeAll()
        saveSites()
        probeAll()
    }

    // MARK: - Multi-Site Latency Probe

    func probeAll() {
        guard !isProbingAll else { return }
        isProbingAll = true
        let list = sites
        for s in list {
            results[s.id] = .probing
        }

        Task {
            await withTaskGroup(of: (String, SiteProbeState).self) { group in
                for site in list {
                    group.addTask { [probeSession] in
                        let res = await Self.measureSite(site, session: probeSession)
                        return (site.id, res)
                    }
                }
                for await (id, res) in group {
                    self.results[id] = res
                }
            }
            self.isProbingAll = false
        }
    }

    func probeSingle(_ site: SiteTarget) {
        results[site.id] = .probing
        Task { [probeSession] in
            let res = await Self.measureSite(site, session: probeSession)
            self.results[site.id] = res
        }
    }

    private nonisolated static func measureSite(_ site: SiteTarget, session: URLSession) async -> SiteProbeState {
        guard let url = URL(string: site.url) else { return .failed("无效地址") }
        var req = URLRequest(url: url)
        req.httpMethod = "HEAD"
        req.timeoutInterval = 4.5
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")

        let start = CFAbsoluteTimeGetCurrent()
        do {
            let (_, resp) = try await session.data(for: req)
            let ms = max(1, Int(((CFAbsoluteTimeGetCurrent() - start) * 1000.0).rounded()))
            if let http = resp as? HTTPURLResponse {
                // Any HTTP response (even 403/405 from anti-bot HEAD) means TCP+TLS+Server roundtrip succeeded
                if http.statusCode >= 100 && http.statusCode < 600 {
                    return .ok(ms)
                }
            }
            return .ok(ms)
        } catch {
            // Fallback to lightweight GET if HEAD was rejected at transport layer
            var getReq = req
            getReq.httpMethod = "GET"
            getReq.setValue("bytes=0-0", forHTTPHeaderField: "Range")
            let t2 = CFAbsoluteTimeGetCurrent()
            do {
                _ = try await session.data(for: getReq)
                let ms = max(1, Int(((CFAbsoluteTimeGetCurrent() - t2) * 1000.0).rounded()))
                return .ok(ms)
            } catch let err as URLError {
                if err.code == .timedOut { return .failed("超时") }
                if err.code == .notConnectedToInternet { return .failed("无网络") }
                return .failed("不可达")
            } catch {
                return .failed("失败")
            }
        }
    }

    // MARK: - Download Speed Test (Cloudflare 10MB stream)

    func toggleSpeedTest() {
        if isSpeedTesting {
            speedTask?.cancel()
            speedTask = nil
            isSpeedTesting = false
            speedProgress = 0
            return
        }

        isSpeedTesting = true
        speedError = nil
        speedMbps = nil
        speedProgress = 0.04

        speedTask = Task {
            let totalBytesTarget: Double = 10_000_000 // 10 MB
            guard let url = URL(string: "https://speed.cloudflare.com/__down?bytes=10000000") else {
                self.isSpeedTesting = false
                return
            }

            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = 8
            cfg.timeoutIntervalForResource = 15
            cfg.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            let session = URLSession(configuration: cfg)

            do {
                let (bytes, response) = try await session.bytes(from: url)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    self.speedError = "测速节点异常"
                    self.isSpeedTesting = false
                    return
                }
                let start = CFAbsoluteTimeGetCurrent()
                var received: Int = 0
                var lastEmit = start

                for try await _ in bytes {
                    if Task.isCancelled { break }
                    received += 1
                    if received & 0x3FFF == 0 { // check every 16 KB
                        let now = CFAbsoluteTimeGetCurrent()
                        if now - lastEmit >= 0.08 {
                            let elapsed = max(0.05, now - start)
                            let mbps = (Double(received) * 8.0) / elapsed / 1_000_000.0
                            self.speedMbps = mbps
                            self.speedProgress = min(0.98, Double(received) / totalBytesTarget)
                            lastEmit = now
                        }
                    }
                }
                if !Task.isCancelled && received > 0 {
                    let elapsed = max(0.05, CFAbsoluteTimeGetCurrent() - start)
                    self.speedMbps = (Double(received) * 8.0) / elapsed / 1_000_000.0
                    self.speedProgress = 1.0
                }
            } catch {
                if !Task.isCancelled {
                    self.speedError = "测速超时"
                }
            }
            self.isSpeedTesting = false
        }
    }

    // MARK: - Live macOS Interface Throughput (getifaddrs)

    private func sampleInterfaceCounters(initial: Bool) {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return }
        defer { freeifaddrs(ifaddr) }

        var rx: UInt64 = 0
        var tx: UInt64 = 0
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = ptr {
            let flags = Int32(cur.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            if isUp && !isLoopback,
               cur.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
               let namePtr = cur.pointee.ifa_name,
               let dataPtr = cur.pointee.ifa_data {
                let name = String(cString: namePtr)
                // Count physical Wi-Fi / Ethernet interfaces (en0, en1, ...) to avoid double-counting utun tunnels
                if name.hasPrefix("en") {
                    let netData = dataPtr.assumingMemoryBound(to: if_data.self).pointee
                    rx &+= UInt64(netData.ifi_ibytes)
                    tx &+= UInt64(netData.ifi_obytes)
                }
            }
            ptr = cur.pointee.ifa_next
        }

        let now = CFAbsoluteTimeGetCurrent()
        if !initial && now > lastSampleTime && rx >= lastRxBytes && tx >= lastTxBytes {
            let dt = now - lastSampleTime
            liveDownBps = Double(rx - lastRxBytes) / dt
            liveUpBps = Double(tx - lastTxBytes) / dt
        }
        lastRxBytes = rx
        lastTxBytes = tx
        lastSampleTime = now
    }

    static func formatRate(_ bps: Double) -> String {
        if bps < 1024 {
            return "\(Int(bps)) B/s"
        } else if bps < 1024 * 1024 {
            return String(format: "%.0f KB/s", bps / 1024.0)
        } else {
            return String(format: "%.1f MB/s", bps / (1024.0 * 1024.0))
        }
    }
}
