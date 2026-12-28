#!/usr/bin/env python3
from __future__ import annotations

import argparse
import glob
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Callable

# Bootstrap user site-packages across Python 3.x minor versions (e.g. pytest in 3.14, python3 is 3.15)
_EXTRA_SITE_DIRS = sorted(glob.glob(os.path.expanduser("~/.local/lib/python3.*/site-packages")))
for _d in _EXTRA_SITE_DIRS:
    if _d not in sys.path:
        sys.path.insert(0, _d)

REPO_ROOT = Path(__file__).resolve().parent.parent
BUILD_SCRIPT = REPO_ROOT / "scripts" / "build.sh"
RILL_BIN = REPO_ROOT / "bin" / "rill"
CMD_TIMEOUT = 5.0
LOC_RE = re.compile(r"[1-9]\d*:[1-9]\d*")


def _bootstrapped_env() -> dict[str, str]:
    env = os.environ.copy()
    existing = env.get("PYTHONPATH", "")
    parts = list(_EXTRA_SITE_DIRS)
    if existing:
        parts.append(existing)
    env["PYTHONPATH"] = os.pathsep.join(parts)
    return env


def run_build() -> tuple[bool, str]:
    try:
        res = subprocess.run(
            ["bash", str(BUILD_SCRIPT)],
            cwd=str(REPO_ROOT),
            capture_output=True,
            text=True,
            timeout=30.0,
        )
    except subprocess.TimeoutExpired:
        return False, "build timed out"
    ok = res.returncode == 0 and RILL_BIN.is_file() and os.access(RILL_BIN, os.X_OK)
    return ok, (res.stdout + res.stderr).strip()


def run_arch_pytest() -> tuple[bool, str]:
    try:
        res = subprocess.run(
            [
                sys.executable,
                "-m",
                "pytest",
                "-q",
                "--noconftest",
                "-c",
                "/dev/null",
                "-o",
                "addopts=",
                "tests/test_arch.py",
            ],
            cwd=str(REPO_ROOT),
            env=_bootstrapped_env(),
            capture_output=True,
            text=True,
            timeout=30.0,
        )
    except subprocess.TimeoutExpired:
        return False, "arch pytest timed out"
    return res.returncode == 0, (res.stdout + res.stderr).strip()


def _run_rill(args: list[str], cwd: Path) -> tuple[int, str, str]:
    try:
        res = subprocess.run(
            [str(RILL_BIN), *args],
            cwd=str(cwd),
            capture_output=True,
            text=True,
            timeout=CMD_TIMEOUT,
        )
        return res.returncode, res.stdout, res.stderr
    except subprocess.TimeoutExpired:
        return 124, "", "timeout"


def _write_script(tmpdir: Path, name: str, content: str) -> Path:
    p = tmpdir / name
    p.write_text(content, encoding="utf-8")
    return p


def sc_01_vars_math(tmp: Path) -> tuple[bool, str]:
    script = _write_script(
        tmp,
        "vars_math.rill",
        "# vars and arithmetic\n"
        "let a = 10\n"
        "let b = 3\n"
        "a = a + b * 2\n"
        "print((a - 1) / 3)\n"
        "print(a % 4)\n",
    )
    rc1, out1, err1 = _run_rill(["run", str(script)], tmp)
    if rc1 != 0 or out1 != "5\n0\n":
        return False, f"run rc={rc1} out={out1!r} err={err1!r}"
    rc2, out2, err2 = _run_rill(["-c", "let x = 7\nprint(x * 6)"], tmp)
    if rc2 != 0 or out2 != "42\n":
        return False, f"-c rc={rc2} out={out2!r} err={err2!r}"
    return True, "ok"


def sc_02_strings(tmp: Path) -> tuple[bool, str]:
    script = _write_script(
        tmp,
        "strings.rill",
        'let a = "hello"\n'
        'let b = "world"\n'
        'let c = a + "\\t" + b + "\\n\\"ok\\""\n'
        "print(c)\n"
        "print(len(a))\n"
        "print(len(c))\n",
    )
    rc, out, err = _run_rill(["run", str(script)], tmp)
    expected = 'hello\tworld\n"ok"\n5\n16\n'
    if rc != 0 or out != expected:
        return False, f"rc={rc} out={out!r} expected={expected!r} err={err!r}"
    return True, "ok"


