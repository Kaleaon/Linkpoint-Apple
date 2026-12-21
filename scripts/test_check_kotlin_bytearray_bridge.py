"""Unit tests for scripts/check-kotlin-bytearray-bridge.py."""

from __future__ import annotations

import importlib.util
import pathlib
import unittest

_SCRIPT_PATH = pathlib.Path(__file__).resolve().parent / "check-kotlin-bytearray-bridge.py"
_SPEC = importlib.util.spec_from_file_location("check_kotlin_bytearray_bridge", _SCRIPT_PATH)
assert _SPEC is not None and _SPEC.loader is not None
_MODULE = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(_MODULE)


class CheckKotlinByteArrayBridgeTests(unittest.TestCase):
    def test_bulk_helper_passes(self) -> None:
        sample = """
        enum KotlinByteArrayBridge {
            static func data(from bytes: KotlinByteArray) -> Data {
                guard bytes.size > 0 else { return Data() }
                return AppleByteArrayBridgeKt.byteArrayToNSData(bytes: bytes)
            }
            static func kotlinByteArray(from data: Data) -> KotlinByteArray {
                guard !data.isEmpty else { return KotlinByteArray(size: 0) }
                return AppleByteArrayBridgeKt.nsDataToByteArray(data: data)
            }
        }
        """
        self.assertEqual(_MODULE.check_source(sample), [])

    def test_bytes_get_loop_fails(self) -> None:
        sample = """
        for index in 0 ..< count {
            data[index] = UInt8(bitPattern: bytes.get(index: Int32(index)))
        }
        """
        violations = _MODULE.check_source(sample)
        self.assertTrue(violations)

    def test_array_set_loop_fails(self) -> None:
        sample = """
        let array = KotlinByteArray(size: Int32(data.count))
        for (index, byte) in rawBuffer.enumerated() {
            array.set(index: Int32(index), value: Int8(bitPattern: byte))
        }
        """
        violations = _MODULE.check_source(sample)
        self.assertGreaterEqual(len(violations), 2)

    def test_float_array_set_loop_is_allowed(self) -> None:
        sample = """
        private static func kotlinFloatArray(from values: [Float]) -> KotlinFloatArray {
            let array = KotlinFloatArray(size: Int32(values.count))
            for (index, value) in values.enumerated() {
                array.set(index: Int32(index), value: value)
            }
            return array
        }
        """
        self.assertEqual(_MODULE.check_source(sample), [])

    def test_comments_are_ignored(self) -> None:
        sample = """
        // Never reintroduce bytes.get(index: 0) or array.set(index: 0, value: Int8(bitPattern: b))
        /* KotlinByteArray(size: Int32(data.count)) */
        let empty = KotlinByteArray(size: 0)
        """
        self.assertEqual(_MODULE.check_source(sample), [])

    def test_session_bridge_passes(self) -> None:
        session_bridge = _SCRIPT_PATH.parent.parent / "Linkpoint" / "SessionBridge.swift"
        self.assertEqual(_MODULE.check_source(session_bridge.read_text(encoding="utf-8")), [])


if __name__ == "__main__":
    unittest.main()
