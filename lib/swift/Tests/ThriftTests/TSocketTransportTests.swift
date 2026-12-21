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

  func testConnectsOverIPv4() throws {
    let (listener, port) = try listenOnLoopback(AF_INET)
    defer { close(listener) }
    XCTAssertNoThrow(try TSocketTransport(hostname: "127.0.0.1", port: port))
  }

  func testConnectsOverIPv6() throws {
    let (listener, port) = try listenOnLoopback(AF_INET6)
    defer { close(listener) }
    XCTAssertNoThrow(try TSocketTransport(hostname: "::1", port: port))
  }

  func testConnectThrowsWhenNothingListens() throws {
    let (listener, port) = try listenOnLoopback(AF_INET)
    close(listener)
    XCTAssertThrowsError(try TSocketTransport(hostname: "127.0.0.1", port: port)) { error in
      guard let error = error as? TTransportError, case .notOpen = error.error else {
        return XCTFail("Expected notOpen, got \(error)")
      }
    }
  }
}

/// Listens on the loopback address of `family` and returns the socket and
/// its port, or skips the test where the machine has no such address.
/// It is a free function so that `bind` is the socket call, not NSObject's
/// `bind(_:to:withKeyPath:options:)`.
private func listenOnLoopback(_ family: Int32) throws -> (Int32, Int) {
  #if os(Linux)
  let fd = socket(family, Int32(SOCK_STREAM.rawValue), 0)
  #else
  let fd = socket(family, SOCK_STREAM, 0)
  #endif
  guard fd >= 0 else {
    throw XCTSkip("No sockets of address family \(family) here")
  }
  var bound: Int32
  if family == AF_INET6 {
    var on: Int32 = 1
    setsockopt(fd, Int32(IPPROTO_IPV6), IPV6_V6ONLY, &on, socklen_t(MemoryLayout<Int32>.size))
    var addr = sockaddr_in6()
    #if !os(Linux)
    addr.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
    #endif
    addr.sin6_family = sa_family_t(AF_INET6)
    addr.sin6_addr = in6addr_loopback
    bound = withUnsafePointer(to: &addr) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in6>.size))
      }
    }
  } else {
    var addr = sockaddr_in()
    #if !os(Linux)
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    #endif
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")
    bound = withUnsafePointer(to: &addr) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
  }
  guard bound == 0, listen(fd, 1) == 0 else {
    close(fd)
    throw XCTSkip("No loopback address of address family \(family) here")
  }

  var address = sockaddr_storage()
  var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
  _ = withUnsafeMutablePointer(to: &address) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
  }
  let port = withUnsafeBytes(of: &address) { bytes -> UInt16 in
    family == AF_INET6
      ? bytes.load(as: sockaddr_in6.self).sin6_port
      : bytes.load(as: sockaddr_in.self).sin_port
  }
  return (fd, Int(UInt16(bigEndian: port)))
}
