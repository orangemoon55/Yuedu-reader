import XCTest
import Foundation
import Security
@testable import CodaCore

/// Native regression sources. They require an iOS test host; Node is NOT a
/// substitute for these WKWebView/Security/zlib execution paths.
@MainActor
final class ReadccCodaLXBridgeCompletionTests: XCTestCase {
    func testSecureRandomBoundsAndZlibRoundTrips() throws {
        XCTAssertEqual(LXNativeCrypto.randomBytes(count: 0), "")
        XCTAssertNil(LXNativeCrypto.randomBytes(count: -1))
        XCTAssertNil(LXNativeCrypto.randomBytes(count: LXNativeCrypto.maximumInputBytes + 1))
        let random = try XCTUnwrap(Data(base64Encoded: try XCTUnwrap(LXNativeCrypto.randomBytes(count: 32))))
        XCTAssertEqual(random.count, 32)
        let input = Data("LX native ✓".utf8)
        for (encode, decode) in [("gzip", "gunzip"), ("deflate", "inflate"), ("deflateRaw", "inflateRaw")] {
            let encoded = try XCTUnwrap(LXNativeCrypto.zlib(data: input.base64EncodedString(), operation: encode))
            let result = try XCTUnwrap(LXNativeCrypto.zlib(data: encoded, operation: decode))
            XCTAssertEqual(Data(base64Encoded: result), input)
            var trailing = try XCTUnwrap(Data(base64Encoded: encoded)); trailing.append(0)
            XCTAssertNil(LXNativeCrypto.zlib(data: trailing.base64EncodedString(), operation: decode))
            let truncated = try XCTUnwrap(Data(base64Encoded: encoded)).dropLast()
            XCTAssertNil(LXNativeCrypto.zlib(data: Data(truncated).base64EncodedString(), operation: decode))
        }
        XCTAssertNil(LXNativeCrypto.zlib(data: "!", operation: "inflate"))
        XCTAssertNil(LXNativeCrypto.zlib(data: "", operation: "execute"))
        let oversized = Data(repeating: 0, count: LXNativeCrypto.maximumInputBytes + 1)
        XCTAssertNil(LXNativeCrypto.zlib(data: oversized.base64EncodedString(), operation: "gzip"))
    }

