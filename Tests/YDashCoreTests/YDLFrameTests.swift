import XCTest
@testable import YDashCore

final class YDLFrameTests: XCTestCase {
    func testCRC16ModbusStandardVector() {
        let input = Data("123456789".utf8)
        XCTAssertEqual(YDLProtocol.crc16Modbus(input), 0x4B37)
    }

    func testPackFrameLayoutAndChecksum() {
        let payload = YDLProtocol.castInitPayload
        let frame = YDLProtocol.packFrame(command: YDLProtocol.cmdStartSession, payload: payload)

        XCTAssertEqual(frame.count, payload.count + 15)
        XCTAssertEqual(Array(frame[0..<3]), [0x59, 0x44, 0x3C]) // "YD<"
        XCTAssertEqual(YDLProtocol.readBE32(frame, at: 3), UInt32(payload.count + 8))
        XCTAssertEqual(frame[7], YDLProtocol.cmdStartSession)
        XCTAssertEqual(YDLProtocol.readBE32(frame, at: 8), UInt32(payload.count))
        XCTAssertEqual(Data(frame[12..<(12 + payload.count)]), payload)

        let expectedSum = frame[2..<(12 + payload.count)].reduce(UInt32(0)) { ($0 + UInt32($1)) & 0xFF }
        XCTAssertEqual(frame[12 + payload.count], UInt8(expectedSum))
        XCTAssertEqual(Array(frame[(13 + payload.count)..<(15 + payload.count)]), [0x4B, 0x4A]) // "KJ"
    }

    func testDecodeInboundCanvasFrameAcrossSplitReads() {
        // Construct inbound "YDL" 0x20 response for 800x384 format=0x01
        let payload = Data([0x03, 0x20, 0x01, 0x80, 0x01, 0x00, 0x00, 0x00])
        var raw = YDLProtocol.packFrame(command: YDLProtocol.rspCanvasInfo, payload: payload)
        raw[2] = 0x4C // 'L' for inbound "YDL"

        var decoder = YDLFrameDecoder()
        // Feed leading noise + first half
        let firstPart = Data([0x00, 0xFF]) + raw.prefix(10)
        XCTAssertTrue(decoder.append(firstPart).isEmpty)

        let frames = decoder.append(raw.dropFirst(10))
        XCTAssertEqual(frames.count, 1)
        XCTAssertEqual(frames[0].command, YDLProtocol.rspCanvasInfo)

        let canvas = YDLProtocol.parseCanvasInfo(frames[0].payload)
        XCTAssertEqual(canvas?.width, 800)
        XCTAssertEqual(canvas?.height, 384)
        XCTAssertEqual(canvas?.normalizedCastSize.width, 800)
        XCTAssertEqual(canvas?.normalizedCastSize.height, 400)
    }

    func testChunkFramesSplitAt1434Bytes() {
        let jpeg = Data((0..<3000).map { UInt8($0 & 0xFF) })
        let frames = YDLProtocol.buildChunkFrames(data: jpeg, frameSequence: 42, timestampMillis: 123456)

        // 3000 = 1434 + 1434 + 132 => 3 chunks
        XCTAssertEqual(frames.count, 3)

        // Check first chunk payload header
        let firstPayload = Data(frames[0][12..<(frames[0].count - 3)])
        XCTAssertEqual(firstPayload.count, 20 + 1434)
        let crc = YDLProtocol.crc16Modbus(jpeg)
        XCTAssertEqual(firstPayload[0], UInt8(crc & 0xFF))
        XCTAssertEqual(firstPayload[1], UInt8((crc >> 8) & 0xFF))
        XCTAssertEqual(YDLProtocol.readBE16(firstPayload, at: 2), 1434)
        XCTAssertEqual(YDLProtocol.readBE32(firstPayload, at: 4), 42)
        XCTAssertEqual(YDLProtocol.readBE32(firstPayload, at: 8), 3000)
        XCTAssertEqual(YDLProtocol.readBE32(firstPayload, at: 12), 0)
        XCTAssertEqual(YDLProtocol.readBE32(firstPayload, at: 16), 123456)

        // Check last chunk offset and size
        let lastPayload = Data(frames[2][12..<(frames[2].count - 3)])
        XCTAssertEqual(YDLProtocol.readBE16(lastPayload, at: 2), 132)
        XCTAssertEqual(YDLProtocol.readBE32(lastPayload, at: 12), 2868)
    }

    func testTimeSyncPayloadFormat() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 19, minute: 30, second: 45))!
        let payload = YDLProtocol.makeTimeSyncPayload(date: date, calendar: calendar)
        XCTAssertEqual(Array(payload), [26, 12, 9, 19, 30, 45, 0xFF, 0xFF])
    }
}
