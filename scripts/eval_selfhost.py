#!/usr/bin/env python3
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent
RILL_BIN = REPO_ROOT / "bin" / "rill"
COMPILER_SRC = REPO_ROOT / "compiler.rill"
ARCH_CFG_PATH = REPO_ROOT / "arch.json"
EVAL_INTERP = REPO_ROOT / "scripts" / "eval_interp.py"

FORBIDDEN_COMPILER_SUBSTRINGS = (
    "python3",
    "gcc",
    "clang",
    "/bin/sh",
    "/bin/bash",
    "/bin/dash",
    "/usr/bin/sh",
)
FORBIDDEN_CC_RE = re.compile(r"(?<![A-Za-z0-9_])cc(?![A-Za-z0-9_])")

STALE_BINARIES = (
    "bin/sum_app",
    "bin/fib_app",
    "bin/fib35_app",
    "bin/rillc_v1",
    "bin/rillc_v2",
    "bin/rillc_v3",
    "bin/fib_from_v2",
)


def _c_env() -> dict[str, str]:
    return {**os.environ, "LC_ALL": "C", "LANG": "C"}


def _load_arch_config() -> dict[str, Any]:
    return json.loads(ARCH_CFG_PATH.read_text(encoding="utf-8"))


def _sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        while True:
            chunk = fh.read(65536)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def _run_cmd(
    cmd: list[str],
    cwd: Path,
    timeout: float,
    env: dict[str, str] | None = None,
) -> tuple[int, str, str, float]:
    t0 = time.perf_counter()
    try:
        res = subprocess.run(
            cmd,
            cwd=str(cwd),
            env=env,
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        return res.returncode, res.stdout, res.stderr, elapsed_ms
    except subprocess.TimeoutExpired:
        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        return 124, "", "timeout", elapsed_ms
    except OSError as exc:
        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        return 127, "", str(exc), elapsed_ms


def _run_eval_interp(flag: str, timeout: float) -> tuple[int, dict[str, Any], str]:
    rc, out, err, _ = _run_cmd(
        [sys.executable, str(EVAL_INTERP), flag],
        cwd=REPO_ROOT,
        timeout=timeout,
    )
    data: dict[str, Any] = {}
    if out.strip():
        try:
            parsed = json.loads(out.strip().splitlines()[-1])
            if isinstance(parsed, dict):
                data = parsed
        except json.JSONDecodeError:
            data = {}
    detail = err.strip() or out.strip()
    return rc, data, detail


def verify_static_elf(binary: Path, cfg: dict) -> tuple[bool, str]:
    if not binary.is_file():
        return False, f"missing binary: {binary}"
    if not os.access(binary, os.X_OK):
        return False, f"binary not executable: {binary}"

    c_env = _c_env()

    rc, out, err, _ = _run_cmd(["readelf", "-h", str(binary)], REPO_ROOT, 10.0, env=c_env)
    if rc != 0:
        return False, f"readelf -h failed (rc={rc}): {(out + err).strip()}"
    if "ELF64" not in out:
        return False, f"not ELF64: {binary}"
    if "Advanced Micro Devices X86-64" not in out:
        return False, f"not x86-64: {binary}"

    rc, out, err, _ = _run_cmd(["readelf", "-d", str(binary)], REPO_ROOT, 10.0, env=c_env)
    if rc != 0:
        return False, f"readelf -d failed (rc={rc}): {(out + err).strip()}"
    if "NEEDED" in out:
        return False, f"dynamic NEEDED entry found in {binary}"

    rc, out, err, _ = _run_cmd(["ldd", str(binary)], REPO_ROOT, 10.0, env=c_env)
    ldd_out = (out + "\n" + err).lower()
    if "not a dynamic executable" not in ldd_out and "statically linked" not in ldd_out:
        return False, f"binary appears dynamically linked: {ldd_out.strip()}"

    rc, syms_out, syms_err, _ = _run_cmd(
        ["readelf", "-sW", str(binary)], REPO_ROOT, 10.0, env=c_env
    )
    if rc != 0:
        return False, f"readelf -sW failed (rc={rc}): {(syms_out + syms_err).strip()}"
    _, nm_out, _, _ = _run_cmd(["nm", str(binary)], REPO_ROOT, 10.0, env=c_env)
    combined_syms = syms_out + "\n" + nm_out
    for sym in cfg.get("forbidden_libc_symbols", []):
        pat = re.compile(rf"(?<![A-Za-z0-9_]){re.escape(sym)}(?![A-Za-z0-9_])")
        if pat.search(combined_syms):
            return False, f"forbidden libc symbol '{sym}' found in {binary}"

    try:
        raw_binary = binary.read_bytes()
    except OSError as exc:
        return False, f"failed reading binary {binary}: {exc}"
    for shell_path in cfg.get("forbidden_shell_paths", []):
        if shell_path.encode("utf-8") in raw_binary:
            return False, f"forbidden shell path '{shell_path}' found in {binary}"

    return True, "ok"


def audit_compiler_source(allow_missing: bool) -> tuple[bool, str]:
    if not COMPILER_SRC.is_file():
        if allow_missing:
            return True, "compiler.rill absent (baseline)"
        return False, "compiler.rill missing"
    try:
        src = COMPILER_SRC.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError) as exc:
        return False, f"failed reading compiler.rill: {exc}"

    for token in FORBIDDEN_COMPILER_SUBSTRINGS:
        if token in src:
            return False, f"forbidden token '{token}' in compiler.rill"
    if FORBIDDEN_CC_RE.search(src):
        return False, "forbidden token 'cc' in compiler.rill"
    return True, "ok"


