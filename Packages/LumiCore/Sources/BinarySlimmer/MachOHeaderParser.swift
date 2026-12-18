import Foundation

public enum CPUArchitecture: String, Codable, Sendable, Hashable {
    case arm64 = "arm64"
    case x86_64 = "x86_64"
    case other = "other"

    public static var currentHost: CPUArchitecture {
        #if arch(arm64)
        return .arm64
        #elseif arch(x86_64)
        return .x86_64
        #else
        return .other
        #endif
    }

    public static func from(cpuType: UInt32) -> CPUArchitecture {
        // CPU_TYPE_ARM64 = 0x0100000c, CPU_TYPE_X86_64 = 0x01000007
        switch cpuType {
        case 0x0100_000C: return .arm64
        case 0x0100_0007: return .x86_64
        default: return .other
        }
    }
}

public struct MachOBinaryInspection: Sendable, Equatable {
    public let url: URL
    public let isUniversal: Bool
    public let slices: [CPUArchitecture: UInt64]

    public var architectures: Set<CPUArchitecture> {
        Set(slices.keys)
    }

    public func removableBytes(keeping hostArch: CPUArchitecture) -> UInt64 {
        guard isUniversal, slices[hostArch] != nil, slices.count > 1 else {
            return 0
        }
        return slices.reduce(0) { partial, entry in
            entry.key == hostArch ? partial : partial + entry.value
        }
    }
}

/// 纯 Swift Mach-O Header 解析器：无需为每个二进制 fork `lipo` 子进程，扫描极快。
public struct MachOHeaderParser: Sendable {
    // Mach-O Fat Magic constants (as big-endian UInt32 read from file start)
    private static let fatMagic: UInt32 = 0xCAFE_BABE
    private static let fatCigam: UInt32 = 0xBEBA_FECA
    private static let fatMagic64: UInt32 = 0xCAFE_BABF
    private static let fatCigam64: UInt32 = 0xBFBA_FECA

    // Thin 64-bit Mach-O Magic
    private static let mhMagic64: UInt32 = 0xFEED_FACF
    private static let mhCigam64: UInt32 = 0xCFFA_EDFE

    public init() {}

    public func inspect(fileURL: URL) -> MachOBinaryInspection? {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return nil }
        defer { try? handle.close() }

        // Read first 512 bytes (enough for Fat header + up to 15 arch entries)
        guard let header = try? handle.read(upToCount: 512), header.count >= 12 else {
            return nil
        }

        let rawMagic = readUInt32BigEndian(header, offset: 0)

        // Check thin 64-bit Mach-O
        if rawMagic == Self.mhMagic64 || rawMagic == Self.mhCigam64 {
            let isLittleEndian = (rawMagic == Self.mhCigam64)
            let cpuType = isLittleEndian
                ? readUInt32LittleEndian(header, offset: 4)
                : readUInt32BigEndian(header, offset: 4)
            let arch = CPUArchitecture.from(cpuType: cpuType)
            let fileSize = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { UInt64(max(0, $0)) } ?? 0
            return MachOBinaryInspection(
                url: fileURL,
                isUniversal: false,
                slices: [arch: fileSize]
            )
        }

        // Check Fat 32-bit Universal Binary (headers are stored big-endian on disk when magic == 0xCAFEBABE)
        if rawMagic == Self.fatMagic || rawMagic == Self.fatCigam {
            let nfatArch = Int(readUInt32BigEndian(header, offset: 4))
            guard nfatArch > 0, nfatArch <= 16 else { return nil }
            let entrySize = 20 // cputype(4) + cpusubtype(4) + offset(4) + size(4) + align(4)
            guard header.count >= 8 + nfatArch * entrySize else { return nil }

            var slices: [CPUArchitecture: UInt64] = [:]
            for i in 0..<nfatArch {
                let base = 8 + i * entrySize
                let cpuType = readUInt32BigEndian(header, offset: base)
                let sliceSize = UInt64(readUInt32BigEndian(header, offset: base + 12))
                let arch = CPUArchitecture.from(cpuType: cpuType)
                slices[arch, default: 0] += sliceSize
            }
            return MachOBinaryInspection(
                url: fileURL,
                isUniversal: slices.count > 1,
                slices: slices
            )
        }

        // Check Fat 64-bit Universal Binary
        if rawMagic == Self.fatMagic64 || rawMagic == Self.fatCigam64 {
            let nfatArch = Int(readUInt32BigEndian(header, offset: 4))
            guard nfatArch > 0, nfatArch <= 12 else { return nil }
            let entrySize = 32 // cputype(4)+cpusubtype(4)+offset(8)+size(8)+align(4)+reserved(4)
            guard header.count >= 8 + nfatArch * entrySize else { return nil }

            var slices: [CPUArchitecture: UInt64] = [:]
            for i in 0..<nfatArch {
                let base = 8 + i * entrySize
                let cpuType = readUInt32BigEndian(header, offset: base)
                let sliceSize = readUInt64BigEndian(header, offset: base + 16)
                let arch = CPUArchitecture.from(cpuType: cpuType)
                slices[arch, default: 0] += sliceSize
            }
            return MachOBinaryInspection(
                url: fileURL,
                isUniversal: slices.count > 1,
                slices: slices
            )
        }

        return nil
    }

    private func readUInt32BigEndian(_ data: Data, offset: Int) -> UInt32 {
        let b0 = UInt32(data[offset]) << 24
        let b1 = UInt32(data[offset + 1]) << 16
        let b2 = UInt32(data[offset + 2]) << 8
        let b3 = UInt32(data[offset + 3])
        return b0 | b1 | b2 | b3
    }

    private func readUInt32LittleEndian(_ data: Data, offset: Int) -> UInt32 {
        let b0 = UInt32(data[offset])
        let b1 = UInt32(data[offset + 1]) << 8
        let b2 = UInt32(data[offset + 2]) << 16
        let b3 = UInt32(data[offset + 3]) << 24
        return b0 | b1 | b2 | b3
    }

    private func readUInt64BigEndian(_ data: Data, offset: Int) -> UInt64 {
        let hi = UInt64(readUInt32BigEndian(data, offset: offset)) << 32
        let lo = UInt64(readUInt32BigEndian(data, offset: offset + 4))
        return hi | lo
    }
}
