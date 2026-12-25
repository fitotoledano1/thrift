Thrift Swift Library
=========================

License
-------
Licensed to the Apache Software Foundation (ASF) under one
or more contributor license agreements. See the NOTICE file
distributed with this work for additional information
regarding copyright ownership. The ASF licenses this file
to you under the Apache License, Version 2.0 (the
"License"); you may not use this file except in compliance
with the License. You may obtain a copy of the License at

  http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing,
software distributed under the License is distributed on an
"AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
KIND, either express or implied. See the License for the
specific language governing permissions and limitations
under the License.


## Requirements
Swift 6.0 or later, on macOS, iOS, tvOS, watchOS and Linux. The library and the
generated code build in the Swift 5 language mode. CI builds and tests them with
Swift 6.0.3 and 6.4.4 on Linux, and with the Swift of the default Xcode on macOS.

## Build
    swift build

## Test
    swift test

`make check` also generates code for the IDL files under `test/` and compiles
it; `codegen/run-Swift-Codegen-Tests.sh` does that on its own.

## Install Library
##### Swift Package Manager
Add the following to your Package.swift
```swift
dependencies: [
    .package(url: "https://github.com/apache/thrift.git", from: "0.26.0")
],
targets: [
    .target(name: "MyTarget", dependencies: [.product(name: "Thrift", package: "thrift")])
]
```

##### CocoaPods
Add the following to your Podfile
```ruby
    pod 'Thrift', :git => 'https://github.com/apache/thrift.git', :tag => 'v0.26.0'
```

## Thrift Compiler

You can compile IDL sources for Swift with the following command:

    thrift --gen swift thrift_file

## Client Example
```swift
do {
    let transport = try TSocketTransport(hostname: "localhost", port: 9090, connectTimeout: 5)
    transport.timeout = 10

    let proto = TBinaryProtocol(on: transport)
    let client = ThriftTestClient(inoutProtocol: proto)
    try client.testVoid()
} catch let error {
    print("\(error)")
}
```

The timeouts are in seconds. Without them, a client waits for its server for as long as it takes.

After an exception that the service declares, or a `TApplicationError`, the client can go on with
the next call. After any other error, close the transport and use a new one. `TSocketTransport`
closes itself when a read or a write fails, but not when the protocol gives up, for example because
of a limit (see below). The rest of the message has not been sent or read then, and the next call
would begin in the middle of it.

When a transport fails, for example because of a timeout, it throws a `TTransportError`. The binary
and the compact protocol wrap that in a `TProtocolError`, as its `underlyingError`:

```swift
} catch let error as TProtocolError {
    if case .timedOut? = (error.underlyingError as? TTransportError)?.error {
        print("The server has not answered in time")
    }
}
```

## Server Example
```swift
let server = try TSocketServer(port: 9090,
                               inProtocol: TBinaryProtocol.self,
                               outProtocol: TBinaryProtocol.self,
                               processor: ThriftTestProcessor(service: handler),
                               configuration: TConfiguration(maxMessageSize: 1024 * 1024),
                               clientTimeout: 60)
```

`TSocketServer` listens on all IPv4 addresses of the machine until you call `stop()`. It serves
each client on a thread of its own, so your handler has to guard what its calls share. You can
leave out the last two arguments: the `configuration` has the limits for messages (see below), and
after `clientTimeout` seconds without data the server ends a connection. `TFramedSocketServer` is
the same for clients that use `TFramedTransport`.

When a client has left, the server posts the notification `TSocketServerClientConnectionFinished` on
the main queue. So the main thread has to run that queue, for example with `dispatchMain()`.

## Limits
As in the other languages, the library limits what it reads from a peer. The limits are in the
`configuration` of a transport, a `TConfiguration`, and the protocols on top of it take them from
there:

```swift
let framed = TFramedTransport(transport: transport)
framed.configuration.maxMessageSize = 1024 * 1024
framed.configuration.maxContainerSize = 10000
```