def run_gate0() -> int:
    rc, data, _ = _run_eval_interp("--gate0", timeout=60.0)
    arch_ok = rc == 0 and data.get("passed") is True
    compiler_ok, _ = audit_compiler_source(allow_missing=True)
    passed = arch_ok and compiler_ok
    payload = {
        "passed": passed,
        "arch_ok": arch_ok,
        "compiler_audit_ok": compiler_ok,
        "invariants_ok": passed,
        "binary_bytes": data.get("binary_bytes", 0),
    }
    print(json.dumps(payload))
    return 0 if passed else 1


def run_gate1() -> int:
    rc, data, _ = _run_eval_interp("--dev", timeout=90.0)
    passed = (
        rc == 0
        and data.get("passed") is True
        and data.get("scenarios_passed") == 12
        and data.get("scenarios_total") == 12
    )
    payload = {
        "passed": passed,
        "primary": data.get("primary", 0.0),
        "scenarios_passed": data.get("scenarios_passed", 0),
        "scenarios_total": data.get("scenarios_total", 12),
        "invariants_ok": passed,
    }
    print(json.dumps(payload))
    return 0 if passed else 1


def _sc_01_stage1_regression() -> tuple[bool, str]:
    rc, data, detail = _run_eval_interp("--dev", timeout=90.0)
    ok = (
        rc == 0
        and data.get("passed") is True
        and data.get("scenarios_passed") == 12
    )
    if not ok:
        return False, f"stage1 eval failed (rc={rc}): {detail}"
    return True, "12/12 passed"


def _sc_02_v1_1_builtins() -> tuple[bool, str]:
    script_body = (
        'print(byte_at("ABC", 0))\n'
        'print(byte_at("ABC", 2))\n'
        'print(chr(65) + chr(66))\n'
        'print(to_str(0) + "," + to_str(-42) + "," + to_str(12345))\n'
        'print(slice("abcdef", 1, 4))\n'
        'print(slice("abcdef", 2, 2))\n'
        "let xs = [10, 20]\n"
        "list_push(xs, 30)\n"
        "list_push(xs, 40)\n"
        "list_set(xs, 1, 99)\n"
        "print(len(xs))\n"
        "print(xs[0])\n"
        "print(xs[1])\n"
        "print(xs[3])\n"
        "let ys = []\n"
        "let i = 0\n"
        "while i < 20 {\n"
        "    list_push(ys, i)\n"
        "    i = i + 1\n"
        "}\n"
        "print(len(ys))\n"
        "print(ys[19])\n"
        "print(argv(0))\n"
        "print(argv(1))\n"
    )
    expected = (
        "65\n"
        "67\n"
        "AB\n"
        "0,-42,12345\n"
        "bcd\n"
        "\n"
        "4\n"
        "10\n"
        "99\n"
        "40\n"
        "20\n"
        "19\n"
        "alpha\n"
        "beta\n"
    )
    with tempfile.TemporaryDirectory(prefix="rill_v1_1_") as td:
        script_path = Path(td) / "builtins_v1_1.rill"
        script_path.write_text(script_body, encoding="utf-8")

        rc_chk, out_chk, err_chk, _ = _run_cmd(
            [str(RILL_BIN), "check", str(script_path)], REPO_ROOT, 15.0
        )
        if rc_chk != 0:
            return False, f"check failed (rc={rc_chk}): {(out_chk + err_chk).strip()}"

        rc_run, out_run, err_run, _ = _run_cmd(
            [str(RILL_BIN), "run", str(script_path), "alpha", "beta"], REPO_ROOT, 15.0
        )
        if rc_run != 0 or out_run != expected:
            return (
                False,
                f"run failed (rc={rc_run}) out={out_run!r} expected={expected!r} err={err_run!r}",
            )
    return True, "ok"


