/*
 * Licensed to the Apache Software Foundation (ASF) under one
 * or more contributor license agreements. See the NOTICE file
 * distributed with this work for additional information
 * regarding copyright ownership. The ASF licenses this file
 * to you under the Apache License, Version 2.0 (the
 * "License"); you may not use this file except in compliance
 * with the License. You may obtain a copy of the License at
 *
 *   http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing,
 * software distributed under the License is distributed on an
 * "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
 * KIND, either express or implied. See the License for the
 * specific language governing permissions and limitations
 * under the License.
 */

import Foundation
import XCTest
@testable import Thrift

/// What all protocols have in common.
class TProtocolTests: XCTestCase {
  let transport = TMemoryBufferTransport()

  private var protocols: [TProtocol] {
    return [TBinaryProtocol(on: transport), TCompactProtocol(on: transport),
            TJSONProtocol(on: transport)]
  }

  /// Hands the protocols what they have written.
  private func turnAround() {
    transport.reset(readBuffer: transport.writeBuffer)
  }

  func testSkipTakesAnyBytesInAString() throws {
    // A string and a binary have the same type, so an unknown field can hold either.
    for proto in protocols {
      for value in [Data([0xFF, 0x00, 0xC3]), Data(), "no base64!"] as [TSerializable] {
        try proto.writeStructBegin(name: "S")
        try proto.writeFieldValue(value, name: "", type: .string, id: 1)
        try proto.writeFieldValue(Int32(7), name: "", type: .i32, id: 2)
        try proto.writeFieldStop()
        try proto.writeStructEnd()
        turnAround()
        XCTAssertNoThrow(try proto.skip(type: .struct), "\(proto) \(value)")
        XCTAssertEqual(transport.bytesRemainingInBuffer, 0, "\(proto) \(value)")
      }
    }
  }

  /// A message with a struct that has a field of every kind.
  private func writeMessage(to proto: TProtocol) throws {
    try proto.writeMessageBegin(name: "f", type: .call, sequenceID: 1)
    try proto.writeStructBegin(name: "S")
    let values: [TSerializable] = [true, Int8.min, Int16.max, Int32.min, Int64.max, 0.1, "text",
                                   Data([1, 2]), UUID(), TList<Bool>([true, false]),
                                   TSet<Int32>([1]), TMap<String, Int32>(["a": 1])]
    for (id, value) in zip(Int32(1)..., values) {
      try proto.writeFieldValue(value, name: "", type: value.thriftType, id: id)
    }
    try proto.writeFieldStop()
    try proto.writeStructEnd()
    try proto.writeMessageEnd()
  }

  private func readMessage(from proto: TProtocol) throws -> String {
    let (name, _, _) = try proto.readMessageBegin()
    try proto.skip(type: .struct)
    try proto.readMessageEnd()
    return name
  }

  func testReadsTheNextMessageAfterAnError() throws {
    for proto in protocols {
      try writeMessage(to: proto)
      let message = transport.writeBuffer
      transport.clear()
      // The input ends too early, at every place that there is.
      for size in 0..<message.count {
        transport.reset(readBuffer: message.prefix(size))
        XCTAssertThrowsError(try readMessage(from: proto), "\(proto) \(size)")
        transport.reset(readBuffer: message)
        XCTAssertEqual(try readMessage(from: proto), "f", "\(proto) \(size)")
      }
      // One byte is wrong. That is not always an error, such as in the text of a string.
      for index in message.indices {
        for byte: UInt8 in [0, 0x2D, 0xFF] {
          var damaged = message
          damaged[index] = byte
          transport.reset(readBuffer: damaged)
          _ = try? readMessage(from: proto)
          transport.reset(readBuffer: message)
          XCTAssertEqual(try readMessage(from: proto), "f", "\(proto) \(index) \(byte)")
        }
      }
    }
  }

  func testReadsTheNextReplyAfterAnException() throws {
    for proto in protocols {
      try proto.writeException(messageName: "f", sequenceID: 1,
                               ex: TApplicationError(error: .internalError, message: "failed"))
      try writeMessage(to: proto)
      turnAround()
      XCTAssertThrowsError(try proto.readResultMessageBegin()) { error in
        XCTAssertEqual((error as? TApplicationError)?.message, "failed", "\(proto)")
      }
      XCTAssertEqual(try readMessage(from: proto), "f", "\(proto)")
    }
  }

  func testWritesTheNextMessageAfterAnError() throws {
    let proto = TCompactProtocol(on: BrokenTransport())
    try proto.writeFieldBegin(name: "", type: .bool, fieldID: 1)
    XCTAssertThrowsError(try proto.write(true))

    proto.transport = transport
    try proto.writeMessageBegin(name: "", type: .call, sequenceID: 0)
    let header = transport.writeBuffer.count
    try TList<Bool>([true]).write(to: proto)
    XCTAssertEqual(transport.writeBuffer.dropFirst(header), Data([0x12, 0x01]))
  }
}

private struct BrokenTransport: TTransport {
  func read(size: Int) throws -> Data { throw TTransportError(error: .notOpen) }
  func write(data: Data) throws { throw TTransportError(error: .notOpen) }
  func flush() throws { }
}
