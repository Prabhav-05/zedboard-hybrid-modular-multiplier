"""Reference/generation checks, separate from the RTL simulation."""
import importlib.util
import json
from pathlib import Path
import random
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("generator", ROOT / "scripts/generate.py")
model = importlib.util.module_from_spec(spec)
spec.loader.exec_module(model)


def words(path):
    return [int(line, 16) for line in (ROOT / "generated" / path).read_text().splitlines()]


def csa(u, v, w, width, check):
    """3:2 compressor on width-bit vectors; checks that no carry bit is lost."""
    carry = ((u & v) | (u & w) | (v & w)) << 1
    check.assertLess(carry, 1 << width, "carry-save overflow")
    return u ^ v ^ w, carry


def row_mul(a_top, inj_top, aw, steps, b, init, rows, vw, check):
    """Model of rtl/row_mul.sv: returns a*b + init*2^(16*rows*steps) + inj."""
    sw, amask, vmask = 16*rows, (1 << aw)-1, (1 << vw)-1
    s, c = init, 0
    a_sh, inj_sh = a_top, inj_top
    for _ in range(steps):
        x, inj = a_sh >> (aw-sw), inj_sh >> (aw-sw)
        a_sh, inj_sh = (a_sh << sw) & amask, (inj_sh << sw) & amask
        pe, po = [0]*rows, [0]*rows
        for r in range(rows):
            word = (x >> (16*r)) & 0xFFFF
            for k in range(43):
                product = word * ((b >> (24*k)) & 0xFFFFFF)
                if k % 2 == 0:
                    pe[r] |= product << (16*r + 24*k)
                else:
                    po[r] |= product << (16*r + 24*k)
        check.assertLess(s << sw, 1 << vw, "sum vector shift overflow")
        check.assertLess(c << sw, 1 << vw, "carry vector shift overflow")
        s_sh, c_sh = ((s << sw) & vmask) | inj, (c << sw) & vmask
        if rows == 1:
            s1, c1 = csa(s_sh, c_sh, pe[0], vw, check)
            s, c = csa(s1, c1, po[0], vw, check)
        else:
            sa, ca = csa(s_sh, c_sh, pe[0], vw, check)
            sb, cb = csa(po[0], pe[1], po[1], vw, check)
            s2, c2 = csa(sa, ca, sb, vw, check)
            s, c = csa(s2, c2, cb, vw, check)
    check.assertLess(s + c, 1 << vw, "result exceeds accumulator width")
    return s + c