def _sc_03_compile_sum(cfg: dict[str, Any]) -> tuple[bool, str]:
    audit_ok, audit_msg = audit_compiler_source(allow_missing=False)
    if not audit_ok:
        return False, audit_msg

    rc_chk, out_chk, err_chk, _ = _run_cmd(
        [str(RILL_BIN), "check", str(COMPILER_SRC)], REPO_ROOT, 30.0
    )
    if rc_chk != 0:
        return False, f"compiler.rill check failed (rc={rc_chk}): {(out_chk + err_chk).strip()}"

    sum_app = REPO_ROOT / "bin" / "sum_app"
    rc_comp, out_comp, err_comp, _ = _run_cmd(
        [str(RILL_BIN), "run", str(COMPILER_SRC), "examples/sum.rill", "bin/sum_app"],
        REPO_ROOT,
        60.0,
    )
    if rc_comp != 0:
        return False, f"compile sum failed (rc={rc_comp}): {(out_comp + err_comp).strip()}"

    elf_ok, elf_msg = verify_static_elf(sum_app, cfg)
    if not elf_ok:
        return False, elf_msg

    rc_exec, out_exec, err_exec, _ = _run_cmd([str(sum_app)], REPO_ROOT, 15.0)
    if rc_exec != 0 or out_exec != "5\n":
        return False, f"sum_app failed (rc={rc_exec}) out={out_exec!r} err={err_exec!r}"
    return True, "ok"


def _sc_04_compile_fib_and_bench(
    cfg: dict[str, Any], benchmarks: dict[str, Any]
) -> tuple[bool, str]:
    if not COMPILER_SRC.is_file():
        return False, "compiler.rill missing"

    fib_app = REPO_ROOT / "bin" / "fib_app"
    rc_comp, out_comp, err_comp, _ = _run_cmd(
        [str(RILL_BIN), "run", str(COMPILER_SRC), "examples/fib_bench.rill", "bin/fib_app"],
        REPO_ROOT,
        60.0,
    )
    if rc_comp != 0:
        return False, f"compile fib_bench failed (rc={rc_comp}): {(out_comp + err_comp).strip()}"

    elf_ok, elf_msg = verify_static_elf(fib_app, cfg)
    if not elf_ok:
        return False, elf_msg

    fib30_samples: list[float] = []
    for _ in range(3):
        rc, out, err, ms = _run_cmd([str(fib_app)], REPO_ROOT, 15.0)
        if rc != 0 or out != "832040\n":
            return False, f"fib_app failed (rc={rc}) out={out!r} err={err!r}"
        fib30_samples.append(ms)
    compiled_fib30_ms = round(statistics.median(fib30_samples), 3)

    rc_i, out_i, err_i, interp_fib30_ms = _run_cmd(
        [str(RILL_BIN), "run", "examples/fib_bench.rill"], REPO_ROOT, 60.0
    )
    if rc_i != 0 or out_i != "832040\n":
        return False, f"interp fib_bench failed (rc={rc_i}) out={out_i!r} err={err_i!r}"
    interp_fib30_ms = round(interp_fib30_ms, 3)

    py_fib30_code = (
        "def fib(n): return n if n <= 1 else fib(n-1) + fib(n-2)\nprint(fib(30))"
    )
    rc_p30, out_p30, err_p30, python3_fib30_ms = _run_cmd(
        [sys.executable, "-c", py_fib30_code], REPO_ROOT, 30.0
    )
    if rc_p30 != 0 or out_p30 != "832040\n":
        return False, f"python3 fib(30) failed (rc={rc_p30}) out={out_p30!r} err={err_p30!r}"
    python3_fib30_ms = round(python3_fib30_ms, 3)

    fib35_app = REPO_ROOT / "bin" / "fib35_app"
    rc_c35, out_c35, err_c35, _ = _run_cmd(
        [str(RILL_BIN), "run", str(COMPILER_SRC), "examples/fib35.rill", "bin/fib35_app"],
        REPO_ROOT,
        60.0,
    )
    if rc_c35 != 0:
        return False, f"compile fib35 failed (rc={rc_c35}): {(out_c35 + err_c35).strip()}"

    elf35_ok, elf35_msg = verify_static_elf(fib35_app, cfg)
    if not elf35_ok:
        return False, elf35_msg

    fib35_samples: list[float] = []
    for _ in range(3):
        rc, out, err, ms = _run_cmd([str(fib35_app)], REPO_ROOT, 30.0)
        if rc != 0 or out != "9227465\n":
            return False, f"fib35_app failed (rc={rc}) out={out!r} err={err!r}"
        fib35_samples.append(ms)
    compiled_fib35_ms = round(statistics.median(fib35_samples), 3)

    py_fib35_code = (
        "def fib(n): return n if n <= 1 else fib(n-1) + fib(n-2)\nprint(fib(35))"
    )
    py35_samples: list[float] = []
    for _ in range(3):
        rc, out, err, ms = _run_cmd([sys.executable, "-c", py_fib35_code], REPO_ROOT, 60.0)
        if rc != 0 or out != "9227465\n":
            return False, f"python3 fib(35) failed (rc={rc}) out={out!r} err={err!r}"
        py35_samples.append(ms)
    python3_fib35_ms = round(statistics.median(py35_samples), 3)

    speedup_vs_python = round(python3_fib35_ms / max(compiled_fib35_ms, 0.001), 2)
    speedup_vs_interp = round(interp_fib30_ms / max(compiled_fib30_ms, 0.001), 2)

    benchmarks.update(
        {
            "compiled_fib30_ms": compiled_fib30_ms,
            "interp_fib30_ms": interp_fib30_ms,
            "python3_fib30_ms": python3_fib30_ms,
            "compiled_fib35_ms": compiled_fib35_ms,
            "python3_fib35_ms": python3_fib35_ms,
            "speedup_vs_python": speedup_vs_python,
            "speedup_vs_interp": speedup_vs_interp,
        }
    )
    return (
        True,
        f"fib30={compiled_fib30_ms}ms vs interp={interp_fib30_ms}ms ({speedup_vs_interp}x); "
        f"fib35={compiled_fib35_ms}ms vs py={python3_fib35_ms}ms ({speedup_vs_python}x)",
    )


