import contextlib, importlib.util, io, pathlib, sys, tempfile
from unittest.mock import patch
spec = importlib.util.spec_from_file_location("g", sys.argv[1]); g = importlib.util.module_from_spec(spec); spec.loader.exec_module(g)
folder = pathlib.Path(tempfile.mkdtemp())
pairs = [("ardia-engine", n) for n in g.MACOS_HARNESSES["ardia-engine"]][:2] if len(g.MACOS_HARNESSES["ardia-engine"]) > 1 else sorted(p for p in g.MACOS_HEADLESS_HARNESSES if p != g.MACOS_RENDERER_FREE_SCALE)[:2]
bodies = ["sleep 0.3; echo 'FAIL the first broken check'; exit 1", "sleep 1.2; echo 'FAIL the second broken check'; exit 1"]
exes = {}
for pair, body in zip(pairs, bodies):
    exe = folder / pair[1]; exe.write_text(f"#!/bin/sh\n{body}\n"); exe.chmod(0o755); exes[pair] = (exe, folder)
def build(*a, on_executable, **k):
    for pair in pairs: on_executable(pair, exes[pair])
    import time; time.sleep(0.8)
    return exes, []
with patch.object(g, "expected_macos_harnesses", return_value=pairs), patch.object(g, "build_all_tests", side_effect=build):
    with contextlib.redirect_stdout(io.StringIO()):
        try: g.run_macos(["ardia-ui"], folder / "r.json", all_tests=True); said = "passed"
        except ValueError as error: said = g.failure_message(error)
print(said)