    func testAESModeWidthsAndRSAOversizeAreRejectedWithoutTruncation() throws {
        let input = Data(repeating: 1, count: 16).base64EncodedString()
        let iv = Data(repeating: 0, count: 16).base64EncodedString()
        for (bits, count) in [(128, 16), (192, 24), (256, 32)] {
            for block in ["cbc", "ecb"] {
                let mode = "aes-\(bits)-\(block)"
                let key = Data(repeating: 0, count: count).base64EncodedString()
                XCTAssertNotNil(LXNativeCrypto.aesEncrypt(data: input, key: key, iv: iv, mode: mode))
                let wrong = Data(repeating: 0, count: count == 16 ? 24 : 16).base64EncodedString()
                XCTAssertNil(LXNativeCrypto.aesEncrypt(data: input, key: wrong, iv: iv, mode: mode))
            }
        }
        let privateKey = try XCTUnwrap(SecKeyCreateRandomKey([
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits as String: 1024
        ] as CFDictionary, nil))
        let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(privateKey))
        let der = try XCTUnwrap(SecKeyCopyExternalRepresentation(publicKey, nil)) as Data
        let size = SecKeyGetBlockSize(publicKey)
        for length in [size - 1, size] {
            XCTAssertNotNil(LXNativeCrypto.rsaEncrypt(data: Data(repeating: 1, count: length).base64EncodedString(), publicKey: der.base64EncodedString()))
        }
        XCTAssertNil(LXNativeCrypto.rsaEncrypt(data: Data(repeating: 1, count: size + 1).base64EncodedString(), publicKey: der.base64EncodedString()))
    }

    func testWKRequestNullPrimitivesAndViewsHaveExactBodyBytes() async throws {
        let script = #"""
        lx.on(lx.EVENT_NAMES.request, async () => {
          const send=(path,body,has=true)=>new Promise((resolve,reject)=>{
            const options={method:'POST'}; if(has) options.body=body;
            lx.request('https://example.test/'+path,options,(e,r,b)=>e?reject(e):resolve(b));
          });
          await send('none',undefined,false); await send('null',null);
          await send('false',false); await send('zero',0);
          const bytes=new Uint8Array([9,0,127,255,8]);
          await send('view',new DataView(bytes.buffer,1,3));
          await send('buffer',new Uint8Array([0,127,255]).buffer);
          return {ok:true};
        });
        lx.send(lx.EVENT_NAMES.inited,{sources:{wy:{actions:['search'],qualitys:['128k']}}});
        """#
        var requests = 0
        let runtime = try await LXScriptRuntime.load(script: script, httpTransport: { url, _, _, body, _, _ in
            requests += 1
            switch url.lastPathComponent {
            case "none": XCTAssertNil(body)
            case "null": XCTAssertEqual(body, Data("null".utf8))
            case "false": XCTAssertEqual(body, Data("false".utf8))
            case "zero": XCTAssertEqual(body, Data("0".utf8))
            default: XCTAssertEqual(body, Data([0,127,255]))
            }
            return ["statusCode":200,"headers":[:] as [String:String],"body":"{}"]
        })
        defer { runtime.close() }
        _ = try await runtime.invoke(action:"search",provider:"wy",infoJSON:"{}")
        XCTAssertEqual(requests,6)
    }

    func testCancelledHTTPKeepsItsSlotUntilTransportTerminates() async throws {
        let script = #"""
        const cancels=[];
        lx.on(lx.EVENT_NAMES.request, async ({info}) => {
          if(info.phase==='start') {
            for(let i=0;i<8;i++) cancels.push(lx.request('https://example.test/held',{},()=>{}));
            return {started:true};
          }
          for(const cancel of cancels) cancel();
          return await new Promise(resolve=>lx.request('https://example.test/ninth',{},e=>resolve({rejected:!!e})));
        });
        lx.send(lx.EVENT_NAMES.inited,{sources:{wy:{actions:['search'],qualitys:['128k']}}});
        """#
        let started = expectation(description: "eight actual transport tasks")
        started.expectedFulfillmentCount = 8
        var holds: [CheckedContinuation<[String: Any], Error>] = []
        let runtime = try await LXScriptRuntime.load(script: script, httpTransport: { _, _, _, _, _, _ in
            return try await withCheckedThrowingContinuation { continuation in
                holds.append(continuation); started.fulfill()
            }
        })
        defer {
            for continuation in holds { continuation.resume(throwing: CancellationError()) }
            runtime.close()
        }
        _ = try await runtime.invoke(action:"search",provider:"wy",infoJSON:#"{"phase":"start"}"#)
        await fulfillment(of: [started], timeout: 2)
        XCTAssertEqual(runtime.activeHTTPCount,8)
        let raw = try await runtime.invoke(action:"search",provider:"wy",infoJSON:#"{"phase":"cancel"}"#)
        let result = try XCTUnwrap(JSONSerialization.jsonObject(with:Data(raw.utf8)) as? [String:Any])
        XCTAssertEqual(result["rejected"] as? Bool,true)
        XCTAssertEqual(runtime.activeHTTPCount,8,"Cancelled non-terminated tasks must remain counted")
        for continuation in holds { continuation.resume(throwing:CancellationError()) }
        holds.removeAll()
        for _ in 0..<100 where runtime.activeHTTPCount != 0 { await Task.yield() }
        XCTAssertEqual(runtime.activeHTTPCount,0)
    }

    func testCryptoBudgetRenewsAndChargesBothDirections() {
        var budget = CodaSourceCryptoBudget()
        for _ in 0..<CodaSourceCryptoBudget.maximumCalls { XCTAssertTrue(budget.consume(inputBytes: 1, now: 10)) }
        XCTAssertFalse(budget.consume(inputBytes: 1, now: 10.5))
        XCTAssertTrue(budget.consume(inputBytes: 1, now: 11))
        XCTAssertTrue(budget.chargeOutput(CodaSourceCryptoBudget.maximumBytes - 1))
        XCTAssertFalse(budget.chargeOutput(1))
        XCTAssertTrue(budget.consume(inputBytes: 1, now: 12))
        XCTAssertFalse(budget.consume(inputBytes: -1, now: 12))
    }

    func testActualWKBridgeUsesNativeRandomZlibAndRenewableCalls() async throws {
        let script = #"""
        lx.on(lx.EVENT_NAMES.request, () => {
          for(let i=0;i<100;i++) lx.utils.crypto.md5('fixture');
          const random=lx.utils.crypto.randomBytes(32);
          const text='LX native ✓';
          const round=lx.utils.buffer.bufToString(lx.utils.zlib.gunzip(lx.utils.zlib.gzip(text)));
          return {randomCount:random.length,round};
        });
        lx.send(lx.EVENT_NAMES.inited,{sources:{wy:{actions:['search'],qualitys:['128k']}}});
        """#
        let runtime = try await LXScriptRuntime.load(script: script)
        defer { runtime.close() }
        let raw = try await runtime.invoke(action: "search", provider: "wy", infoJSON: "{}")
        let result = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])
        XCTAssertEqual(result["randomCount"] as? Int, 32)
        XCTAssertEqual(result["round"] as? String, "LX native ✓")
    }

    func testActualWKHTTPPreservesWireTextPrimitiveBinaryAndCeruBody() async throws {
        let script = #"""
        lx.on(lx.EVENT_NAMES.request, async () => {
          const get=(path,options={})=>new Promise((resolve,reject)=>lx.request('http://example.test:8080/'+path,options,(e,r,b)=>e?reject(e):resolve({r,b})));
          const raw=await get('json',{json:false,method:'PATCH',timeout:1250,body:'fixture',headers:{'X-Fixture':'local'}});
          const parsed=await get('primitive');
          const binary=await get('binary',{binary:true});
          const hybrid=await cerumusic.request('http://example.test:8080/json');
          return {raw:raw.b,primitive:parsed.b,bytes:Array.from(binary.b),
            text:String(hybrid.body),ok:hybrid.body.ok,nested:hybrid.body.json.ok,
            nestedText:hybrid.body.text,status:hybrid.status};
        });
        lx.send(lx.EVENT_NAMES.inited,{sources:{wy:{actions:['search'],qualitys:['128k']}}});
        """#
        var requests = 0
        let runtime = try await LXScriptRuntime.load(script: script, httpTransport: { url, method, headers, body, binary, timeout in
            requests += 1
            XCTAssertEqual(url.scheme, "http"); XCTAssertEqual(url.port, 8080)
            if requests == 1 {
                XCTAssertEqual(method, "PATCH"); XCTAssertEqual(body, Data("fixture".utf8))
                XCTAssertEqual(headers["X-Fixture"], "local"); XCTAssertEqual(timeout, 1.25, accuracy: 0.001)
            }
            if url.lastPathComponent == "binary" {
                XCTAssertTrue(binary)
                return ["statusCode": 200, "headers": [:] as [String: String], "bodyBase64": "AAH/"]
            }
            return ["statusCode": 201, "headers": [:] as [String: String],
                "body": url.lastPathComponent == "primitive" ? "7" : "{\"ok\":true}"]
        })
        defer { runtime.close() }
        let raw = try await runtime.invoke(action: "search", provider: "wy", infoJSON: "{}")
        let result = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])
        XCTAssertEqual(requests, 4)
        XCTAssertEqual(result["raw"] as? String, "{\"ok\":true}")
        XCTAssertEqual(result["primitive"] as? Int, 7)
        XCTAssertEqual(result["bytes"] as? [Int], [0, 1, 255])
        XCTAssertEqual(result["text"] as? String, "{\"ok\":true}")
        XCTAssertEqual(result["nestedText"] as? String, "{\"ok\":true}")
        XCTAssertEqual(result["ok"] as? Bool, true); XCTAssertEqual(result["nested"] as? Bool, true)
        XCTAssertEqual(result["status"] as? Int, 201)
    }
}