def _sc_05_bootstrap_stage1(
    cfg: dict[str, Any], binaries: dict[str, Any]
) -> tuple[bool, str]:
    if not COMPILER_SRC.is_file():
        return False, "compiler.rill missing"

    v1 = REPO_ROOT / "bin" / "rillc_v1"
    rc, out, err, _ = _run_cmd(
        [str(RILL_BIN), "run", str(COMPILER_SRC), "compiler.rill", "bin/rillc_v1"],
        REPO_ROOT,
        120.0,
    )
    if rc != 0:
        return False, f"bootstrap stage1 failed (rc={rc}): {(out + err).strip()}"

    elf_ok, elf_msg = verify_static_elf(v1, cfg)
    if not elf_ok:
        return False, elf_msg

    size_bytes = v1.stat().st_size
    digest = _sha256_file(v1)
    binaries["rillc_v1"] = {"sha256": digest, "bytes": size_bytes}
    return True, f"bytes={size_bytes} sha256={digest}"


def _sc_06_bootstrap_stage2_selfhost(
    cfg: dict[str, Any], binaries: dict[str, Any]
) -> tuple[bool, str]:
    v1 = REPO_ROOT / "bin" / "rillc_v1"
    if not v1.is_file() or not os.access(v1, os.X_OK):
        return False, "bin/rillc_v1 missing"

    v2 = REPO_ROOT / "bin" / "rillc_v2"
    rc, out, err, _ = _run_cmd([str(v1), "compiler.rill", "bin/rillc_v2"], REPO_ROOT, 60.0)
    if rc != 0:
        return False, f"bootstrap stage2 failed (rc={rc}): {(out + err).strip()}"

    elf_ok, elf_msg = verify_static_elf(v2, cfg)
    if not elf_ok:
        return False, elf_msg

    fib_from_v2 = REPO_ROOT / "bin" / "fib_from_v2"
    rc_fib, out_fib, err_fib, _ = _run_cmd(
        [str(v2), "examples/fib_bench.rill", "bin/fib_from_v2"], REPO_ROOT, 60.0
    )
    if rc_fib != 0:
        return False, f"v2 compile fib_bench failed (rc={rc_fib}): {(out_fib + err_fib).strip()}"

    elf_fib_ok, elf_fib_msg = verify_static_elf(fib_from_v2, cfg)
    if not elf_fib_ok:
        return False, elf_fib_msg

    rc_run, out_run, err_run, _ = _run_cmd([str(fib_from_v2)], REPO_ROOT, 15.0)
    if rc_run != 0 or out_run != "832040\n":
        return False, f"fib_from_v2 failed (rc={rc_run}) out={out_run!r} err={err_run!r}"

    size_bytes = v2.stat().st_size
    digest = _sha256_file(v2)
    binaries["rillc_v2"] = {"sha256": digest, "bytes": size_bytes}
    return True, f"bytes={size_bytes} sha256={digest}"