| Property           | Default         | Limit |
| ------------------ | --------------- | ----- |
| `maxMessageSize`   | 104857600 bytes | The size of a message, or of a struct that is read outside of a message. |
| `maxFrameSize`     | 16384000 bytes  | The size of a frame in `TFramedTransport`. If `maxMessageSize` is smaller, that is the limit. |
| `recursionLimit`   | 64              | How deep structs may be nested. Holds for writing as well. |
| `maxContainerSize` | none            | The number of elements of a list, set or map. |

A message over a limit ends with a `TProtocolError`: `.depthLimit` for the `recursionLimit` and
`.sizeLimit` for the others. For a frame that is too large, `TFramedTransport` closes the connection
and throws a `TTransportError.sizeLimit`; the binary and the compact protocol make it a
`TProtocolError` with the same text. Raise a limit if your messages need it.

A transport of your own has the default limits. To make them adjustable, give it a property
`var configuration: TConfiguration`.

The generated code counts the structs that it reads. Code from an older compiler does not, so
generate it again. A protocol class of your own has to store `recursionDepth` to have this limit.

## Library Notes
- Eliminated Protocol Factories, They were only used in async clients and server implementations, where Generics provide a better alternative.
- Swifty Errors, All `TError` types have a nested `ErrorCode` Enum as well as some extra flavor where needed.
- Value typed everything.  `TTransport` operates on value typed `Data` rather than reference typed `NSData` or `UnsafeBufferPointer`s
- Swift 3 Named protocols.  Swift 3 naming conventions suggest the elimination of redundant words that can be inferred from variable/function signatures.  This renaming is applied throughout the Swift 3 library converting most naming conventions used in the Swift2/Cocoa library to Swift 3-esque naming conventions. eg.
```swift
func readString() throws -> String
func writeString(_ val: String) throws
```
have been renamed to eliminate redundant words:
```swift
func read() throws -> String
func write(_ val: String) throws
```

- Eliminated `THTTPTransport` that uses `NSURLConnection` due to it being deprecated and not available at all in Swift 3 for Linux.  `THTTPSessionTransport` from the Swift2/Cocoa library that uses `NSURLSession` leverages `URLSession`, providing both synchronous (with semaphores) and asynchronous behavior.
- Probably some More things I've missed here.

## Generator Notes
#### Generator Flags
| Flag          | Description           |
| ------------- |:-------------:|
| async_clients | Generate clients which invoke asynchronously via block syntax. The clients are called `<Service>AsyncClient` |
| no_strict*    | Generates non-strict structs      |
| namespaced     | Generate a directory for every IDL file, to be compiled as a module of its own that imports the ones of the included files. It has the name of the `namespace swift`, or of the file if there is none; the module is called the same, with `_` for characters that Swift does not allow in an identifier. Needed when two files declare the same name. |
| debug_descriptions | Allow use of debugDescription so the app can add description via a cateogory/extension      |
| log_unexpected | Log every time an unexpected field ID or type is encountered. |
| safe_enums     | Generate enum types with an `unknown` case (`unknownValue` if the IDL has a value of that name) to handle unspecified values rather than throw a serialization error  |

Without `namespaced`, the code for an IDL file and for the files it includes belongs in one Swift
module, where a name stands for one type. So the files must not define the same name twice, and a
type called like one of Swift's, such as `Data`, also replaces that one in the code for the included
files. With `namespaced`, every file has its own names.



*Most thrift libraries allow empty initialization of Structs, initializing `required` fields with nil/null/None (Python and Node generators).  Swift on the other hand requires initializers to initialize all non-Optional fields, and thus an initializer needs a value for every field that is neither `optional` nor has a default value in the IDL (unlike in the Swift 2/Cocoa generator).  In other languages, this allows the sending of NULL values in fields that are marked `required`, and thus will throw an error in Swift clients attempting to validate fields.  The `no_strict` option here will ignore the validation check, as well as behave similar to the Swift2/Cocoa generator and initialize required fields with empty initializers (where possible).


#### Default values
A field that nobody sets has its default value from the IDL, as in the other
languages. The initializer without the `optional` fields has the default values
as default arguments, an `optional` field starts with its default value instead
of `nil`, and so does a field that the data being read leaves out.

