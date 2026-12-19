#!/usr/bin/env python3
"""Source-derived mock regression, NOT Swift/iOS/FFmpeg execution.

Extracts the complete production submitPacket function body and mechanically
lowers its small, closed Swift statement set to C, then executes that body with
mock send/drain functions. Unexpected source statements fail extraction rather
than silently replacing production behavior with a hand-written Python model.
Run: python3 Packages/YingxiaFilmUI/Tests/PlaybackRegression/test_ffmpeg_packet_submission.py
"""
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

PACKAGE = Path(__file__).resolve().parents[2]
DECODER = PACKAGE / 'Vendor/KSPlayer/Sources/KSPlayer/MEPlayer/FFmpegDecode.swift'
FIXTURES = Path(__file__).with_name('packet-submission-cases.json')
AGAIN = -35  # Darwin EAGAIN; no platform errno assumptions in production.
EOF = -541478725


def function_body(source, signature):
    start = source.index('{', source.index(signature)) + 1
    depth = 1
    for end in range(start, len(source)):
        depth += (source[end] == '{') - (source[end] == '}')
        if depth == 0:
            return source[start:end]
    raise AssertionError('Unterminated production function')


def lower_body(body):
    """Only syntax lowering; branch predicates and return expressions are copied."""
    result = []
    for raw in body.splitlines():
        line = raw.strip()
        if not line or line.startswith('//'):
            continue
        line = line.replace('AVError.tryAgain.code', 'AGAIN')
        declaration = re.fullmatch(r'let (\w+) = ((?:send|drain)\(\))', line)
        guard = re.fullmatch(r'guard (.+) else \{ return (\w+) \}', line)
        returned = re.fullmatch(r'return ((?:send|drain)\(\)|\w+)', line)
        if declaration:
            result.append(f'int32_t {declaration[1]} = {declaration[2]};')
        elif guard:
            result.append(f'if (!({guard[1]})) {{ return {guard[2]}; }}')
        elif returned:
            result.append(f'return {returned[1]};')
        else:
            raise AssertionError(f'Unsupported production statement: {line}')
    return '\n'.join(result)


C_HARNESS = r'''
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#define AGAIN (-35)
static int32_t first, second, drain_result;
static int sends, drains;
static char events[8];
static int event_count;
static int32_t send_mock(void) {
    events[event_count++] = 'S';
    ++sends;
    if (sends > 2) { fprintf(stderr, "unbounded send\n"); exit(5); }
    return sends == 1 ? first : second;
}
static int32_t drain_mock(void) {
    events[event_count++] = 'D';
    ++drains;
    if (drains > 1) { fprintf(stderr, "unbounded drain\n"); exit(6); }
    return drain_result;
}
static int32_t submitPacket(int32_t (*send)(void), int32_t (*drain)(void)) {
__PRODUCTION_BODY__
}
int main(int argc, char **argv) {
    if (argc != 4) { return 2; }
    first = (int32_t)strtol(argv[1], NULL, 10);
    second = (int32_t)strtol(argv[2], NULL, 10);
    drain_result = (int32_t)strtol(argv[3], NULL, 10);
    int32_t result = submitPacket(send_mock, drain_mock);
    events[event_count] = '\0';
    printf("{\"result\":%d,\"sends\":%d,\"drains\":%d,\"events\":\"%s\"}\n",
           (int)result, sends, drains, events);
    return 0;
}
'''