def sc_03_if_else(tmp: Path) -> tuple[bool, str]:
    script = _write_script(
        tmp,
        "if_else.rill",
        "let x = 5\n"
        "if x == 5 { print(1) } else { print(0) }\n"
        "if x != 5 { print(0) } else { print(1) }\n"
        "if x < 10 { print(1) } else { print(0) }\n"
        "if x <= 5 { print(1) } else { print(0) }\n"
        "if x > 10 { print(0) } else { print(1) }\n"
        "if x >= 6 { print(0) } else { print(1) }\n",
    )
    rc, out, err = _run_rill(["run", str(script)], tmp)
    expected = "1\n1\n1\n1\n1\n1\n"
    if rc != 0 or out != expected:
        return False, f"rc={rc} out={out!r} err={err!r}"
    return True, "ok"


def sc_04_while_loop(tmp: Path) -> tuple[bool, str]:
    script = _write_script(
        tmp,
        "while_loop.rill",
        "let i = 1\n"
        "let sum = 0\n"
        "while i <= 10 {\n"
        "    sum = sum + i\n"
        "    i = i + 1\n"
        "}\n"
        "print(sum)\n",
    )
    rc, out, err = _run_rill(["run", str(script)], tmp)
    if rc != 0 or out != "55\n":
        return False, f"rc={rc} out={out!r} err={err!r}"
    return True, "ok"


def sc_05_fn_recursion(tmp: Path) -> tuple[bool, str]:
    script = _write_script(
        tmp,
        "fn_rec.rill",
        "fn fact(n) {\n"
        "    if n <= 1 {\n"
        "        return 1\n"
        "    }\n"
        "    return n * fact(n - 1)\n"
        "}\n"
        "fn fib(n) {\n"
        "    if n <= 1 {\n"
        "        return n\n"
        "    }\n"
        "    return fib(n - 1) + fib(n - 2)\n"
        "}\n"
        "print(fact(6))\n"
        "print(fib(10))\n",
    )
    rc, out, err = _run_rill(["run", str(script)], tmp)
    if rc != 0 or out != "720\n55\n":
        return False, f"rc={rc} out={out!r} err={err!r}"
    return True, "ok"


def sc_06_lists(tmp: Path) -> tuple[bool, str]:
    script = _write_script(
        tmp,
        "lists.rill",
        "let xs = [10, 20, 30]\n"
        "print(len(xs))\n"
        "print(xs[0])\n"
        "print(xs[2])\n"
        "let i = 0\n"
        "let s = 0\n"
        "while i < len(xs) {\n"
        "    s = s + xs[i]\n"
        "    i = i + 1\n"
        "}\n"
        "print(s)\n",
    )
    rc, out, err = _run_rill(["run", str(script)], tmp)
    if rc != 0 or out != "3\n10\n30\n60\n":
        return False, f"rc={rc} out={out!r} err={err!r}"
    return True, "ok"


def sc_07_file_io(tmp: Path) -> tuple[bool, str]:
    target = tmp / "note.txt"
    script = _write_script(
        tmp,
        "file_io.rill",
        f'let p = "{target}"\n'
        'write_file(p, "hello rill\\n")\n'
        "let content = read_file(p)\n"
        "print(content)\n",
    )
    rc, out, err = _run_rill(["run", str(script)], tmp)
    if rc != 0:
        return False, f"rc={rc} out={out!r} err={err!r}"
    if not target.is_file():
        return False, "target file not created"
    disk = target.read_text(encoding="utf-8")
    if disk != "hello rill\n":
        return False, f"disk={disk!r}"
    if out != "hello rill\n\n":
        return False, f"out={out!r}"
    return True, "ok"