def _sc_07_twin_binary_fixedpoint(
    cfg: dict[str, Any], binaries: dict[str, Any]
) -> tuple[bool, str, bool]:
    v2 = REPO_ROOT / "bin" / "rillc_v2"
    if not v2.is_file() or not os.access(v2, os.X_OK):
        return False, "bin/rillc_v2 missing", False

    v3 = REPO_ROOT / "bin" / "rillc_v3"
    rc, out, err, _ = _run_cmd([str(v2), "compiler.rill", "bin/rillc_v3"], REPO_ROOT, 60.0)
    if rc != 0:
        return False, f"bootstrap stage3 failed (rc={rc}): {(out + err).strip()}", False

    elf_ok, elf_msg = verify_static_elf(v3, cfg)
    if not elf_ok:
        return False, elf_msg, False

    size_bytes = v3.stat().st_size
    digest_v3 = _sha256_file(v3)
    binaries["rillc_v3"] = {"sha256": digest_v3, "bytes": size_bytes}

    v2_info = binaries.get("rillc_v2") or {}
    digest_v2 = v2_info.get("sha256", "")
    twin_match = bool(digest_v2) and (digest_v2 == digest_v3)
    if not twin_match:
        return False, f"sha256 mismatch: v2={digest_v2} v3={digest_v3}", False
    return True, f"bytes={size_bytes} sha256={digest_v3} (twin match)", True