def failure_path_harness(source):
    """Lower only production failure guards; conversion/FFmpeg stay explicit mocks."""
    if not re.search(r'private final class FrameOutputFailure\s*\{\s*var error: Error\?\s*\}', source):
        raise AssertionError('FrameOutputFailure must retain the original Error')
    receive = function_body(source, 'private func receiveFrames(')
    signature = 'filter.filter(options: options, inputFrame: inputFrame)'
    raw_callback = function_body(receive, signature)
    # Swift trailing closures include the argument declaration in the braces.
    # Validate and remove only that header, not any executable statement.
    parameter = re.match(r'\s*avframe\s+in(?=\s)', raw_callback)
    if parameter is None:
        raise AssertionError('Expected the actual single-frame filter callback')
    callback = raw_callback[parameter.end():]
    guard = 'guard failure.error == nil else { return }'
    if not callback.strip().startswith(guard):
        raise AssertionError('Later synchronous filter outputs must stop after the first failure')
    caught = function_body(callback, '} catch')
    if caught.strip() != 'failure.error = error':
        raise AssertionError('Conversion catch must store the original Error without a callback')
    start = receive.index('{', receive.index(signature)) + 1
    after_callback = receive[start + len(raw_callback) + 1:]
    lines = [line.strip() for line in after_callback.splitlines()
             if line.strip() and not line.strip().startswith('//')]
    stop = 'if failure.error != nil { return AVError.exit.code }'
    if lines[0] != stop:
        raise AssertionError('A synchronous conversion failure must stop drain before resubmission')
    if 'completionHandler(.failure(' in receive or 'AVError.invalidData.code' in receive:
        raise AssertionError('Receive must not wrap, duplicate or disguise conversion failure')
    method = function_body(source, 'func decodeFrame(')
    report = 'if let error = outputFailure.error { completionHandler(.failure(error)); return }'
    if report not in method:
        raise AssertionError('decodeFrame must report the original error and return once')
    if not method.index('let result = sendResult') < method.index(report) < method.index('if result < 0 {') < method.index('if shouldResynchronizeAudio('):
        raise AssertionError('Original error must precede codec wrapping/audio resynchronization')
    lowered_guard = guard.replace('guard failure.error == nil else { return }', 'if (failure.error != NULL) { return; }')
    lowered_catch = caught.strip().replace('failure.error = error', 'failure.error = error;')
    lowered_stop = stop.replace('if failure.error != nil { return AVError.exit.code }', 'if (failure.error != NULL) { return EXIT; }')
    lowered_report = report.replace('if let error = outputFailure.error { completionHandler(.failure(error)); return }', 'if (failure.error != NULL) { forwarded = failure.error; ++completions; return; }')
    return FAILURE_HARNESS.replace('__SUBMIT__', lower_body(function_body(source, 'static func submitPacket('))).replace('__GUARD__', lowered_guard).replace('__CATCH__', lowered_catch).replace('__STOP__', lowered_stop).replace('__REPORT__', lowered_report)


FAILURE_HARNESS = r'''
#include <stdint.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#define AGAIN (-35)
#define EXIT (-1414092869)
static struct { const void *error; } failure;
static int original_error;
static const void *forwarded;
static int32_t first;
static int sends, drains, conversions, completions, recoveries, wrapped;
static int32_t submitPacket(int32_t (*send)(void), int32_t (*drain)(void)) {
__SUBMIT__
}
static void filter_callback(void) {
__GUARD__
    ++conversions;
    /* Mock frameChange.change throwing; pointer identity represents the Error. */
    const void *error = &original_error;
__CATCH__
}
static int32_t receive_mock(void) {
    ++drains;
    /* Filter may synchronously produce multiple outputs; none after failure. */
    filter_callback(); filter_callback();
__STOP__
    return 0;
}
static int32_t send_mock(void) { return ++sends == 1 ? first : 0; }
static void decode_mock(int audio) {
    int32_t sendResult = submitPacket(send_mock, receive_mock);
    int32_t result = sendResult < 0 ? sendResult : receive_mock();
__REPORT__
    if (result < 0) {
        if (audio) { ++recoveries; return; }
        ++wrapped; ++completions;
    }
}
int main(int argc, char **argv) {
    if (argc != 3) { return 2; }
    first = (int32_t)strtol(argv[1], NULL, 10);
    decode_mock(atoi(argv[2]));
    printf("{\"sends\":%d,\"receives\":%d,\"conversions\":%d,\"completions\":%d,\"original\":%d,\"recoveries\":%d,\"wrapped\":%d}\n",
        sends, drains, conversions, completions, forwarded == &original_error, recoveries, wrapped);
    return 0;
}
'''


class PacketSubmissionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = DECODER.read_text()
        cls.body = function_body(cls.source, 'static func submitPacket(')
        cls.temp = tempfile.TemporaryDirectory(prefix='readcc-packet-')
        cls.addClassCleanup(cls.temp.cleanup)
        directory = Path(cls.temp.name)
        source = directory / 'extracted.c'
        source.write_text(C_HARNESS.replace('__PRODUCTION_BODY__', lower_body(cls.body)))
        cls.binary = directory / 'extracted'
        compiler = shutil.which('cc')
        if not compiler:
            raise RuntimeError('A C compiler is required for source-derived mock execution')
        subprocess.run([compiler, '-std=c11', '-Wall', '-Wextra', '-Werror', str(source), '-o', str(cls.binary)], check=True, capture_output=True)

    def test_source_derived_mock_fixtures(self):
        for case in json.loads(FIXTURES.read_text()):
            with self.subTest(case=case['name']):
                result = subprocess.run([str(self.binary), *map(str, case['input'])], check=True, capture_output=True, text=True, timeout=5)
                self.assertEqual(json.loads(result.stdout), case['expected'])

    def test_missing_resend_mutation_is_detected(self):
        # Reintroduce the old defect (drain output, report success, lose input).
        # The same fixture must reject it; this is a sensitivity check, not an
        # assertion that the original Swift file was compiled or run.
        mutated = self.body.replace('return send()', 'return 0')
        self.assertNotEqual(mutated, self.body)
        directory = Path(self.temp.name)
        source = directory / 'mutated.c'
        binary = directory / 'mutated'
        source.write_text(C_HARNESS.replace('__PRODUCTION_BODY__', lower_body(mutated)))
        subprocess.run([shutil.which('cc'), '-std=c11', '-Wall', '-Wextra', '-Werror', str(source), '-o', str(binary)], check=True, capture_output=True)
        result = subprocess.run([str(binary), str(AGAIN), '0', '0'], check=True, capture_output=True, text=True, timeout=5)
        observed = json.loads(result.stdout)
        expected = next(case['expected'] for case in json.loads(FIXTURES.read_text()) if case['name'] == 'backpressure_drains_then_resends_same_packet')
        self.assertNotEqual(observed, expected)
        self.assertEqual(observed['sends'], 1)
        self.assertEqual(observed['events'], 'SD')

    def test_production_wiring_resends_same_packet_and_keeps_output(self):
        method = function_body(self.source, 'func decodeFrame(')
        self.assertIn('let sendResult = Self.submitPacket(send: {', method)
        self.assertEqual(method.count('avcodec_send_packet(codecContext, packet.corePacket)'), 1)
        self.assertIn('let outputFailure = FrameOutputFailure()', method)
        self.assertIn('self.receiveFrames(from: packet, codecContext: codecContext, failure: outputFailure, completionHandler: completionHandler)', method)
        self.assertIn('sendResult < 0 ? sendResult : receiveFrames(from: packet, codecContext: codecContext, failure: outputFailure, completionHandler: completionHandler)', method)
        self.assertEqual(method.count('failure: outputFailure'), 2)
        self.assertEqual(method.count('FrameOutputFailure()'), 1)
        # Native pointers are still captured by this synchronous call; the mock
        # does not claim to prove their runtime lifetime on Apple platforms.
        self.assertNotIn('Task', method)
        self.assertNotIn('shutdown', method)
        self.assertNotIn('doFlushCodec', method)

    def test_conversion_failure_stops_resend_and_reports_original_once(self):
        directory = Path(self.temp.name)
        source = directory / 'output-failure.c'
        binary = directory / 'output-failure'
        source.write_text(failure_path_harness(self.source))
        subprocess.run([shutil.which('cc'), '-std=c11', '-Wall', '-Wextra', '-Werror', str(source), '-o', str(binary)], check=True, capture_output=True)
        expected = dict(sends=1, receives=1, conversions=1, completions=1,
                        original=1, recoveries=0, wrapped=0)
        # Failure while draining EAGAIN must not resend; failure after an accepted
        # packet must not drain again. Audio must not consume resync allowance.
        for send_result in (AGAIN, 0):
            for audio in (0, 1):
                with self.subTest(send_result=send_result, audio=audio):
                    result = subprocess.run([str(binary), str(send_result), str(audio)], check=True, capture_output=True, text=True, timeout=5)
                    self.assertEqual(json.loads(result.stdout), expected)

    def test_conversion_failure_contract_rejects_swallowed_or_duplicate_errors(self):
        mutations = {
            'discard-original-error': ('var error: Error?', 'var error: Int32?'),
            'report-inside-catch': ('failure.error = error', 'completionHandler(.failure(error))'),
            'pretend-codec-invaliddata': ('return AVError.exit.code', 'return AVError.invalidData.code'),
            'allow-resend-after-failure': ('if failure.error != nil { return AVError.exit.code }', 'if failure.error != nil { return 0 }'),
            'repeat-filter-output': ('guard failure.error == nil else { return }', ''),
            'no-early-return': ('completionHandler(.failure(error)); return }', 'completionHandler(.failure(error)) }'),
        }
        for name, (before, after) in mutations.items():
            with self.subTest(mutation=name):
                self.assertIn(before, self.source)
                with self.assertRaises(AssertionError):
                    failure_path_harness(self.source.replace(before, after, 1))
        report = '        if let error = outputFailure.error { completionHandler(.failure(error)); return }\n'
        moved = self.source.replace(report, '', 1).replace('            if shouldResynchronizeAudio(', report + '            if shouldResynchronizeAudio(', 1)
        with self.assertRaises(AssertionError):
            failure_path_harness(moved)

    def test_receive_eagain_and_eof_remain_nonfatal(self):
        receive = function_body(self.source, 'private func receiveFrames(')
        self.assertRegex(receive, r'if result == AVError\.eof\.code \{\s*avcodec_flush_buffers\(codecContext\)\s*filter\.flush\(\)\s*return 0')
        self.assertRegex(receive, r'else if result == AVError\.tryAgain\.code \{\s*return 0')
        self.assertIn('return result', receive)

    def test_recovery_and_generation_guards_stay_bounded(self):
        upstream = PACKAGE / 'Sources/YingxiaFilmUI/Upstream'
        session = (upstream / 'IOSPlaybackSession.swift').read_text()
        recovery = function_body(session, 'private func recoverPlayback(')
        self.assertIn('recoveryAttempts < 2', recovery)
        self.assertIn('self.generation == active && self.ownsAudioLease', recovery)
        self.assertIn('let wasPaused = self.paused', recovery)
        self.assertIn('self.pendingResume = self.isLive ? nil : resume', recovery)
        self.assertIn('self.keepPausedAfterRestore = wasPaused', recovery)
        finished = function_body(session, 'private func finished(')
        self.assertIn('engine.hasPresentedPicture, decoderRecoveryAttempts == 0', finished)
        track = (PACKAGE / 'Vendor/KSPlayer/Sources/KSPlayer/MEPlayer/MEPlayerItemTrack.swift').read_text()
        self.assertIn('self.outputRenderQueue.generation == generation', track)
        self.assertIn('self.decoderMap[packet.assetTrack.trackID] === decoder', track)


if __name__ == '__main__':
    print('Evidence: extracted Swift control flow lowered to C + mocks; NOT iOS or Swift compilation.', flush=True)
    unittest.main(verbosity=2)
