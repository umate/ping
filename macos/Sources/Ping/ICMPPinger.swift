import Darwin
import Foundation
import Network

/// The outcome of a single echo request. `rtt == nil` means the reply never came back.
struct PingSample {
    let timestamp: Date
    let rtt: Double?  // milliseconds
}

/// Sends ICMP echo requests on an unprivileged `SOCK_DGRAM`/`IPPROTO_ICMP` socket.
///
/// Two Darwin details drive the parsing below:
///  - replies arrive with the IPv4 header still attached, so we skip IHL*4 bytes;
///  - the kernel rewrites the ICMP `id` field, and this socket also receives echo
///    replies belonging to *other* processes' pings. Neither id nor sequence alone
///    is enough to tell ours apart, so every payload carries a random magic token.
final class ICMPPinger {
    /// Delivered on the main queue, once per echo request (reply or timeout).
    var onSample: ((PingSample) -> Void)?
    /// Delivered on the main queue whenever the OS network path changes.
    var onPathChange: ((NWPath) -> Void)?

    private let interval: TimeInterval
    private let timeout: TimeInterval
    private let queue = DispatchQueue(label: "studio.art.ping.icmp")
    private let magic = UInt32.random(in: 1...UInt32.max)
    private let monitor = NWPathMonitor()

    private var fd: Int32 = -1
    private var readSource: DispatchSourceRead?
    private var timer: DispatchSourceTimer?
    private var destination: sockaddr_in?
    private var outstanding: [UInt16: Date] = [:]
    private var seq: UInt16 = 0
    private var host = ""
    private var pathIsUp = true
    private var monitoring = false

    init(interval: TimeInterval = 1.0, timeout: TimeInterval = 2.0) {
        self.interval = interval
        self.timeout = timeout
    }

    deinit {
        monitor.cancel()
    }

    // MARK: - Lifecycle

    func start(host newHost: String) {
        queue.async { [weak self] in
            guard let self else { return }
            self.host = newHost
            self.outstanding.removeAll()
            self.seq = 0
            self.teardownSocket()
            self.resolveAndOpen()
            self.startTimer()
            self.startMonitor()
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.timer?.cancel()
            self.timer = nil
            self.teardownSocket()
            self.outstanding.removeAll()
        }
    }

    /// Rebuilds the socket. Call after waking from sleep — the old one is usually dead.
    func reset() {
        queue.async { [weak self] in
            guard let self else { return }
            self.outstanding.removeAll()
            self.teardownSocket()
            self.resolveAndOpen()
        }
    }

    private func startTimer() {
        timer?.cancel()
        let t = DispatchSource.makeTimerSource(queue: queue)
        // Fire mid-second on the wall clock: each ping then lands in its own one-second
        // grid slot, and timer jitter can't leave a slot empty or fill one twice.
        let now = Date().timeIntervalSince1970
        let first = (now + 0.5).rounded(.down) + 0.5
        let wall = timespec(tv_sec: Int(first), tv_nsec: 500_000_000)
        t.schedule(
            wallDeadline: DispatchWallTime(timespec: wall), repeating: interval,
            leeway: .milliseconds(100)
        )
        t.setEventHandler { [weak self] in
            guard let self else { return }
            self.sweepTimeouts()
            self.sendEcho()
        }
        t.resume()
        timer = t
    }