def hardware_model(x, y, rows, residues, corrections, check):
    product = row_mul(x, 0, 1024, 64 // rows, y, 0, rows, 2048, check)
    value, folds = product, []
    n2 = rows * -(-9 // rows)
    for split, words_, constant in zip(model.SPLITS, (32, 16, n2), model.CONSTANTS):
        width = 16*words_
        high = (value >> split) & ((1 << width)-1)
        inj = value & ((1 << width)-1)
        init = (value & ((1 << split)-1)) >> width
        value = row_mul(high << (512-width), inj << (512-width), 512, words_ // rows,
                        constant, init, rows, 1540, check)
        folds.append(value)
    s, c = value & model.MASK, 0
    for chunk in range(0, 33, 2):   # two residues per read, as in the RTL
        s, c = csa(s, c, residues[chunk*16 + ((value >> (1024+4*chunk)) & 15)], 1040, check)
        second = residues[(chunk+1)*16 + ((value >> (1028+4*chunk)) & 15)] if chunk < 32 else 0
        s, c = csa(s, c, second, 1040, check)
    coarse = s + c
    entry = corrections[coarse >> 1023]
    q1 = coarse - (entry & ((1 << 1040)-1))
    q2 = coarse - (entry >> 1040)
    result = q2 if q2 >= 0 else q1
    return (product, *folds, coarse, result, int(q2 >= 0))


class ReferenceTests(unittest.TestCase):
    def test_modulus_and_constants(self):
        self.assertEqual(model.M.bit_length(), 1024)
        self.assertEqual(model.M & 1, 1)
        self.assertEqual(model.CONSTANTS, tuple((1 << a) % model.M for a in model.SPLITS))

    def test_all_residue_rom_entries(self):
        rom = words("residue_rom.mem")
        self.assertEqual(len(rom), 528)
        for chunk in range(33):
            for value in range(16):
                self.assertEqual(rom[chunk*16 + value], (value << (1024+4*chunk)) % model.M)

    def test_correction_rom_and_bin_boundaries(self):
        rom = words("correction_rom.mem")
        self.assertEqual(len(rom), 128)
        for address in range(128):
            k1 = (address << 1023) // model.M
            lo = rom[address] & ((1 << 1040) - 1)
            hi = rom[address] >> 1040
            self.assertEqual((lo, hi), (k1*model.M, (k1+1)*model.M))
            lower, upper = address << 1023, ((address+1) << 1023)-1
            for s in {lower, upper, min(upper, max(lower, hi-1)), min(upper, max(lower, hi))}:
                q = s-lo if s-hi < 0 else s-hi
                self.assertEqual(q, s % model.M)

    def test_vectors_against_direct_modulo(self):
        xs, ys, results = words("vectors_x.mem"), words("vectors_y.mem"), words("vectors_result.mem")
        self.assertEqual(len(xs), len(ys))
        self.assertEqual(len(xs), len(results))
        self.assertGreaterEqual(len(xs), 1121)
        for x, y, result in zip(xs, ys, results):
            self.assertEqual(result, (x*y) % model.M)
            self.assertEqual(model.trace(x, y)[-2], result)

    def test_hardware_model_matches_trace(self):
        # Bit-accurate model of rtl/row_mul.sv, folding_stage.sv and table_fine_stage.sv,
        # including register widths, for both ROWS_PER_CYCLE settings.
        residues = words("residue_rom.mem")
        corrections = words("correction_rom.mem")
        xs, ys = words("vectors_x.mem"), words("vectors_y.mem")
        rng = random.Random(419)
        picks = list(range(121)) + rng.sample(range(121, len(xs)), 40)
        for rows in (1, 2):
            for i in picks:
                expected = model.trace(xs[i], ys[i])
                got = hardware_model(xs[i], ys[i], rows, residues, corrections, self)
                self.assertEqual(got, expected, f"case {i}, rows {rows}")

    def test_small_exhaustive_hybrid(self):
        # Independent small-width version exercises every unsigned operand pair.
        m, n = 173, 8
        for x in range(256):
            for y in range(256):
                p, width = x*y, 16
                for _ in range(2):
                    k = (width-n)//2
                    alpha = width-k
                    p = (p >> alpha)*pow(2, alpha, m) + (p & ((1 << alpha)-1))
                    width = max(n+k, alpha)+1
                s = p & 255
                for j in range((width-n+3)//4):
                    s += (((p >> (n+4*j)) & 15) << (n+4*j)) % m
                k1 = ((s >> (n-1)) << (n-1)) // m
                q = s-k1*m
                if q >= m:
                    q -= m
                self.assertEqual(q, (x*y) % m)

    def test_board_vectors(self):
        board = words("board_vectors.mem")
        self.assertEqual(len(board), 16)
        for line in board:
            x, y, expected = line >> 2048, (line >> 1024) & model.MASK, line & model.MASK
            self.assertEqual(expected, (x*y) % model.M)


if __name__ == "__main__":
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(ReferenceTests)
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    report = {"status": "PASS" if result.wasSuccessful() else "FAIL",
              "tests": result.testsRun, "failures": len(result.failures),
              "errors": len(result.errors),
              "scope": "Reference equations, ROM layout, vectors and software carry model; not RTL proof"}
    (ROOT / "reports").mkdir(exist_ok=True)
    (ROOT / "reports/python_results.json").write_text(json.dumps(report, indent=2)+"\n")
    raise SystemExit(0 if result.wasSuccessful() else 1)
