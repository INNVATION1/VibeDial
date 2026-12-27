import Foundation

struct BatteryReading: Equatable {
    let percent: Int
    let millivolts: Int
    let charging: Bool
    let full: Bool
}

struct AU05KeyEvent: Equatable {
    let slot: Int      // 0=Mic, 1=Confirm, 2=Reject(/swarm), 3=DialPress, 4=DialCW, 5=DialCCW
    let down: Bool
    let logicalCode: UInt8
}

enum AU05Protocol {
    static let vendorID: Int = 0xFFF1
    static let productID: Int = 0x00DD
    static let vendorUsagePage: Int = 0xFFFC
    static let reportID: UInt8 = 0x55

    // Standard AU05 vendor TEA ECB key (32 rounds, little-endian)
    private static let key: [UInt32] = [3399858890, 3156904557, 3394936506, 2612562890]

    static func encodeReport(payload: [UInt8]) -> [UInt8] {
        precondition(payload.count <= 56)
        let plain: [UInt8] = payload + Array(repeating: 0, count: 64 - payload.count)
        var encoded: [UInt8] = []
        encoded.reserveCapacity(64)
        for offset in stride(from: 0, to: 64, by: 8) {
            var a = readLE32(plain, offset)
            var b = readLE32(plain, offset + 4)
            var sum: UInt32 = 0
            for _ in 0..<32 {
                sum = sum &+ 0x9E3779B9
                a = a &+ (((b << 4) &+ key[0]) ^ (b &+ sum) ^ ((b >> 5) &+ key[1]))
                b = b &+ (((a << 4) &+ key[2]) ^ (a &+ sum) ^ ((a >> 5) &+ key[3]))
            }
            appendLE32(&encoded, a)
            appendLE32(&encoded, b)
        }
        return [reportID] + encoded.prefix(63)
    }

    static func decodeReport(_ report: [UInt8]) -> [UInt8]? {
        var cipher: ArraySlice<UInt8>
        if report.count == 64 && report[0] == reportID {
            cipher = report[1..<64]
        } else if report.count == 63 {
            cipher = report[0..<63]
        } else {
            return nil
        }
        // Only 7 complete 8-byte TEA blocks (56 bytes) fit in 63 bytes
        var out: [UInt8] = []
        out.reserveCapacity(56)
        let base = cipher.startIndex
        for offset in stride(from: 0, to: 56, by: 8) {
            var a = readLE32(report, base + offset)
            var b = readLE32(report, base + offset + 4)
            var sum: UInt32 = 0xC6EF3720
            for _ in 0..<32 {
                b = b &- (((a << 4) &+ key[2]) ^ (a &+ sum) ^ ((a >> 5) &+ key[3]))
                a = a &- (((b << 4) &+ key[0]) ^ (b &+ sum) ^ ((b >> 5) &+ key[1]))
                sum = sum &- 0x9E3779B9
            }
            appendLE32(&out, a)
            appendLE32(&out, b)
        }
        return out
    }

    private static func readLE32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    private static func appendLE32(_ out: inout [UInt8], _ val: UInt32) {
        out.append(UInt8(truncatingIfNeeded: val))
        out.append(UInt8(truncatingIfNeeded: val >> 8))
        out.append(UInt8(truncatingIfNeeded: val >> 16))
        out.append(UInt8(truncatingIfNeeded: val >> 24))
    }

    // MARK: Commands
    static let queryOnline: [UInt8] = [0x06, 0x03, 0x0A, 0x01]
    static let queryBattery: [UInt8] = [0x01, 0x01, 0x02, 0x01]
    static let queryMicEnable: [UInt8] = [0x01, 0x01, 0x2A, 0x01]
    static let queryDeviceVersion: [UInt8] = [0x01, 0x04, 0x04, 0x01]
    static let queryDongleVersion: [UInt8] = [0x06, 0x02, 0x03, 0x01]
    static let heartbeat: [UInt8] = [0x06, 0x01, 0x23, 0x00, 0x01]

    static func hostOnline(_ enabled: Bool) -> [UInt8] {
        [0x01, 0x01, 0x10, 0x00, enabled ? 0x03 : 0x00]
    }

    static func hooksMode(_ enabled: Bool) -> [UInt8] {
        [0x01, 0x0B, 0x89, 0x04, enabled ? 0x01 : 0x00]
    }