def sc_08_execve_cmd(tmp: Path) -> tuple[bool, str]:
    script = _write_script(
        tmp,
        "execve_cmd.rill",
        "$ echo hello rill\n"
        '$ printf "%s-%s\\n" foo bar\n',
    )
    rc, out, err = _run_rill(["run", str(script)], tmp)
    expected = "hello rill\nfoo-bar\n"
    if rc != 0 or out != expected:
        return False, f"rc={rc} out={out!r} err={err!r}"
    return True, "ok"


def sc_09_shell_injection_neg(tmp: Path) -> tuple[bool, str]:
    script = _write_script(
        tmp,
        "injection.rill",
        'let x = "ok; echo PWNED"\n'
        "$ echo $x\n"
        'let y = "$(echo PWNED)"\n'
        "$ echo $y\n"
        'let z = "a\'b; echo PWNED"\n'
        "$ echo $z\n",
    )
    rc, out, err = _run_rill(["run", str(script)], tmp)
    expected = "ok; echo PWNED\n$(echo PWNED)\na'b; echo PWNED\n"
    if rc != 0 or out != expected:
        return False, f"rc={rc} out={out!r} err={err!r}"
    return True, "ok"


def sc_10_pipeline(tmp: Path) -> tuple[bool, str]:
    script = _write_script(
        tmp,
        "pipeline.rill",
        '$ printf "alpha\\nbeta\\ngamma\\n" | grep beta | tr a-z A-Z\n',
    )
    rc, out, err = _run_rill(["run", str(script)], tmp)
    if rc != 0 or out != "BETA\n":
        return False, f"rc={rc} out={out!r} err={err!r}"
    return True, "ok"


def sc_11_fail_fast(tmp: Path) -> tuple[bool, str]:
    sentinel = tmp / "sentinel.txt"
    script = _write_script(
        tmp,
        "fail_fast.rill",
        "$ echo BEFORE_FAIL\n"
        "$ false\n"
        "$ echo SHOULD_NOT_RUN\n"
        f'write_file("{sentinel}", "bad")\n',
    )
    rc, out, err = _run_rill(["run", str(script)], tmp)
    if rc == 0:
        return False, f"expected non-zero rc, got 0 out={out!r}"
    if out != "BEFORE_FAIL\n":
        return False, f"expected BEFORE_FAIL only, got out={out!r} err={err!r}"
    if "SHOULD_NOT_RUN" in out:
        return False, f"command after failure ran: out={out!r}"
    if sentinel.exists():
        return False, "sentinel file created after failed command"

    sentinel2 = tmp / "sentinel2.txt"
    script2 = _write_script(
        tmp,
        "fail_fast_pipe.rill",
        "$ echo BEFORE_PIPE\n"
        "$ false | cat\n"
        f'write_file("{sentinel2}", "bad")\n',
    )
    rc2, out2, err2 = _run_rill(["run", str(script2)], tmp)
    if rc2 == 0:
        return False, f"pipeline: expected non-zero rc, got 0 out={out2!r}"
    if out2 != "BEFORE_PIPE\n":
        return False, f"pipeline: expected BEFORE_PIPE only, got out={out2!r} err={err2!r}"
    if sentinel2.exists():
        return False, "pipeline: sentinel2 file created after failed pipeline"
    return True, "ok"


