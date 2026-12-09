import Foundation

/// Byte-accurate implementation of the Yadea Dashboard Link (YDL) protocol.
///
/// Outbound frame layout (Phone -> Dash):
///   [0..2]         "YD<" (0x59, 0x44, 0x3C)
///   [3..6]         UInt32 BE = payload.count + 8
///   [7]            cmd: UInt8
///   [8..11]        UInt32 BE = payload.count
///   [12 .. 12+N-1] payload
///   [12+N]         checksum = sum(bytes[2 ..< 12+N]) & 0xFF
///   [13+N..14+N]   "KJ" (0x4B, 0x4A)
///
/// Inbound frame layout (Dash -> Phone):
///   [0..2]         "YDL" (0x59, 0x44, 0x4C)
///   [3..6]         UInt32 BE total length field
///   [7]            cmd: UInt8
///   [8..11]        UInt32 BE = payload.count
///   [12 .. 12+N-1] payload
///   [12+N]         checksum
///   [13+N..14+N]   "KJ" (0x4B, 0x4A)
public enum YDLProtocol {
    public static let defaultHost = "192.168.7.1"
    public static let controlTCPPort: UInt16 = 8888
    public static let streamUDPPort: UInt16 = 8889
    public static let wallpaperTCPPort: UInt16 = 8880

    /// Maximum payload bytes per chunk (avoids IP/UDP fragmentation on 1500-byte MTU).
    public static let maxChunkPayloadSize = 1434

    // Command codes
    public static let cmdStartSession: UInt8 = 0x10
    public static let cmdFileMeta: UInt8 = 0x11
    public static let cmdDataChunk: UInt8 = 0x12
    public static let cmdFileCommit: UInt8 = 0x13
    public static let cmdTimeSync: UInt8 = 0x1F

    public static let rspCanvasInfo: UInt8 = 0x20
    public static let rspFileMetaAck: UInt8 = 0x21
    public static let rspFileCommitAck: UInt8 = 0x23
    public static let rspChunkAck: UInt8 = 0x24
    public static let rspReject: UInt8 = 0xF1

    // Fixed session payloads
    public static let wallpaperInitPayload = Data([0x05, 0x9A, 0xF3, 0xFF, 0x00, 0x00, 0x05, 0x9A])
    public static let skinInitPayload      = Data([0x80, 0x00, 0xF4, 0xFF, 0x00, 0x00, 0x05, 0x9A])
    public static let castInitPayload      = Data([0x05, 0x9A, 0xF0, 0xFF, 0x00, 0x00, 0x05, 0x9A])
    public static let fileMetaSuffix       = Data([0xF6, 0xFF, 0xFF, 0xFF])
    public static let fileCommitPayload    = Data([0xFD, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF])