    static func handshake(_ nonce: UInt32) -> [UInt8] {
        [0x06, 0x02, 0x05, 0x01, UInt8(nonce & 0x0F),
         UInt8(truncatingIfNeeded: nonce),
         UInt8(truncatingIfNeeded: nonce >> 8),
         UInt8(truncatingIfNeeded: nonce >> 16),
         UInt8(truncatingIfNeeded: nonce >> 24)]
    }

    static func setMicEnable(_ on: Bool) -> [UInt8] {
        [0x01, 0x01, 0x2A, 0x00, on ? 0x01 : 0x00]
    }

    static func setMicUiFlick(_ on: Bool) -> [UInt8] {
        [0x01, 0x06, 0x24, 0x02, on ? 0x01 : 0x00]
    }

    // MARK: Parsers
    static func parseOnlineReply(_ d: [UInt8]) -> Bool? {
        guard d.count >= 5, (d[0] & 0x1F) == 0x06, d[1] == 0x03, d[2] == 0x0A, d[3] == 0x11 else { return nil }
        guard d[4] <= 1 else { return nil }
        return d[4] == 1
    }

    static func parseBattery(_ d: [UInt8]) -> BatteryReading? {
        guard d.count >= 12 else { return nil }
        if (d[0] & 0x1F) == 0x01, (d[1] & 0x0F) == 0x01, d[2] == 0x02, (d[3] & 0x10) != 0 {
            let mv = Int(d[4]) | (Int(d[5]) << 8)
            let pct = Int(d[6]) | (Int(d[7]) << 8)
            guard pct <= 100, (2000...5000).contains(mv) else { return nil }
            return BatteryReading(percent: pct, millivolts: mv, charging: d[10] != 0, full: (d[11] & 0x08) != 0)
        }
        if (d[0] & 0x1F) == 0x0B, d[1] == 0x7B, d[5] <= 100 {
            let mv = Int(d[2]) | (Int(d[3]) << 8)
            guard (2000...5000).contains(mv) else { return nil }
            return BatteryReading(percent: Int(d[5]), millivolts: mv, charging: (d[4] & 0x08) != 0, full: (d[4] & 0x10) != 0)
        }
        return nil
    }

    static func parseMicEnable(_ d: [UInt8]) -> Bool? {
        guard d.count >= 5, (d[0] & 0x1F) == 0x01, d[1] == 0x01, d[2] == 0x2A, (d[3] & 0x10) != 0 else { return nil }
        return d[4] != 0
    }

    static func parseVersion(_ d: [UInt8]) -> String? {
        guard d.count >= 13, (d[3] & 0x10) != 0 else { return nil }
        if (d[0] & 0x1F) == 0x01, d[1] == 0x04, d[2] == 0x04 {
            return "\(d[10]).\(d[11]).\(d[12])"
        }
        if (d[0] & 0x1F) == 0x06, d[1] == 0x02, d[2] == 0x03 {
            return "\(d[10]).\(d[11]).\(d[12])"
        }
        return nil
    }
}

struct AU05EventDecoder {
    private var activeButtons: Set<Int> = []

    /// Decodes vendor key notices `(?B 10 <logicalCode> <status> <slot>)`.
    /// Uses physical slot (`d[4]`) authoritatively rather than hardcoding `d[2]`
    /// so firmware 4.6.3+ (where `d[2]` reflects per-slot funcIndex) works cleanly.
    mutating func consume(_ d: [UInt8]) -> [AU05KeyEvent] {
        guard d.count >= 5, (d[0] & 0x1F) == 0x0B, d[1] == 0x10 else { return [] }
        let logical = d[2]
        let status = d[3]
        let slot = Int(d[4])
        guard slot >= 0 && slot <= 5 else { return [] }

        // Rotation slots (4=CW, 5=CCW) are detent pulses, not held states.
        if slot == 4 || slot == 5 {
            if status == 1 {
                return [AU05KeyEvent(slot: slot, down: true, logicalCode: logical)]
            }
            return []
        }

        guard status <= 1 else { return [] }
        let down = status == 1
        if down {
            guard activeButtons.insert(slot).inserted else { return [] }
        } else {
            guard activeButtons.remove(slot) != nil else { return [] }
        }
        return [AU05KeyEvent(slot: slot, down: down, logicalCode: logical)]
    }

    mutating func reset() -> [AU05KeyEvent] {
        let releases = activeButtons.sorted().map { AU05KeyEvent(slot: $0, down: false, logicalCode: 0) }
        activeButtons.removeAll()
        return releases
    }
}