def sc_12_check_neg_controls(tmp: Path) -> tuple[bool, str]:
    # 1. Syntax error
    s_syn = _write_script(tmp, "bad_syntax.rill", "let x = (1 + \n")
    rc, _, err = _run_rill(["check", str(s_syn)], tmp)
    if rc == 0 or not LOC_RE.search(err):
        return False, f"syntax check failed: rc={rc} err={err!r}"

    # 2. Undeclared var (including $typo after write_file)
    sentinel_u = tmp / "sentinel_undecl.txt"
    s_und = _write_script(
        tmp,
        "bad_undecl.rill",
        f'write_file("{sentinel_u}", "bad")\n$ echo $typo\n',
    )
    rc, _, err = _run_rill(["check", str(s_und)], tmp)
    if rc == 0 or not LOC_RE.search(err) or sentinel_u.exists():
        return False, f"undecl check failed: rc={rc} err={err!r} sentinel={sentinel_u.exists()}"

    # 3a. Unknown function
    s_unk = _write_script(tmp, "bad_unk_fn.rill", "print(no_such_fn(1))\n")
    rc, _, err = _run_rill(["check", str(s_unk)], tmp)
    if rc == 0 or not LOC_RE.search(err):
        return False, f"unknown fn check failed: rc={rc} err={err!r}"

    # 3b. Wrong arity
    s_arity = _write_script(
        tmp,
        "bad_arity.rill",
        "fn add(a, b) {\n    return a + b\n}\nprint(add(1))\n",
    )
    rc, _, err = _run_rill(["check", str(s_arity)], tmp)
    if rc == 0 or not LOC_RE.search(err):
        return False, f"arity check failed: rc={rc} err={err!r}"

    # 4. Valid script with write_file and $ command must pass check with zero side effects
    sentinel_v = tmp / "sentinel_valid.txt"
    sentinel_cmd = tmp / "sentinel_cmd.txt"
    s_ok = _write_script(
        tmp,
        "valid_no_exec.rill",
        f'write_file("{sentinel_v}", "bad")\n$ touch {sentinel_cmd}\n',
    )
    rc, _, err = _run_rill(["check", str(s_ok)], tmp)
    if rc != 0 or sentinel_v.exists() or sentinel_cmd.exists():
        return (
            False,
            f"valid check failed: rc={rc} err={err!r} sentinel_v={sentinel_v.exists()} sentinel_cmd={sentinel_cmd.exists()}",
        )

    return True, "ok"


SCENARIOS: list[tuple[str, Callable[[Path], tuple[bool, str]]]] = [
    ("01_vars_math", sc_01_vars_math),
    ("02_strings", sc_02_strings),
    ("03_if_else", sc_03_if_else),
    ("04_while_loop", sc_04_while_loop),
    ("05_fn_recursion", sc_05_fn_recursion),
    ("06_lists", sc_06_lists),
    ("07_file_io", sc_07_file_io),
    ("08_execve_cmd", sc_08_execve_cmd),
    ("09_shell_injection_neg", sc_09_shell_injection_neg),
    ("10_pipeline", sc_10_pipeline),
    ("11_fail_fast", sc_11_fail_fast),
    ("12_check_neg_controls", sc_12_check_neg_controls),
]

GATE1_NAMES = {
    "01_vars_math",
    "05_fn_recursion",
    "08_execve_cmd",
    "09_shell_injection_neg",
    "10_pipeline",
    "11_fail_fast",
    "12_check_neg_controls",
}


def _collect_elf_diagnostics() -> tuple[str, str]:
    try:
        dyn = subprocess.run(
            ["readelf", "-d", str(RILL_BIN)],
            capture_output=True,
            text=True,
            check=False,
            timeout=10,
        )
        dyn_out = (dyn.stdout + dyn.stderr).strip()
    except subprocess.TimeoutExpired:
        dyn_out = "readelf timed out"
    try:
        ldd = subprocess.run(
            ["ldd", str(RILL_BIN)],
            capture_output=True,
            text=True,
            check=False,
            timeout=10,
        )
        ldd_out = (ldd.stdout + ldd.stderr).strip()
    except subprocess.TimeoutExpired:
        ldd_out = "ldd timed out"
    return dyn_out, ldd_out


