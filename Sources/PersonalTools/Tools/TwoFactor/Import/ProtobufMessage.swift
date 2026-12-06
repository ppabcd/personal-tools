import Foundation

struct ProtobufDecodingError: Error {}

/// Just enough of the protobuf wire format to read an authenticator export; no schema, no codegen.
struct ProtobufMessage {
    private let fields: [ProtobufField]

    init(decoding bytes: Data) throws {
        var cursor = ProtobufCursor(bytes: Array(bytes))
        var decodedFields: [ProtobufField] = []
        while !cursor.isAtEnd {
            decodedFields.append(try cursor.readField())
        }
        fields = decodedFields
    }

    func repeatedBytes(field number: Int) -> [Data] {
        fields.filter { $0.number == number }.compactMap(\.value.bytesValue)
    }

    func bytes(field number: Int) -> Data? {
        repeatedBytes(field: number).last
    }

    func string(field number: Int) -> String {
        bytes(field: number).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    func varint(field number: Int) -> UInt64? {
        fields.last { $0.number == number }?.value.varintValue
    }
}

struct ProtobufField {
    let number: Int
    let value: ProtobufValue
}

enum ProtobufValue {
    case varint(UInt64)
    case bytes(Data)
    case ignored

    var varintValue: UInt64? {
        guard case .varint(let number) = self else { return nil }
        return number
    }

    var bytesValue: Data? {
        guard case .bytes(let bytes) = self else { return nil }
        return bytes
    }
}

struct ProtobufCursor {
    private enum WireType: UInt64 {
        case varint = 0
        case fixed64 = 1
        case lengthDelimited = 2
        case fixed32 = 5
    }

    private static let fieldNumberShift: UInt64 = 3
    private static let wireTypeMask: UInt64 = 0x07
    private static let continuationBit: UInt8 = 0x80
    private static let payloadMask: UInt8 = 0x7F
    private static let maxVarintShift: UInt64 = 63

    private let bytes: [UInt8]
    private var position = 0

    init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    var isAtEnd: Bool { position >= bytes.count }

    mutating func readField() throws -> ProtobufField {
        let key = try readVarint()
        guard let wireType = WireType(rawValue: key & Self.wireTypeMask) else { throw ProtobufDecodingError() }
        let number = Int(key >> Self.fieldNumberShift)
        return ProtobufField(number: number, value: try readValue(of: wireType))
    }

    private mutating func readValue(of wireType: WireType) throws -> ProtobufValue {
        switch wireType {
        case .varint: return .varint(try readVarint())
        case .lengthDelimited: return .bytes(try readLengthDelimited())
        case .fixed64: return try skip(byteCount: 8)
        case .fixed32: return try skip(byteCount: 4)
        }
    }

    private mutating func readVarint() throws -> UInt64 {
        var result: UInt64 = 0
        for shift in stride(from: UInt64(0), through: Self.maxVarintShift, by: 7) {
            let byte = try readByte()
            result |= UInt64(byte & Self.payloadMask) << shift
            if byte & Self.continuationBit == 0 { return result }
        }
        throw ProtobufDecodingError()
    }

    private mutating func readLengthDelimited() throws -> Data {
        let length = Int(clamping: try readVarint())
        try ensureAvailable(length)
        defer { position += length }
        return Data(bytes[position..<position + length])
    }

    private mutating func readByte() throws -> UInt8 {
        try ensureAvailable(1)
        defer { position += 1 }
        return bytes[position]
    }

    private mutating func skip(byteCount: Int) throws -> ProtobufValue {
        try ensureAvailable(byteCount)
        position += byteCount
        return .ignored
    }

    private func ensureAvailable(_ byteCount: Int) throws {
        guard byteCount <= bytes.count - position else { throw ProtobufDecodingError() }
    }
}
