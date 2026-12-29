import Darwin
import Foundation
import Security

/// A one-request local channel. Launch Services starts a new application, so
/// the Reader can't use inherited pipes. Only a random ID goes on argv.
struct ReaderConnection {
    // A nested helper is charged to the outermost app by macOS privacy services.
    static let helperName = "ChronoExplorer Reader.app"
    static let appIdentifier = "org.openswiftuiproject.openswiftui.chronoexplorer"

    let id: UUID
    private let socket: FileHandle
    private let address: sockaddr_un

    init(id: UUID = UUID()) throws {
        self.id = id
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Self.lastError }
        socket = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let path = Array(Self.url(for: id).path.utf8) + [0]
        guard path.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw POSIXError(.ENAMETOOLONG) }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path) }
        self.address = address
    }

    private static func url(for id: UUID) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ce-\(id.uuidString)")
    }

    private static var lastError: POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    private func withAddress(_ operation: (Int32, UnsafePointer<sockaddr>, socklen_t) -> Int32) throws {
        let result = withUnsafePointer(to: address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                operation(socket.fileDescriptor, $0, socklen_t(address.sun_len))
            }
        }
        guard result == 0 else { throw Self.lastError }
    }

    func listen() throws {
        try withAddress(Darwin.bind)
        guard Darwin.listen(socket.fileDescriptor, 1) == 0 else {
            let error = Self.lastError
            closeListener()
            throw error
        }
    }

    func closeListener() {
        try? socket.close()
        unlink(Self.url(for: id).path)
    }

    func request(_ request: WidgetRequest, from readerPID: pid_t, helper: URL) throws -> WidgetReply {
        var descriptor = pollfd(fd: socket.fileDescriptor, events: Int16(POLLIN), revents: 0)
        guard Darwin.poll(&descriptor, 1, 5_000) > 0 else { throw POSIXError(.ETIMEDOUT) }
        let fd = accept(socket.fileDescriptor, nil, nil)
        guard fd >= 0 else { throw Self.lastError }
        let peer = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? peer.close() }
        var pid: pid_t = 0
        var length = socklen_t(MemoryLayout.size(ofValue: pid))
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &length) == 0,
              pid == readerPID else { throw POSIXError(.EPERM) }
        try Self.authenticate(peer, expected: helper, identifier: Self.appIdentifier + ".reader")
        try Self.send(request, to: peer)
        return try Self.receive(from: peer, limit: 144 * 1024 * 1024)
    }

    func serve(host: URL) throws {
        try withAddress(Darwin.connect)
        defer { try? socket.close() }
        guard let pinnedHost = Bundle.main.object(forInfoDictionaryKey: "ChronoExplorerHostRequirement") as? String
        else { throw POSIXError(.EPERM) }
        try Self.authenticate(socket, expected: host, identifier: Self.appIdentifier, pinnedHost: pinnedHost)
        let request: WidgetRequest = try Self.receive(from: socket, limit: 256 * 1024)
        let reply = WidgetReader().respond(to: request)
        try Self.send(reply, to: socket)
    }

    /// Authenticate the kernel-provided peer audit token against the *actual*
    /// sibling, including the host requirement sealed into the signed Reader.
    /// Never trust a bundle ID, claimed parent PID or session UUID alone.
    private static func authenticate(
        _ peer: FileHandle, expected: URL, identifier: String, pinnedHost: String? = nil
    ) throws {
        let fd = peer.fileDescriptor
        var token = audit_token_t()
        var length = socklen_t(MemoryLayout.size(ofValue: token))
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &length) == 0,
              length == MemoryLayout.size(ofValue: token) else { throw POSIXError(.EPERM) }
        let attributes = [kSecGuestAttributeAudit: withUnsafeBytes(of: token) { Data($0) }] as CFDictionary
        let flags = SecCSFlags()
        var running: SecCode?
        var installed: SecStaticCode?
        var requirement: SecRequirement?
        var runningStatic: SecStaticCode?
        var path: CFURL?
        guard Bundle(url: expected)?.bundleIdentifier == identifier,
              SecCodeCopyGuestWithAttributes(nil, attributes, flags, &running) == errSecSuccess, let running,
              SecStaticCodeCreateWithPath(expected as CFURL, flags, &installed) == errSecSuccess, let installed,
              SecCodeCopyDesignatedRequirement(installed, flags, &requirement) == errSecSuccess, let requirement,
              SecCodeCheckValidity(running, flags, requirement) == errSecSuccess,
              SecCodeCopyStaticCode(running, flags, &runningStatic) == errSecSuccess, let runningStatic,
              SecCodeCopyPath(runningStatic, flags, &path) == errSecSuccess, let path,
              (path as URL).resolvingSymlinksInPath().path == expected.resolvingSymlinksInPath().path
        else { throw POSIXError(.EPERM) }

        if let pinnedHost {
            var seal: SecRequirement?
            guard SecRequirementCreateWithString(pinnedHost as CFString, flags, &seal) == errSecSuccess, let seal,
                  SecCodeCheckValidity(running, flags, seal) == errSecSuccess else { throw POSIXError(.EPERM) }
        }

        var enabled: Int32 = 1
        var timeout = timeval(tv_sec: 15, tv_usec: 0)
        guard setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size)) == 0,
              setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0,
              setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0
        else { throw lastError }
    }

    private static func send(_ message: some Encodable, to peer: FileHandle) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(message)
        try peer.write(contentsOf: withUnsafeBytes(of: UInt64(data.count).bigEndian) { Data($0) })
        try peer.write(contentsOf: data)
    }

    private static func receive<T: Decodable>(from peer: FileHandle, limit: Int) throws -> T {
        func read(_ count: Int) throws -> Data {
            var buffer = Data()
            while buffer.count < count {
                guard let chunk = try peer.read(upToCount: min(count - buffer.count, 1024 * 1024)),
                      !chunk.isEmpty else { throw POSIXError(.ECONNRESET) }
                buffer.append(chunk)
            }
            return buffer
        }

        let count = try read(8).withUnsafeBytes { $0.loadUnaligned(as: UInt64.self).bigEndian }
        guard count > 0, count <= limit else { throw POSIXError(.EMSGSIZE) }
        return try PropertyListDecoder().decode(T.self, from: read(Int(count)))
    }
}
