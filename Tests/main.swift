import Foundation

// 獨立協定測試（不需 Xcode target）：
//   swiftc BudsControl/Protocol.swift Tests/main.swift -o /tmp/buds-protocol-tests
//   /tmp/buds-protocol-tests

func hex(_ data: Data) -> String {
    data.map { String(format: "%02X", $0) }.joined(separator: " ")
}

func check(_ name: String, _ actual: Data, _ expected: String) {
    let actualHex = hex(actual)
    if actualHex == expected {
        print("PASS \(name): \(actualHex)")
    } else {
        print("FAIL \(name): got \(actualHex), expected \(expected)")
        exit(1)
    }
}

// 已查證範例：ANC 開啟
check("ANC on", BudsCommand.noiseMode(.anc), "FD 04 00 78 01 D1 91 DD")
// 由同一 CRC 演算法推導的對照值
check("ANC off", BudsCommand.noiseMode(.off), "FD 04 00 78 00 F0 81 DD")
check("Find start (no payload)", BudsCommand.findStart(), "FD 03 00 A0 EA B5 DD")

// Frame 結構檢查：起始/結束 byte 與 size 欄位
let frame = [UInt8](BudsCommand.eqPreset(3))
precondition(frame.first == 0xFD && frame.last == 0xDD)
let size = Int(frame[1]) | (Int(frame[2]) << 8)
precondition(size & 0x3FF == 1 + 1 + 2)

print("All protocol checks passed.")