    private func startMonitor() {
        guard !monitoring else { return }
        monitoring = true
        // Handler runs on `queue`, so it can touch our state directly.
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let up = path.status == .satisfied
            let regained = up && !self.pathIsUp
            self.pathIsUp = up
            if regained, self.timer != nil {
                self.outstanding.removeAll()
                self.teardownSocket()
                self.resolveAndOpen()
            }
            DispatchQueue.main.async { self.onPathChange?(path) }
        }
        monitor.start(queue: queue)
    }

    // MARK: - Socket

    private func resolveAndOpen() {
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)

        if inet_pton(AF_INET, host, &addr.sin_addr) == 1 {
            destination = addr
        } else if let resolved = Self.resolveIPv4(host) {
            addr.sin_addr = resolved
            destination = addr
        } else {
            destination = nil
        }
        openSocket()
    }

    private static func resolveIPv4(_ host: String) -> in_addr? {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_DGRAM
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &res) == 0, let first = res else { return nil }
        defer { freeaddrinfo(res) }
        guard let sa = first.pointee.ai_addr else { return nil }
        return sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
    }

    private func openSocket() {
        let newFD = socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)
        guard newFD >= 0 else { fd = -1; return }
        fd = newFD

        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        let flags = fcntl(fd, F_GETFL, 0)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)

        let src = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        src.setEventHandler { [weak self] in self?.drainSocket() }
        src.setCancelHandler { close(newFD) }
        src.resume()
        readSource = src
    }

    private func teardownSocket() {
        if let src = readSource {
            src.cancel()  // cancel handler closes the fd
            readSource = nil
        } else if fd >= 0 {
            close(fd)
        }
        fd = -1
    }

    // MARK: - Send / receive

    private func sendEcho() {
        let now = Date()

        guard pathIsUp else {
            emit(PingSample(timestamp: now, rtt: nil))
            return
        }
        guard fd >= 0, var dst = destination else {
            teardownSocket()
            resolveAndOpen()
            emit(PingSample(timestamp: now, rtt: nil))
            return
        }

        seq &+= 1
        let s = seq
        let pkt = packet(seq: s)

        let sent = withUnsafePointer(to: &dst) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                sendto(fd, pkt, pkt.count, 0, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        if sent < 0 {
            // ENETDOWN / EHOSTUNREACH after a link change — count it and rebuild.
            emit(PingSample(timestamp: now, rtt: nil))
            teardownSocket()
            openSocket()
        } else {
            outstanding[s] = now
        }
    }

    private func drainSocket() {
        guard fd >= 0 else { return }
        var buf = [UInt8](repeating: 0, count: 2048)
        while true {
            let n = recv(fd, &buf, buf.count, 0)
            if n <= 0 { return }
            handleReply(buf, count: n)
        }
    }

    private func handleReply(_ buf: [UInt8], count n: Int) {
        // Darwin leaves the IPv4 header on. An IPv4 first byte (0x4X) can't be a
        // valid echo-reply type (0), so the version nibble is a safe discriminator.
        let offset = (buf[0] >> 4) == 4 ? Int(buf[0] & 0x0F) * 4 : 0
        guard n >= offset + 12 else { return }
        guard buf[offset] == 0, buf[offset + 1] == 0 else { return }  // echo reply only

        let replySeq = UInt16(buf[offset + 6]) << 8 | UInt16(buf[offset + 7])
        let replyMagic =
            UInt32(buf[offset + 8]) << 24 | UInt32(buf[offset + 9]) << 16
            | UInt32(buf[offset + 10]) << 8 | UInt32(buf[offset + 11])

        guard replyMagic == magic else { return }  // another process's ping
        guard let sentAt = outstanding.removeValue(forKey: replySeq) else { return }

        let rtt = Date().timeIntervalSince(sentAt) * 1000
        emit(PingSample(timestamp: sentAt, rtt: rtt))
    }

    private func sweepTimeouts() {
        let now = Date()
        for (s, sentAt) in outstanding where now.timeIntervalSince(sentAt) > timeout {
            outstanding.removeValue(forKey: s)
            emit(PingSample(timestamp: sentAt, rtt: nil))
        }
    }

    private func emit(_ sample: PingSample) {
        DispatchQueue.main.async { [weak self] in self?.onSample?(sample) }
    }

    // MARK: - Packet building

    /// 8-byte ICMP header + 56 bytes of payload, matching `ping`'s default size.
    private func packet(seq s: UInt16) -> [UInt8] {
        var p = [UInt8](repeating: 0, count: 64)
        p[0] = 8  // echo request
        p[1] = 0
        p[2] = 0  // checksum, filled in below
        p[3] = 0
        p[4] = 0  // id — the kernel overwrites this on SOCK_DGRAM sockets
        p[5] = 0
        p[6] = UInt8(truncatingIfNeeded: s >> 8)
        p[7] = UInt8(truncatingIfNeeded: s)
        p[8] = UInt8(truncatingIfNeeded: magic >> 24)
        p[9] = UInt8(truncatingIfNeeded: magic >> 16)
        p[10] = UInt8(truncatingIfNeeded: magic >> 8)
        p[11] = UInt8(truncatingIfNeeded: magic)

        let ck = Self.checksum(p)
        p[2] = UInt8(truncatingIfNeeded: ck >> 8)
        p[3] = UInt8(truncatingIfNeeded: ck)
        return p
    }

    /// Standard internet checksum (RFC 1071) over big-endian 16-bit words.
    private static func checksum(_ bytes: [UInt8]) -> UInt16 {
        var sum: UInt32 = 0
        var i = 0
        while i + 1 < bytes.count {
            sum += UInt32(bytes[i]) << 8 | UInt32(bytes[i + 1])
            i += 2
        }
        if i < bytes.count { sum += UInt32(bytes[i]) << 8 }
        while (sum >> 16) != 0 { sum = (sum & 0xFFFF) + (sum >> 16) }
        return UInt16(truncatingIfNeeded: ~sum)
    }
}
