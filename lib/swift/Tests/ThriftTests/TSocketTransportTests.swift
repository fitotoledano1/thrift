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

#if os(Linux)
import Glibc
#else
import Darwin
#endif

import Foundation
import XCTest
@testable import Thrift

/// Tests TSocketTransport against the other end of a socket pair.
class TSocketTransportTests: XCTestCase {
  var transport: TSocketTransport!
  var peer: Int32 = -1

  override func setUp() {
    super.setUp()
    var fds: [Int32] = [-1, -1]
    #if os(Linux)
    let type = Int32(SOCK_STREAM.rawValue)
    #else
    let type = SOCK_STREAM
    #endif
    XCTAssertEqual(socketpair(AF_UNIX, type, 0, &fds), 0)
    transport = TSocketTransport(socketDescriptor: fds[0])
    peer = fds[1]
  }

  override func tearDown() {
    transport = nil
    if peer >= 0 {
      close(peer)
    }
    super.tearDown()
  }

  func testReadAllStopsAtTheRequestedSizeAfterAShortRead() throws {
    let start = Array("ab".utf8)
    XCTAssertEqual(write(peer, start, start.count), start.count)
    let peer = self.peer
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) {
      let rest = Array("cdefgh".utf8)
      _ = write(peer, rest, rest.count)
    }

    XCTAssertEqual(try transport.readAll(size: 4), Data("abcd".utf8))
    XCTAssertEqual(try transport.read(size: 16), Data("efgh".utf8))
  }

  func testReadAllThrowsAtEndOfFile() {
    let start = Array("ab".utf8)
    XCTAssertEqual(write(peer, start, start.count), start.count)
    close(peer)
    peer = -1

    XCTAssertThrowsError(try transport.readAll(size: 4)) { error in
      guard let error = error as? TTransportError, case .endOfFile = error.error else {
        return XCTFail("Expected endOfFile, got \(error)")
      }
    }
  }

  func testReadAndWriteReportSocketErrors() {
    let invalid = TSocketTransport(socketDescriptor: -1)
    XCTAssertThrowsError(try invalid.read(size: 4))
    XCTAssertThrowsError(try invalid.write(data: Data([1, 2, 3])))
  }
}
