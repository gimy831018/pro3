import Foundation

/// Galaxy Buds 設定訊息的 frame 編碼。
///
/// Frame 格式：
/// `FD | size(2 bytes, little-endian) | id | payload | CRC16(little-endian) | DD`
///
/// - `size & 0x3FF == 1 + payload.count + 2`
///   （1 byte 的 id + payload + 2 bytes CRC）
/// - CRC 為 CRC-16/XMODEM：poly `0x1021`、init `0`，計算範圍是 `id + payload`。
///
/// 已知範例（ANC 開啟）：`FD 04 00 78 01 D1 91 DD`
/// 本檔案的 CRC 實作已用此範例驗證（見 Tests/main.swift）。
enum BudsProtocol {
    static func crc16XModem(_ bytes: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0
        for byte in bytes {
            crc ^= UInt16(byte) << 8
            for _ in 0..<8 {
                if crc & 0x8000 != 0 {
                    crc = (crc << 1) ^ 0x1021
                } else {
                    crc = crc << 1
                }
            }
        }
        return crc
    }

    static func frame(id: UInt8, payload: [UInt8] = []) -> Data {
        let size = 1 + payload.count + 2
        let crc = crc16XModem([id] + payload)
        var bytes: [UInt8] = [0xFD, UInt8(size & 0xFF), UInt8((size >> 8) & 0xFF), id]
        bytes.append(contentsOf: payload)
        bytes.append(UInt8(crc & 0xFF))
        bytes.append(UInt8((crc >> 8) & 0xFF))
        bytes.append(0xDD)
        return Data(bytes)
    }
}

enum NoiseMode: Int, CaseIterable, Identifiable {
    case off = 0
    case anc = 1
    case ambient = 2
    case adaptive = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .off: return "關閉"
        case .anc: return "降噪"
        case .ambient: return "環境音"
        case .adaptive: return "Adaptive"
        }
    }
}

/// 各設定訊息的建構函式。數值範圍依已查證的協定事實夾限（clamp）。
enum BudsCommand {
    /// 0x78 降噪模式：0 off、1 ANC、2 ambient、3 adaptive
    static func noiseMode(_ mode: NoiseMode) -> Data {
        BudsProtocol.frame(id: 0x78, payload: [UInt8(mode.rawValue)])
    }

    /// 0x83 ANC 強度：0...4
    static func ancStrength(_ value: Int) -> Data {
        BudsProtocol.frame(id: 0x83, payload: [UInt8(min(max(value, 0), 4))])
    }

    /// 0x84 環境音量：0...4
    static func ambientVolume(_ value: Int) -> Data {
        BudsProtocol.frame(id: 0x84, payload: [UInt8(min(max(value, 0), 4))])
    }

    /// 0x86 EQ preset：0...5（各 preset 的實際名稱需實機確認，UI 只標 Preset 1-6）
    static func eqPreset(_ value: Int) -> Data {
        BudsProtocol.frame(id: 0x86, payload: [UInt8(min(max(value, 0), 5))])
    }

    /// 0x7A 語音偵測開關
    static func voiceDetect(_ on: Bool) -> Data {
        BudsProtocol.frame(id: 0x7A, payload: [on ? 1 : 0])
    }

    /// 0x85 遊戲模式開關
    static func gameMode(_ on: Bool) -> Data {
        BudsProtocol.frame(id: 0x85, payload: [on ? 1 : 0])
    }

    /// 0xA0 尋找耳機開始（無 payload）
    static func findStart() -> Data {
        BudsProtocol.frame(id: 0xA0)
    }

    /// 0xA1 尋找耳機停止（無 payload）
    static func findStop() -> Data {
        BudsProtocol.frame(id: 0xA1)
    }
}
