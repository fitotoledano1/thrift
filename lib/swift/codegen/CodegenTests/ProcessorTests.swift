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

private struct HandlerFailure: Error {}

private final class OnewayHandler: OnewayService {
  var texts: [String] = []

  func notify(text: String) throws {
    texts.append(text)
    if text == "fail" {
      throw HandlerFailure()
    }
  }

  func notifications() throws -> Int32 {
    return Int32(texts.count)
  }
}

final class ProcessorTests: XCTestCase {
  func testOnewayFunctionCallsTheHandlerAndWritesNoReply() throws {
    let handler = OnewayHandler()
    let transport = ProcessorTransport(processor: OnewayServiceProcessor(service: handler))
    let client = OnewayServiceClient(inoutProtocol: TBinaryProtocol(on: transport))

    try client.notify(text: "hello")

    XCTAssertEqual(handler.texts, ["hello"])
    XCTAssertEqual(transport.lastReply, Data())
    XCTAssertEqual(try client.notifications(), 1)
  }

  func testErrorInOnewayHandlerWritesNoReply() throws {
    let handler = OnewayHandler()
    let transport = ProcessorTransport(processor: OnewayServiceProcessor(service: handler))
    let client = OnewayServiceClient(inoutProtocol: TBinaryProtocol(on: transport))

    XCTAssertNoThrow(try client.notify(text: "fail"))

    XCTAssertEqual(transport.lastReply, Data())
    XCTAssertEqual(try client.notifications(), 1)
  }
}