def run_suite(mode: str) -> int:
    build_ok, build_out = run_build()
    if not build_ok:
        if mode == "gate0":
            print(
                json.dumps(
                    {
                        "passed": False,
                        "arch_ok": False,
                        "invariants_ok": False,
                        "binary_bytes": 0,
                        "error": f"build_failed: {build_out}",
                    }
                )
            )
        else:
            print(
                json.dumps(
                    {
                        "passed": False,
                        "primary": 0.0,
                        "invariants_ok": False,
                        "error": f"build_failed: {build_out}",
                    }
                )
            )
        return 1

    binary_bytes = RILL_BIN.stat().st_size
    arch_ok, arch_out = run_arch_pytest()

    if mode == "gate0":
        payload = {
            "passed": arch_ok,
            "arch_ok": arch_ok,
            "invariants_ok": arch_ok,
            "binary_bytes": binary_bytes,
        }
        print(json.dumps(payload))
        return 0 if arch_ok else 1

    selected = (
        [(n, fn) for n, fn in SCENARIOS if n in GATE1_NAMES]
        if mode == "gate1"
        else list(SCENARIOS)
    )
    denom = len(selected)
    results: dict[str, bool] = {}
    details: dict[str, str] = {}
    for name, fn in selected:
        with tempfile.TemporaryDirectory(prefix=f"rill_{name}_") as td:
            ok, msg = fn(Path(td))
        results[name] = ok
        details[name] = msg

    scenarios_passed = sum(1 for v in results.values() if v)
    primary = round(scenarios_passed / denom, 6)
    negative_controls_ok = (
        arch_ok
        and results.get("09_shell_injection_neg", False)
        and results.get("11_fail_fast", False)
        and results.get("12_check_neg_controls", False)
    )
    invariants_ok = arch_ok and negative_controls_ok and (scenarios_passed == denom)
    passed = invariants_ok

    summary_payload = {
        "mode": mode,
        "passed": passed,
        "primary": primary,
        "scenarios_passed": scenarios_passed,
        "scenarios_total": denom,
        "binary_bytes": binary_bytes,
        "arch_ok": arch_ok,
        "negative_controls_ok": negative_controls_ok,
        "invariants_ok": invariants_ok,
        "scenarios": {k: {"passed": results[k], "detail": details[k]} for k in results},
    }

    out_dir = REPO_ROOT / "artifacts" / ("dev" if mode == "dev" else "gate1")
    out_dir.mkdir(parents=True, exist_ok=True)
    summary_path = out_dir / "eval_summary.json"
    eyecheck_path = out_dir / "eyecheck_sample.txt"

    summary_path.write_text(json.dumps(summary_payload, indent=2) + "\n", encoding="utf-8")

    readelf_d, ldd_out = _collect_elf_diagnostics()
    lines = [
        f"Rill RSI Eval ({mode})",
        f"Binary: {RILL_BIN} ({binary_bytes} bytes)",
        f"Arch Gate 0: {'PASS' if arch_ok else 'FAIL'}",
        f"Scenarios: {scenarios_passed}/{denom} (primary={primary})",
        f"Negative Controls OK: {negative_controls_ok}",
        f"Invariants OK: {invariants_ok}",
        "",
        "Scenario Matrix:",
    ]
    for name in results:
        status = "PASS" if results[name] else "FAIL"
        lines.append(f"  [{status}] {name}: {details[name]}")
    lines.extend(
        [
            "",
            "--- readelf -d bin/rill ---",
            readelf_d or "(empty)",
            "",
            "--- ldd bin/rill ---",
            ldd_out or "(empty)",
            "",
            "--- pytest tests/test_arch.py ---",
            arch_out or "(empty)",
            "",
        ]
    )
    eyecheck_path.write_text("\n".join(lines), encoding="utf-8")

    stdout_payload = {
        "passed": passed,
        "primary": primary,
        "scenarios_passed": scenarios_passed,
        "scenarios_total": denom,
        "binary_bytes": binary_bytes,
        "negative_controls_ok": negative_controls_ok,
        "invariants_ok": invariants_ok,
    }
    print(json.dumps(stdout_payload))

    artifacts_ok = (
        summary_path.is_file()
        and summary_path.stat().st_size > 0
        and eyecheck_path.is_file()
        and eyecheck_path.stat().st_size > 0
    )
    return 0 if artifacts_ok else 1


def main() -> int:
    parser = argparse.ArgumentParser(description="Frozen RSI eval harness for Rill")
    grp = parser.add_mutually_exclusive_group(required=True)
    grp.add_argument("--gate0", action="store_true", help="Run architecture Gate 0 only")
    grp.add_argument("--gate1", action="store_true", help="Run fast subset + negative controls")
    grp.add_argument("--dev", action="store_true", help="Run full 12-scenario frozen dev suite")
    args = parser.parse_args()

    if args.gate0:
        return run_suite("gate0")
    if args.gate1:
        return run_suite("gate1")
    return run_suite("dev")


if __name__ == "__main__":
    raise SystemExit(main())
