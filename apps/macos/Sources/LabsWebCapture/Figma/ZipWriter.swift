import Compression
import Foundation

/// 依追加顺序写出经典 ZIP。路径使用 UTF-8，目录用结尾的 `/` 表示。
/// 不支持 ZIP64；归档先在内存中构建，适用于可放入内存的产物。
public struct ZipWriter {
    private struct Entry {
        let name: Data
        let isDirectory: Bool
        let method: UInt16
        let crc: UInt32
        let storedSize: UInt32
        let originalSize: UInt32
        let offset: UInt32

        func appendFields(to data: inout Data) {
            data.appendLE(UInt16(20)) // 解压版本 2.0
            data.appendLE(UInt16(1 << 11)) // UTF-8
            data.appendLE(method)
            data.appendLE(UInt16(0)) // 00:00:00
            data.appendLE(UInt16(0x21)) // DOS 日期 1980-01-01
            data.appendLE(crc)
            data.appendLE(storedSize)
            data.appendLE(originalSize)
            data.appendLE(UInt16(name.count))
            data.appendLE(UInt16(0)) // 扩展字段长度
        }
    }

    private static let sizeError = CaptureError.io("ZIP 超出大小或条目数量上限，不支持 ZIP64。")
    private var contents = Data()
    private var entries: [Entry] = []
    private var centralSize = 0

    public init() {}

    public mutating func append(path: String, data: Data) throws {
        let isDirectory = path.hasSuffix("/")
        let name = Data(path.utf8)
        let components = (isDirectory ? path.dropLast() : path[...]).split(separator: "/", omittingEmptySubsequences: false)
        guard !name.isEmpty, name.count <= Int(UInt16.max), !path.contains("\\"), !path.contains(":"), !name.contains(0),
              components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }), !isDirectory || data.isEmpty else {
            throw CaptureError.io("ZIP 条目路径或目录数据无效。")
        }
        let limit = Int(UInt32.max)
        // 保留经典 ZIP 的 ZIP64 哨兵值。即使高度可压缩，原始文件大小也必须能写进 32 位字段。
        let newCentralSize = centralSize + 46 + name.count
        let headerSize = 30 + name.count
        guard entries.count + 1 < Int(UInt16.max), data.count < limit,
              contents.count + headerSize + newCentralSize + 22 < limit else { throw Self.sizeError }
        let deflated = Self.deflateIfSmaller(data)
        let payload = deflated ?? data
        guard contents.count + headerSize + payload.count + newCentralSize + 22 < limit else { throw Self.sizeError }

        let entry = Entry(name: name, isDirectory: isDirectory, method: deflated == nil ? 0 : 8,
                          crc: Self.crc32(data), storedSize: UInt32(payload.count),
                          originalSize: UInt32(data.count), offset: UInt32(contents.count))
        contents.appendLE(UInt32(0x04034b50))
        entry.appendFields(to: &contents)
        contents.append(name)
        contents.append(payload)
        entries.append(entry)
        centralSize = newCentralSize
    }

    public func finish() -> Data {
        var archive = contents
        for entry in entries {
            archive.appendLE(UInt32(0x02014b50))
            archive.appendLE(UInt16(0x0314)) // 创建平台 Unix，ZIP 版本 2.0
            entry.appendFields(to: &archive)
            archive.appendLE(UInt16(0)) // 注释长度
            archive.appendLE(UInt16(0)) // 起始磁盘
            archive.appendLE(UInt16(0)) // 内部属性
            archive.appendLE(entry.isDirectory ? UInt32(0o040755 << 16 | 0x10) : UInt32(0o100644 << 16))
            archive.appendLE(entry.offset)
            archive.append(entry.name)
        }
        archive.appendLE(UInt32(0x06054b50))
        archive.appendLE(UInt16(0)) // 当前磁盘
        archive.appendLE(UInt16(0)) // 中央目录所在磁盘
        archive.appendLE(UInt16(entries.count))
        archive.appendLE(UInt16(entries.count))
        archive.appendLE(UInt32(centralSize))
        archive.appendLE(UInt32(contents.count))
        archive.appendLE(UInt16(0)) // 归档注释长度
        return archive
    }

    private static func deflateIfSmaller(_ input: Data) -> Data? {
        guard input.count > 1 else { return nil }
        // COMPRESSION_ZLIB 在 Compression 中是 raw deflate。缓冲不足或压缩不划算时用原始字节。
        var output = Data(count: input.count - 1)
        let written = output.withUnsafeMutableBytes { destination in
            input.withUnsafeBytes { source in
                compression_encode_buffer(destination.bindMemory(to: UInt8.self).baseAddress!, destination.count,
                                          source.bindMemory(to: UInt8.self).baseAddress!, source.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        output.count = written
        return output
    }

    private static let crcTable: [UInt32] = (0..<256).map { value in
        (0..<8).reduce(UInt32(value)) { crc, _ in
            (crc >> 1) ^ (crc & 1 == 0 ? 0 : 0xedb8_8320)
        }
    }

    private static func crc32(_ data: Data) -> UInt32 {
        let crc = data.withUnsafeBytes { bytes in
            bytes.reduce(UInt32.max) { crc, byte in
                (crc >> 8) ^ crcTable[Int((crc ^ UInt32(byte)) & 0xff)]
            }
        }
        return ~crc
    }
}

private extension Data {
    mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
    }
}
