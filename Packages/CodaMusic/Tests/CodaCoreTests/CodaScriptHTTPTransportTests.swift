import XCTest
import Foundation
@testable import CodaCore

/// Pure policy/serialization/local response bytes only. NEVER opens a socket.
final class CodaScriptHTTPTransportTests: XCTestCase {
    func testScriptURLPolicyDoesNotExpandMediaOrImportPolicy() throws {
        for text in ["http://unit.test/a", "http://unit.test:8080/a", "https://unit.test:8443/a"] {
            let url = try XCTUnwrap(URL(string: text))
            XCTAssertTrue(CodaSourceNetworkPolicy.allowedRequestURL(url))
            XCTAssertFalse(CodaSourceNetworkPolicy.allowedURL(url))
        }
        for text in ["http://127.0.0.1/", "http://10.0.0.1/", "http://169.254.169.254/", "http://100.100.100.200/", "http://192.0.2.1/", "http://198.18.0.1/", "http://[::1]/", "http://localhost/", "http://unit.local/", "http://user:pass@unit.test/", "http://unit.test:0/", "http://unit.test:65536/", "http://0177.0.0.1/"] {
            if let url = URL(string: text) { XCTAssertFalse(CodaSourceNetworkPolicy.allowedRequestURL(url)) }
        }
        XCTAssertTrue(CodaSourceNetworkPolicy.allowedURL(try XCTUnwrap(URL(string: "https://unit.test/"))))
    }
    func testMethodsAndScriptOwnedHeadersHaveNoFramingOverride() throws {
        for method in ["GET", "HEAD", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"] { XCTAssertTrue(CodaSourceNetworkPolicy.allowedRequestMethod(method)) }
        for method in ["CONNECT", "TRACE", "get", "GET\r\nX: y"] { XCTAssertFalse(CodaSourceNetworkPolicy.allowedRequestMethod(method)) }
        XCTAssertNoThrow(try CodaSourceNetworkPolicy.validateRequestHeaders(["Authorization":"Bearer fixture-only", "Cookie":"fixture=local", "X-Signature":"local", "Origin":"null"]))
        for name in ["Host", "Content-Length", "Transfer-Encoding", "Connection", "TE", "Trailer", "Upgrade", "Proxy-Authorization", "Proxy-X", "Bad Name", "X\r\nY"] {
            XCTAssertThrowsError(try CodaSourceNetworkPolicy.validateRequestHeaders([name:"fixture"]))
        }
        XCTAssertThrowsError(try CodaSourceNetworkPolicy.validateRequestHeaders(["X-Test":"a\r\nb"]))
        XCTAssertThrowsError(try CodaSourceNetworkPolicy.validateRequestHeaders(["Accept":"a", "accept":"b"]))
        XCTAssertThrowsError(try CodaSourceNetworkPolicy.validateRequestHeaders(["X-Test":String(repeating:"x",count:8193)]))
        XCTAssertFalse(CodaSourceNetworkPolicy.safeHeader("Authorization", "fixture-only"))
    }
    func testRequestBytesAndBodyLimitsWithoutNetwork() throws {
        let url = try XCTUnwrap(URL(string:"http://unit.test:8080/a%20b?q=x%20y"))
        let bytes = try CodaPinnedHTTP.requestPayload(url:url, method:"PATCH", headers:["Authorization":"Bearer fixture-only"], body:Data("abc".utf8))
        let text = try XCTUnwrap(String(data:bytes, encoding:.utf8))
        XCTAssertTrue(text.hasPrefix("PATCH /a%20b?q=x%20y HTTP/1.1\r\nHost: unit.test:8080\r\n"))
        XCTAssertTrue(text.contains("Content-Length: 3\r\n")); XCTAssertTrue(text.hasSuffix("\r\n\r\nabc"))
        XCTAssertFalse(text.contains("Cookie:"))
        XCTAssertThrowsError(try CodaPinnedHTTP.requestPayload(url:url,method:"GET",headers:[:],body:Data()))
        XCTAssertThrowsError(try CodaPinnedHTTP.requestPayload(url:url,method:"POST",headers:[:],body:Data(repeating:0,count:256*1024+1)))
        let identity = try CodaPinnedHTTP.requestPayload(url:url,method:"GET",headers:["accept-encoding":"identity"],body:nil)
        XCTAssertFalse(String(decoding:identity,as:UTF8.self).contains("Accept-Encoding: gzip"))
    }
    func testKeepAliveFixedLengthCompletesWithoutEOFButPartialDoesNot() throws {
        var stream = CodaScriptHTTPResponse.Stream()
        XCTAssertNil(try stream.append(Data("HTTP/1.1 200 OK\r\nConnection: keep-alive\r\nContent-Length: 3\r\n\r\nab".utf8)))
        let result = try XCTUnwrap(stream.append(Data("c".utf8)))
        XCTAssertEqual(result["body"] as? String, "abc")
        // A terminal stream cannot accept a second response or extra body bytes.
        XCTAssertThrowsError(try stream.append(Data("x".utf8)))
        var partial = CodaScriptHTTPResponse.Stream()
        XCTAssertNil(try partial.append(Data("HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\nab".utf8)))
        XCTAssertThrowsError(try partial.append(Data(), endOfStream: true))
    }

    func testKeepAliveHEADAndNoBodyStatusesCompleteAtHeaders() throws {
        var head = CodaScriptHTTPResponse.Stream(headOnly: true)
        XCTAssertNil(try head.append(Data("HTTP/1.1 200 OK\r\nContent-Length: 12345\r\nConnection: keep-alive\r\n".utf8)))
        XCTAssertEqual(try XCTUnwrap(head.append(Data("\r\n".utf8)))["body"] as? String, "")
        var noBody = CodaScriptHTTPResponse.Stream()
        XCTAssertNotNil(try noBody.append(Data("HTTP/1.1 204 No Content\r\n\r\n".utf8)))
        var conflict = CodaScriptHTTPResponse.Stream(headOnly: true)
        XCTAssertThrowsError(try conflict.append(Data("HTTP/1.1 200 OK\r\nContent-Length: 0\r\nTransfer-Encoding: chunked\r\n\r\n".utf8)))
        var extra = CodaScriptHTTPResponse.Stream(headOnly: true)
        XCTAssertThrowsError(try extra.append(Data("HTTP/1.1 200 OK\r\n\r\nx".utf8)))
    }

    func testKeepAliveChunkedWaitsForFinalTrailerCRLF() throws {
        var stream = CodaScriptHTTPResponse.Stream()
        XCTAssertNil(try stream.append(Data("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\nConnection: keep-alive\r\n\r\n3\r\nab".utf8)))
        XCTAssertNil(try stream.append(Data("c\r\n0\r\nX-Fixture: local\r\n".utf8)))
        XCTAssertNil(try stream.append(Data("\r".utf8)))
        XCTAssertEqual(try XCTUnwrap(stream.append(Data("\n".utf8)))["body"] as? String, "abc")
        var partial = CodaScriptHTTPResponse.Stream()
        XCTAssertNil(try partial.append(Data("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n".utf8)))
        XCTAssertThrowsError(try partial.append(Data(), endOfStream: true))
    }

    func testCloseDelimitedRequiresActualEOF() throws {
        var stream = CodaScriptHTTPResponse.Stream()
        XCTAssertNil(try stream.append(Data("HTTP/1.1 200 OK\r\nConnection: keep-alive\r\n\r\na".utf8)))
        XCTAssertNil(try stream.append(Data("bc".utf8)))
        XCTAssertEqual(try XCTUnwrap(stream.append(Data(), endOfStream: true))["body"] as? String, "abc")
    }

    func testIncrementalFramingPreservesStrictRejections() throws {
        for wire in [
            "HTTP/1.1 200 OK\r\nContent-Length: 1\r\n\r\nab",
            "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\nx",
            "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\nContent-Length: 0\r\n\r\n",
            "HTTP/1.1 200 OK\r\nContent-Length: 0\r\ncontent-length: 0\r\n\r\n",
            "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n1;ext=x\r\na\r\n0\r\n\r\n",
            "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n0\r\nContent-Length: 0\r\n\r\n",
            "HTTP/1.1 302 Found\r\nContent-Length: 0\r\n\r\n"
        ] {
            var stream = CodaScriptHTTPResponse.Stream()
            XCTAssertThrowsError(try stream.append(Data(wire.utf8)))
        }
        var limit = CodaScriptHTTPResponse.Stream()
        XCTAssertThrowsError(try limit.append(Data("HTTP/1.1 200 OK\r\nContent-Length: \(CodaScriptHTTPResponse.encodedLimit + 1)\r\n\r\n".utf8)))
    }

    func testEveryTwoPartBoundaryForFixedAndChunked() throws {
        for wire in [
            "HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\nabc",
            "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n0\r\nX-Fixture: local\r\n\r\n"
        ] {
            let bytes = Data(wire.utf8)
            for cut in 0...bytes.count {
                var stream = CodaScriptHTTPResponse.Stream()
                let first = try stream.append(Data(bytes.prefix(cut)))
                let last = try stream.append(Data(bytes.dropFirst(cut)))
                XCTAssertEqual(try XCTUnwrap(first ?? last)["body"] as? String, "abc")
            }
        }
    }

    func testCompressedContentLengthCompletesWithoutEOF() throws {
        let compressed = try XCTUnwrap(Data(base64Encoded: "H4sIAAAAAAACA6tWSsusKCktSlWyKikqTa0FAEKPHNoQAAAA"))
        var stream = CodaScriptHTTPResponse.Stream()
        XCTAssertNil(try stream.append(Data("HTTP/1.1 200 OK\r\nContent-Encoding: gzip\r\nContent-Length: \(compressed.count)\r\n\r\n".utf8)))
        XCTAssertNil(try stream.append(Data(compressed.dropLast())))
        XCTAssertEqual(try XCTUnwrap(stream.append(Data(compressed.suffix(1))))["body"] as? String, "{\"fixture\":true}")
    }

    func testLocalCompressedVectorsAndStrictFraming() throws {
        let expected = Data("{\"fixture\":true}".utf8)
        for (coding,encoded) in [("gzip","H4sIAAAAAAACA6tWSsusKCktSlWyKikqTa0FAEKPHNoQAAAA"),("deflate","eJyrVkrLrCgpLUpVsiopKk2tBQAz+wY+"),("deflate","q1ZKy6woKS1KVbIqKSpNrQUA")] {
            let data = try XCTUnwrap(Data(base64Encoded:encoded))
            XCTAssertEqual(try CodaScriptHTTPResponse.decode(data,coding:coding), expected)
            var wire = Data("HTTP/1.1 200 OK\r\nContent-Encoding: \(coding)\r\nContent-Length: \(data.count)\r\nSet-Cookie: fixture=discard\r\n\r\n".utf8); wire.append(data)
            let response = try CodaScriptHTTPResponse.parse(wire)
            XCTAssertEqual(response["body"] as? String, String(decoding:expected,as:UTF8.self))
            let headers = try XCTUnwrap(response["headers"] as? [String:String])
            XCTAssertNil(headers["set-cookie"]); XCTAssertNil(headers["content-length"]); XCTAssertNil(headers["content-encoding"])
            XCTAssertThrowsError(try CodaScriptHTTPResponse.decode(Data(data.dropLast()),coding:coding))
            var trailing = data; trailing.append(0)
            XCTAssertThrowsError(try CodaScriptHTTPResponse.decode(trailing,coding:coding))
        }
        for wire in ["HTTP/1.1 302 Found\r\n\r\n", "HTTP/1.1 200 OK\r\nContent-Encoding: br\r\n\r\n", "HTTP/1.1 200 OK\r\nContent-Encoding: gzip\r\ncontent-encoding: gzip\r\n\r\n", "HTTP/1.1 200 OK\r\nContent-Length: 0\r\nTransfer-Encoding: chunked\r\n\r\n"] {
            XCTAssertThrowsError(try CodaScriptHTTPResponse.parse(Data(wire.utf8)))
        }
    }
}
