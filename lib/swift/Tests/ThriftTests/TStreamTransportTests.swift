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

#if !os(Linux)
/// Tests TStreamTransport over a bound stream pair whose small buffer forces
/// short reads and short writes.
class TStreamTransportTests: XCTestCase {
  var reader: TStreamTransport!
  var writer: TStreamTransport!

  override func setUp() {
    super.setUp()
    var input: InputStream?
    var output: OutputStream?
    Stream.getBoundStreams(withBufferSize: 4, inputStream: &input, outputStream: &output)
    input!.open()
    output!.open()
    reader = TStreamTransport(inputStream: input)
    writer = TStreamTransport(outputStream: output)
  }

  override func tearDown() {
    reader = nil
    writer = nil
    super.tearDown()
  }

  func testShortReadsAndWritesKeepTheData() throws {
    let message = Data("abcdefghij".utf8)
    let writer = self.writer!
    let written = expectation(description: "written")
    DispatchQueue.global().async {
      // A do-catch keeps this closure non-throwing; a try inside
      // XCTAssertNoThrow would not.
      do {
        try writer.write(data: message)
      } catch {
        XCTFail("write(data:) threw \(error)")
      }
      written.fulfill()
    }

    XCTAssertEqual(try reader.readAll(size: 6), Data("abcdef".utf8))
    XCTAssertEqual(try reader.read(size: 4), Data("ghij".utf8))
    wait(for: [written], timeout: 5)
  }
}
#endif