    /// Standard CRC-16/MODBUS (init 0xFFFF, polynomial 0xA001).
    public static func crc16Modbus(_ data: Data) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for byte in data {
            crc ^= UInt16(byte)
            for _ in 0..<8 {
                if (crc & 0x0001) != 0 {
                    crc = (crc >> 1) ^ 0xA001
                } else {
                    crc >>= 1
                }
            }
        }
        return crc
    }

    /// Packs a command and payload into a YDL outbound frame ("YD< ... KJ").
    public static func packFrame(command: UInt8, payload: Data) -> Data {
        let len = payload.count
        var out = Data(count: len + 15)
        out[0] = 0x59 // 'Y'
        out[1] = 0x44 // 'D'
        out[2] = 0x3C // '<'

        writeBE32(UInt32(len + 8), into: &out, at: 3)
        out[7] = command
        writeBE32(UInt32(len), into: &out, at: 8)

        if len > 0 {
            out.replaceSubrange(12..<(12 + len), with: payload)
        }

        var sum: UInt32 = 0
        for idx in 2..<(12 + len) {
            sum = (sum + UInt32(out[idx])) & 0xFF
        }
        out[12 + len] = UInt8(sum & 0xFF)
        out[13 + len] = 0x4B // 'K'
        out[14 + len] = 0x4A // 'J'
        return out
    }

    /// Builds the 8-byte time synchronization payload for command 0x1F.
    public static func makeTimeSyncPayload(date: Date = Date(), calendar: Calendar = .current) -> Data {
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = max(0, min(255, (comps.year ?? 2026) - 2000))
        let month = max(1, min(12, comps.month ?? 1))
        let day = max(1, min(31, comps.day ?? 1))
        let hour = max(0, min(23, comps.hour ?? 0))
        let minute = max(0, min(59, comps.minute ?? 0))
        let second = max(0, min(59, comps.second ?? 0))
        return Data([
            UInt8(year),
            UInt8(month),
            UInt8(day),
            UInt8(hour),
            UInt8(minute),
            UInt8(second),
            0xFF,
            0xFF
        ])
    }

    /// Splits a JPEG frame or wallpaper payload into YDL 0x12 framed chunks (<= 1434 bytes payload each).
    public static func buildChunkFrames(
        data: Data,
        frameSequence: UInt32,
        timestampMillis: UInt32 = UInt32(truncatingIfNeeded: Int64(Date().timeIntervalSince1970 * 1000))
    ) -> [Data] {
        let totalLen = data.count
        guard totalLen > 0 else { return [] }
        let crc = crc16Modbus(data)
        let crcLow = UInt8(crc & 0xFF)
        let crcHigh = UInt8((crc >> 8) & 0xFF)

        var frames: [Data] = []
        frames.reserveCapacity((totalLen + maxChunkPayloadSize - 1) / maxChunkPayloadSize)

        var offset = 0
        while offset < totalLen {
            let chunkLen = min(maxChunkPayloadSize, totalLen - offset)
            var chunkPayload = Data(count: 20 + chunkLen)
            chunkPayload[0] = crcLow
            chunkPayload[1] = crcHigh
            chunkPayload[2] = UInt8((chunkLen >> 8) & 0xFF)
            chunkPayload[3] = UInt8(chunkLen & 0xFF)
            writeBE32(frameSequence, into: &chunkPayload, at: 4)
            writeBE32(UInt32(totalLen), into: &chunkPayload, at: 8)
            writeBE32(UInt32(offset), into: &chunkPayload, at: 12)
            writeBE32(timestampMillis, into: &chunkPayload, at: 16)
            chunkPayload.replaceSubrange(20..<(20 + chunkLen), with: data[offset..<(offset + chunkLen)])

            frames.append(packFrame(command: cmdDataChunk, payload: chunkPayload))
            offset += chunkLen
        }
        return frames
    }

    /// Builds the 8-byte payload for 0x11 file metadata declaration (wallpaper/skin upload).
    public static func makeFileMetaPayload(byteCount: Int) -> Data {
        var payload = Data(count: 8)
        writeBE32(UInt32(byteCount), into: &payload, at: 0)
        payload.replaceSubrange(4..<8, with: fileMetaSuffix)
        return payload
    }

    /// Parses canvas negotiation payload from a 0x20 response.
    public static func parseCanvasInfo(_ payload: Data) -> YDLCanvasInfo? {
        guard payload.count >= 5 else { return nil }
        let width = Int(readBE16(payload, at: 0))
        let height = Int(readBE16(payload, at: 2))
        let format = payload[4]
        guard width >= 64, width <= 4096, height >= 64, height <= 4096 else { return nil }
        return YDLCanvasInfo(width: width, height: height, formatCode: format, rawPayload: payload)
    }

    public static func writeBE32(_ value: UInt32, into data: inout Data, at offset: Int) {
        data[offset]     = UInt8((value >> 24) & 0xFF)
        data[offset + 1] = UInt8((value >> 16) & 0xFF)
        data[offset + 2] = UInt8((value >> 8) & 0xFF)
        data[offset + 3] = UInt8(value & 0xFF)
    }

    public static func readBE16(_ data: Data, at offset: Int) -> UInt16 {
        let base = data.startIndex + offset
        return (UInt16(data[base]) << 8) | UInt16(data[base + 1])
    }

    public static func readBE32(_ data: Data, at offset: Int) -> UInt32 {
        let base = data.startIndex + offset
        return (UInt32(data[base]) << 24)
            | (UInt32(data[base + 1]) << 16)
            | (UInt32(data[base + 2]) << 8)
            | UInt32(data[base + 3])
    }
}

public struct YDLCanvasInfo: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let formatCode: UInt8
    public let rawPayload: Data

    /// On 5-inch dashboards reporting 800x384, cast frames should target 800x400 to avoid black bars.
    public var normalizedCastSize: (width: Int, height: Int) {
        if width == 800 && height == 384 {
            return (800, 400)
        }
        return (width, height)
    }
}

public struct YDLResponseFrame: Equatable, Sendable {
    public let command: UInt8
    public let payload: Data
}

/// Incremental stream parser for inbound "YDL ... KJ" TCP frames.
public struct YDLFrameDecoder: Sendable {
    private var buffer: [UInt8] = []

    public init() {}

    public mutating func append(_ chunk: Data) -> [YDLResponseFrame] {
        buffer.append(contentsOf: chunk)
        var frames: [YDLResponseFrame] = []

        while true {
            // Find "YDL" header (0x59, 0x44, 0x4C)
            guard let headerIndex = findHeader() else {
                if buffer.count > 2 {
                    buffer.removeFirst(buffer.count - 2)
                }
                break
            }
            if headerIndex > 0 {
                buffer.removeFirst(headerIndex)
            }
            // Minimum frame size: 12 header + 3 trailer = 15 bytes
            guard buffer.count >= 15 else { break }

            let cmd = buffer[7]
            let payloadLen = Int(
                (UInt32(buffer[8]) << 24)
                | (UInt32(buffer[9]) << 16)
                | (UInt32(buffer[10]) << 8)
                | UInt32(buffer[11])
            )
            if payloadLen < 0 || payloadLen > 2 * 1024 * 1024 {
                // Corrupt header; skip 'Y' and resync
                buffer.removeFirst(1)
                continue
            }

            let totalFrameLen = 12 + payloadLen + 3
            guard buffer.count >= totalFrameLen else { break }

            let trailerK = buffer[12 + payloadLen + 1]
            let trailerJ = buffer[12 + payloadLen + 2]
            if trailerK == 0x4B && trailerJ == 0x4A {
                let payload = Data(buffer[12..<(12 + payloadLen)])
                frames.append(YDLResponseFrame(command: cmd, payload: payload))
                buffer.removeFirst(totalFrameLen)
            } else {
                // Invalid trailer; resync after 'Y'
                buffer.removeFirst(1)
            }
        }
        return frames
    }

    private func findHeader() -> Int? {
        guard buffer.count >= 3 else { return nil }
        for i in 0...(buffer.count - 3) {
            if buffer[i] == 0x59 && buffer[i + 1] == 0x44 && buffer[i + 2] == 0x4C {
                return i
            }
        }
        return nil
    }
}
