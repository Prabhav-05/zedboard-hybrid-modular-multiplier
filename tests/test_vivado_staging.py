"""Regression for 2017.2/newer simulation directories, using mocked Vivado APIs.

Real Tcl filesystem operations execute in temporary projects. No Vivado/RTL
execution is claimed by these tests.
"""
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
FILES = ["residue_rom.mem", "correction_rom.mem", "vectors_x.mem", "vectors_y.mem",
         "vectors_product.mem", "vectors_fold1.mem", "vectors_fold2.mem",
         "vectors_fold3.mem", "vectors_coarse.mem", "vectors_result.mem"]
STUBS = r'''
proc create_project {args} {}
proc current_project {args} {return test_project}
proc add_files {args} {}
proc get_filesets {args} {return test_fileset}
proc set_property {args} {}
proc update_compile_order {args} {}
proc log_wave {args} {}
proc close_sim {args} {}
set launched 0
proc launch_simulation {args} {
    global ROOT layout launched
    set launched 1
    set rundir [file join $ROOT build vivado hybrid_modmul.sim sim_1 {*}[split $layout /]]
    foreach name {residue_rom.mem correction_rom.mem vectors_x.mem vectors_y.mem vectors_product.mem vectors_fold1.mem vectors_fold2.mem vectors_fold3.mem vectors_coarse.mem vectors_result.mem} {
        set input [file join $rundir generated $name]
        if {![file isfile $input]} {error "Input not staged for $layout: $name"}
        set h [open $input r]
        set payload [read $h]
        close $h
        if {$payload ne "1234\n"} {error "Wrong staged content for $name"}
    }
    if {![file isdirectory [file join $rundir reports]]} {error "Missing reports directory"}
}
proc run {args} {
    global ROOT layout emit_report
    if {$emit_report} {
        set h [open [file join $ROOT build vivado hybrid_modmul.sim sim_1 {*}[split $layout /] reports rtl_results.json] w]
        puts $h {"status": "PASS"}
        close $h
    }
}
'''


class VivadoStagingTests(unittest.TestCase):
    def run_fixture(self, layout, missing=False, emit_report=True):
        with tempfile.TemporaryDirectory(prefix="hybrid staging regression ") as temporary:
            project = Path(temporary)
            (project / "scripts").mkdir()
            (project / "generated").mkdir()
            for name in ("common.tcl", "create_project.tcl", "simulate.tcl"):
                shutil.copyfile(ROOT / "scripts" / name, project / "scripts" / name)
            for name in FILES:
                (project / "generated" / name).write_text("1234\n")
            if missing:
                (project / "generated" / "vectors_x.mem").unlink()
            # Stale PASS files must not survive a failed simulator run.
            for suffix in ("behav", "behav/xsim"):
                report = project / "build/vivado/hybrid_modmul.sim/sim_1" / suffix / "reports/rtl_results.json"
                report.parent.mkdir(parents=True, exist_ok=True)
                report.write_text('{"status":"PASS"}')
            script = STUBS + f'\nset layout {layout}\nset emit_report {int(emit_report)}\n'
            script += 'if {[catch {source scripts/simulate.tcl} message]} {\n'
            script += '  puts stderr $message\n  puts stderr "LAUNCHED=$launched"\n  exit 1\n}\n'
            process = subprocess.run(["tclsh"], input=script, text=True, cwd=project, capture_output=True)
            return process

    def test_vivado_2017_2_behav_directory(self):
        result = self.run_fixture("behav")
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_newer_behav_xsim_directory(self):
        result = self.run_fixture("behav/xsim")
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_missing_input_fails_before_launch(self):
        result = self.run_fixture("behav", missing=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Missing or empty simulation input", result.stderr)
        self.assertIn("LAUNCHED=0", result.stderr)

    def test_stale_pass_is_not_reused(self):
        result = self.run_fixture("behav", emit_report=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("did not produce a PASS report", result.stderr)


if __name__ == "__main__":
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(VivadoStagingTests)
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    report = {"status": "PASS" if result.wasSuccessful() else "FAIL",
              "tests": result.testsRun, "failures": len(result.failures),
              "errors": len(result.errors),
              "scope": "Real Tcl staging/file checks with mocked Vivado APIs; not an actual Vivado run"}
    (ROOT / "reports/vivado_staging_results.json").write_text(json.dumps(report, indent=2)+"\n")
    raise SystemExit(0 if result.wasSuccessful() else 1)
