import XCTest
import IOKit
@testable import USBIPDCore
import Common

final class BulkZeroLengthTests: XCTestCase {
    private let communicator = USBDeviceCommunicatorImplementation(deviceClaimManager: UserspaceDeviceClaimManager())

    private func request(_ type: USBTransferType, _ direction: USBTransferDirection) -> USBRequestBlock {
        USBRequestBlock(seqnum: 1, devid: 1, direction: direction, endpoint: 1,
                        transferType: type, transferFlags: 0, bufferLength: 0)
    }

    func testZeroLengthValidation() {
        XCTAssertNoThrow(try communicator.validateRequest(request(.bulk, .out), expectedType: .bulk))
        XCTAssertThrowsError(try communicator.validateRequest(request(.bulk, .in), expectedType: .bulk))
        XCTAssertThrowsError(try communicator.validateRequest(request(.interrupt, .out), expectedType: .interrupt))
        XCTAssertThrowsError(try communicator.validateRequest(request(.interrupt, .in), expectedType: .interrupt))
    }

    func testExplicitZeroLengthSubmitWritesOnceAfterAlignedPayload() throws {
        let submit = USBIPSubmitRequest(seqnum: 2, devid: 1, direction: 0, ep: 1,
                                        transferFlags: 0, transferBufferLength: 0)
        let decoded = try USBIPSubmitRequest.decode(from: submit.encode())
        XCTAssertNil(decoded.transferBuffer)

        var writes: [Data] = []
        func record(_ buffer: UnsafeMutableRawPointer, _ count: UInt32) -> IOReturn {
            writes.append(Data(bytes: buffer, count: Int(count)))
            return kIOReturnSuccess
        }
        let payload = Data(repeating: 42, count: 512)
        _ = try IOKitUSBInterface.writeBulkOut(data: payload, length: 512, write: record)
        XCTAssertEqual(writes, [payload])
        _ = try IOKitUSBInterface.writeBulkOut(
            data: decoded.transferBuffer, length: decoded.transferBufferLength, write: record)
        XCTAssertEqual(writes, [payload, Data()])
    }

    func testEmptyDataPropagatesPipeFailure() throws {
        let result = try IOKitUSBInterface.writeBulkOut(data: Data(), length: 0) { _, length in
            XCTAssertEqual(length, 0)
            return kIOReturnNoDevice
        }
        XCTAssertEqual(result, kIOReturnNoDevice)
    }

    func testLengthMismatchCannotSendAnAccidentalZeroLengthPacket() {
        func unexpectedWrite(_: UnsafeMutableRawPointer, _: UInt32) -> IOReturn {
            XCTFail("Malformed requests must not reach the device")
            return kIOReturnSuccess
        }
        XCTAssertThrowsError(try IOKitUSBInterface.writeBulkOut(data: nil, length: 1, write: unexpectedWrite))
        XCTAssertThrowsError(try IOKitUSBInterface.writeBulkOut(data: Data([1]), length: 0, write: unexpectedWrite))
    }
}