def run_dev() -> int:
    for rel_path in STALE_BINARIES:
        (REPO_ROOT / rel_path).unlink(missing_ok=True)

    try:
        cfg = _load_arch_config()
    except (OSError, json.JSONDecodeError) as exc:
        cfg = {}
        cfg_err = str(exc)
    else:
        cfg_err = ""

    results: dict[str, bool] = {}
    details: dict[str, str] = {}
    binaries: dict[str, Any] = {}
    benchmarks: dict[str, Any] = {
        "compiled_fib30_ms": 0.0,
        "interp_fib30_ms": 0.0,
        "python3_fib30_ms": 0.0,
        "compiled_fib35_ms": 0.0,
        "python3_fib35_ms": 0.0,
        "speedup_vs_python": 0.0,
        "speedup_vs_interp": 0.0,
    }
    twin_match = False

    results["01_stage1_regression"], details["01_stage1_regression"] = _sc_01_stage1_regression()
    results["02_v1_1_builtins"], details["02_v1_1_builtins"] = _sc_02_v1_1_builtins()

    if cfg_err:
        for name in (
            "03_compile_sum",
            "04_compile_fib_and_bench",
            "05_bootstrap_stage1",
            "06_bootstrap_stage2_selfhost",
            "07_twin_binary_fixedpoint",
        ):
            results[name] = False
            details[name] = f"arch.json error: {cfg_err}"
    else:
        results["03_compile_sum"], details["03_compile_sum"] = _sc_03_compile_sum(cfg)
        results["04_compile_fib_and_bench"], details["04_compile_fib_and_bench"] = (
            _sc_04_compile_fib_and_bench(cfg, benchmarks)
        )
        results["05_bootstrap_stage1"], details["05_bootstrap_stage1"] = (
            _sc_05_bootstrap_stage1(cfg, binaries)
        )
        results["06_bootstrap_stage2_selfhost"], details["06_bootstrap_stage2_selfhost"] = (
            _sc_06_bootstrap_stage2_selfhost(cfg, binaries)
        )
        ok7, msg7, twin_match = _sc_07_twin_binary_fixedpoint(cfg, binaries)
        results["07_twin_binary_fixedpoint"] = ok7
        details["07_twin_binary_fixedpoint"] = msg7

    scenarios_passed = sum(1 for v in results.values() if v)
    primary = round(scenarios_passed / 7, 6)
    compiler_audit_ok, compiler_audit_msg = audit_compiler_source(allow_missing=False)

    rc_g0, g0_data, _ = _run_eval_interp("--gate0", timeout=60.0)
    arch_ok = rc_g0 == 0 and g0_data.get("passed") is True

    speedup_vs_python = float(benchmarks.get("speedup_vs_python", 0.0))
    speedup_vs_interp = float(benchmarks.get("speedup_vs_interp", 0.0))
    invariants_ok = (
        arch_ok and compiler_audit_ok and (scenarios_passed == 7) and twin_match
    )
    passed = invariants_ok

    summary_payload = {
        "mode": "dev",
        "passed": passed,
        "primary": primary,
        "scenarios_passed": scenarios_passed,
        "scenarios_total": 7,
        "arch_ok": arch_ok,
        "compiler_audit_ok": compiler_audit_ok,
        "compiler_audit_detail": compiler_audit_msg,
        "twin_match": twin_match,
        "speedup_vs_python": speedup_vs_python,
        "speedup_vs_interp": speedup_vs_interp,
        "invariants_ok": invariants_ok,
        "binaries": binaries,
        "benchmarks": benchmarks,
        "scenarios": {k: {"passed": results[k], "detail": details[k]} for k in results},
    }

    out_dir = REPO_ROOT / "artifacts" / "selfhost"
    out_dir.mkdir(parents=True, exist_ok=True)
    summary_path = out_dir / "eval_summary.json"
    report_path = out_dir / "eval_report.txt"

    summary_path.write_text(json.dumps(summary_payload, indent=2) + "\n", encoding="utf-8")

    lines = [
        "Rill Self-Host Eval (dev)",
        f"Arch Gate 0: {'PASS' if arch_ok else 'FAIL'}",
        f"Compiler Audit: {'PASS' if compiler_audit_ok else 'FAIL'} ({compiler_audit_msg})",
        f"Scenarios: {scenarios_passed}/7 (primary={primary})",
        f"Twin Match: {twin_match}",
        f"Invariants OK: {invariants_ok}",
        "",
        "Scenario Matrix:",
    ]
    for name in results:
        status = "PASS" if results[name] else "FAIL"
        lines.append(f"  [{status}] {name}: {details[name]}")

    lines.extend(["", "Bootstrap Binaries:"])
    for bname in ("rillc_v1", "rillc_v2", "rillc_v3"):
        info = binaries.get(bname)
        if info:
            lines.append(
                f"  {bname}: {info['bytes']} bytes | sha256={info['sha256']}"
            )
        else:
            lines.append(f"  {bname}: (not built)")

    lines.extend(
        [
            "",
            "Speed Benchmark Table (compiled vs interp vs python3):",
            "  workload | compiled_ms | interp_ms | python3_ms | speedup_vs_interp | speedup_vs_python",
            (
                f"  fib(30)  | {benchmarks['compiled_fib30_ms']} | "
                f"{benchmarks['interp_fib30_ms']} | {benchmarks['python3_fib30_ms']} | "
                f"{speedup_vs_interp}x | -"
            ),
            (
                f"  fib(35)  | {benchmarks['compiled_fib35_ms']} | "
                f"- | {benchmarks['python3_fib35_ms']} | "
                f"- | {speedup_vs_python}x"
            ),
            "",
        ]
    )
    report_path.write_text("\n".join(lines), encoding="utf-8")

    stdout_payload = {
        "passed": passed,
        "primary": primary,
        "scenarios_passed": scenarios_passed,
        "scenarios_total": 7,
        "twin_match": twin_match,
        "speedup_vs_python": speedup_vs_python,
        "invariants_ok": invariants_ok,
    }
    print(json.dumps(stdout_payload))

    artifacts_ok = (
        summary_path.is_file()
        and summary_path.stat().st_size > 0
        and report_path.is_file()
        and report_path.stat().st_size > 0
    )
    return 0 if artifacts_ok else 1


def main() -> int:
    parser = argparse.ArgumentParser(description="Frozen Stage 2 self-hosting eval harness for Rill")
    grp = parser.add_mutually_exclusive_group(required=True)
    grp.add_argument("--gate0", action="store_true", help="Run Gate 0 architecture + compiler audit")
    grp.add_argument("--gate1", action="store_true", help="Run Stage 1 regression gate")
    grp.add_argument("--dev", action="store_true", help="Run full 7-scenario self-host dev suite")
    args = parser.parse_args()

    if args.gate0:
        return run_gate0()
    if args.gate1:
        return run_gate1()
    return run_dev()


if __name__ == "__main__":
    raise SystemExit(main())
