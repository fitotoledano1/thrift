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
import Gen_codegen_CodegenTest
import Thrift
import XCTest

/// What generated clients do with the replies of a server.
final class ClientTests: XCTestCase {
  /// The header of a reply; the defaults are right for a call of `notifications()`.
  private struct Header {
    var name = "notifications"
    var type = TMessageType.reply
    var sequenceID: Int32 = 0
  }

  private let factories: [(TTransport) -> TProtocol] = [
    { TBinaryProtocol(on: $0) }, { TCompactProtocol(on: $0) }, { TJSONProtocol(on: $0) }
  ]

  /// Writes a reply with the result 5.
  private func writeReply(_ header: Header, to proto: TProtocol) throws {
    try proto.writeMessageBegin(name: header.name, type: header.type,
                                sequenceID: header.sequenceID)
    try proto.writeStructBegin(name: "")
    try proto.writeFieldValue(Int32(5), name: "", type: .i32, id: 0)
    try proto.writeFieldStop()
    try proto.writeStructEnd()
    try proto.writeMessageEnd()
  }

  /// Has a client of each protocol call `notifications()` twice, and the server answer the
  /// first call as `answer` does. The second reply is right and has to arrive.
  private func assertFirstCallFails(with expected: TApplicationError, line: UInt = #line,
                                    answer: (TProtocol) throws -> Void) throws {
    for makeProtocol in factories {
      let replies = TMemoryBufferTransport()
      let server = makeProtocol(replies)
      try answer(server)
      try writeReply(Header(), to: server)

      let transport = TMemoryBufferTransport(readBuffer: replies.writeBuffer)
      let client = OnewayServiceClient(inoutProtocol: makeProtocol(transport))
      XCTAssertThrowsError(try client.notifications(), "\(server)", line: line) { error in
        XCTAssertEqual((error as? TApplicationError)?.error.thriftErrorCode,
                       expected.error.thriftErrorCode, "\(server): \(error)", line: line)
      }
      XCTAssertEqual(try client.notifications(), 5, "\(server)", line: line)
    }
  }

  func testReplyOfAnotherFunction() throws {
    try assertFirstCallFails(with: TApplicationError(error: .wrongMethodName(methodName: nil))) {
      try writeReply(Header(name: "notify"), to: $0)
    }
  }

  func testReplyToAnotherCall() throws {
    try assertFirstCallFails(with: TApplicationError(error: .badSequenceId)) {
      try writeReply(Header(sequenceID: 1), to: $0)
    }
  }

  func testMessageThatIsNoReply() throws {
    for type in [TMessageType.call, .oneway] {
      try assertFirstCallFails(with: TApplicationError(error: .invalidMessageType)) {
        try writeReply(Header(type: type), to: $0)
      }
    }
  }

  func testErrorOfTheServer() throws {
    // A server that cannot read the name of the function answers without it.
    for name in ["notifications", ""] {
      try assertFirstCallFails(with: TApplicationError(error: .protocolError)) {
        try $0.writeException(messageName: name, sequenceID: 0,
                              ex: TApplicationError(error: .protocolError))
      }
    }
  }
}
