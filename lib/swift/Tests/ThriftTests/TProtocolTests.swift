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
}