#### Recursive types
A struct can contain itself through an `optional` field, a container or a union.
If it contains itself through a field that is neither `optional` nor `required`,
that field is an Optional in Swift: otherwise nobody could construct a value.

## What's implemented
#### Library
##### Transports
- [x] TSocketTransport - CFSocket and PosixSocket variants available. CFSocket variant only currently available for Darwin platforms
- [x] TSSLSocketTransport - TLS 1.2 over TCP, checks the certificate and the host name. Currently only available for Darwin platforms
- [x] THTTPSessionTransport - On Linux, `URLSession` does not tell how much of a response has arrived. So the size of one without a `Content-Length` is checked when it is complete.
- [x] TSocketServer - Over TCP or a Unix domain socket
- [x] TFramedTransport
- [x] TMemoryBufferTransport
- [x] TFileTransport - A few variants using File handles and file descriptors.
- [x] TStreamTransport - Fully functional in Darwin, Foundation backing not yet completed in Linux (This limits TCFSocketTransport to Darwin)
- [ ] HTTPServer - Currently there is no lightweight  HTTPServer implementation the Swift Standard Library, so other 3rd party alternatives are required and out of scope for the Thrift library.  Examples using Perfect will be provided.
- [ ] Other (gz, etc)

##### Protocols
- [x] TBinaryProtocol
- [x] TCompactProtocol
- [x] TJSONProtocol

##### Generator
- [x] Code Complete Generator
- [x] Async clients
- [x] Documentation Generation - Generator will transplant IDL docs to Swift code for easy lookup in Xcode
- [x] Default Values
- [ ] no_strict mode - TODO
- [ ] Namespacing - Still haven't nailed down a good paradigm for namespacing.  It will likely involve creating subdirectories for different namespaces and expecting the developer to import each subdirectory as separate modules.  It could extend to creating SPM Package manifests with sub-modules within the generated module



## Example HTTP Server with Perfect
```swift
import PerfectLib
import PerfectHTTP
import PerfectHTTPServer
import Dispatch

let logQueue = DispatchQueue(label: "log", qos: .background, attributes: .concurrent)
let pQueue = DispatchQueue(label: "log", qos: .userInitiated, attributes: .concurrent)


class TPerfectServer<InProtocol: TProtocol, OutProtocol: TProtocol> {

 private var server = HTTPServer()
 private var processor: TProcessor

 init(address: String? = nil,
      path: String? = nil,
      port: Int,
      processor: TProcessor,
      inProtocol: InProtocol.Type,
      outProtocol: OutProtocol.Type) throws {

   self.processor = processor

   if let address = address {
     server.serverAddress = address
   }
   server.serverPort = UInt16(port)

   var routes = Routes()
   var uri = "/"
   if let path = path {
     uri += path
   }
   routes.add(method: .post, uri: uri) { request, response in
     pQueue.async {
       response.setHeader(.contentType, value: "application/x-thrift")

       let itrans = TMemoryBufferTransport()
       if let bytes = request.postBodyBytes {
         let data = Data(bytes: bytes)
         itrans.reset(readBuffer: data)
       }

       let otrans = TMemoryBufferTransport(flushHandler: { trans, buff in
         let array = buff.withUnsafeBytes {
           Array<UInt8>(UnsafeBufferPointer(start: $0, count: buff.count))
         }
         response.status = .ok
         response.setBody(bytes: array)
         response.completed()
       })

       let inproto = InProtocol(on: itrans)
       let outproto = OutProtocol(on: otrans)

       do {
         try processor.process(on: inproto, outProtocol: outproto)
         try otrans.flush()
       } catch {
         response.status = .badRequest
         response.completed()
       }
     }
   }
   server.addRoutes(routes)
 }

 func serve() throws {
   try server.start()
 }
}
```

#### Example Usage
```swift
class ServiceHandler : Service {
    ...
}
let server = try? TPerfectServer(port: 9090,
                                processor: ServiceProcessor(service: ServiceHandler()),
                                inProtocol: TBinaryProtocol.self,
                                outProtocol: TBinaryProtocol.self)

try? server?.serve()
```
