#!/usr/bin/env python3
from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import re
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import eval_selfhost  # noqa: E402

REPO_ROOT = SCRIPT_DIR.parent
COMPILER_SRC = REPO_ROOT / "compiler.rill"
RILLC_V2 = REPO_ROOT / "bin" / "rillc_v2"
RILLC_V3 = REPO_ROOT / "bin" / "rillc_v3"
EVAL_SELFHOST = SCRIPT_DIR / "eval_selfhost.py"
ARCH_CFG_PATH = REPO_ROOT / "arch.json"
BENCH_DIR = REPO_ROOT / "benchmarks"

DEV_TASKS = (
    "00_micro_collatz",
    "01_fib36",
    "02_sieve",
    "03_quicksort",
    "04_knapsack_dp",
    "05_collatz_max",
)
MAIN_DEV_TASKS = (
    "01_fib36",
    "02_sieve",
    "03_quicksort",
    "04_knapsack_dp",
    "05_collatz_max",
)
HOLDOUT_TASKS = (
    "h1_coin_change",
    "h2_lis_dp",
    "h3_gcd_sum",
)

INT_LINE_RE = re.compile(r"^-?\d+$")
RUNS_PER_TASK = 3
BASH_TIMEOUT_S = 2.0
PY_TIMEOUT_S = 60.0
NATIVE_TIMEOUT_S = 30.0
COMPILE_TIMEOUT_S = 60.0


def _compile_env() -> dict[str, str]:
    env = dict(os.environ)
    env["CCACHE_DISABLE"] = "1"
    env["LC_ALL"] = "C"
    env["LANG"] = "C"
    return env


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
) -> tuple[int, str, str, float, bool]:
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
        return res.returncode, res.stdout, res.stderr, elapsed_ms, False
    except subprocess.TimeoutExpired:
        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        return 124, "", "timeout", elapsed_ms, True
    except OSError as exc:
        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        return 127, "", str(exc), elapsed_ms, False


def _parse_last_json(text: str) -> dict[str, Any]:
    if not text.strip():
        return {}
    try:
        parsed = json.loads(text.strip().splitlines()[-1])
        if isinstance(parsed, dict):
            return parsed
    except json.JSONDecodeError:
        pass
    return {}


def _geomean(values: list[float]) -> float:
    if not values:
        return 0.0
    if any(v <= 0.0 for v in values):
        return 0.0
    return math.exp(sum(math.log(v) for v in values) / len(values))


def _time_runner(
    cmd: list[str],
    cwd: Path,
    timeout: float,
    runs: int = RUNS_PER_TASK,
    stop_on_first_timeout: bool = False,
) -> dict[str, Any]:
    samples: list[float] = []
    stdout_val: str | None = None
    for idx in range(runs):
        rc, out, err, ms, timed_out = _run_cmd(cmd, cwd=cwd, timeout=timeout)
        if timed_out:
            if stop_on_first_timeout and idx == 0:
                return {
                    "ok": True,
                    "timed_out": True,
                    "median_ms": None,
                    "samples_ms": [round(ms, 3)],
                    "stdout": None,
                    "error": f"timeout>{timeout:.1f}s",
                }
            return {
                "ok": False,
                "timed_out": True,
                "median_ms": None,
                "samples_ms": samples,
                "stdout": None,
                "error": f"timeout>{timeout:.1f}s",
            }
        if rc != 0:
            return {
                "ok": False,
                "timed_out": False,
                "median_ms": None,
                "samples_ms": samples,
                "stdout": out.strip(),
                "error": f"rc={rc}: {(err or out).strip()[:200]}",
            }
        cur_out = out.strip()
        if stdout_val is None:
            stdout_val = cur_out
        elif cur_out != stdout_val:
            return {
                "ok": False,
                "timed_out": False,
                "median_ms": None,
                "samples_ms": samples,
                "stdout": cur_out,
                "error": f"nondeterministic stdout: {stdout_val!r} vs {cur_out!r}",
            }
        samples.append(round(ms, 3))

    return {
        "ok": True,
        "timed_out": False,
        "median_ms": round(statistics.median(samples), 3),
        "samples_ms": samples,
        "stdout": stdout_val,
        "error": "",
    }


def _compile_rill_and_verify(
    src_path: Path,
    out_bin: Path,
    cfg: dict[str, Any],
    cwd: Path,
) -> tuple[bool, str]:
    if not RILLC_V2.is_file() or not os.access(RILLC_V2, os.X_OK):
        return False, f"missing compiler: {RILLC_V2}"
    rc, out, err, _, timed_out = _run_cmd(
        [str(RILLC_V2), str(src_path), str(out_bin)],
        cwd=cwd,
        timeout=COMPILE_TIMEOUT_S,
        env=_compile_env(),
    )
    if timed_out or rc != 0:
        return False, f"rillc_v2 failed (rc={rc}): {(out + err).strip()[:240]}"
    elf_ok, elf_msg = eval_selfhost.verify_static_elf(out_bin, cfg)
    if not elf_ok:
        return False, elf_msg
    return True, "ok"


def _compile_native(
    compiler: str,
    opt_flag: str,
    src_path: Path,
    out_bin: Path,
    cwd: Path,
) -> tuple[bool, str]:
    rc, out, err, _, timed_out = _run_cmd(
        [compiler, opt_flag, str(src_path), "-o", str(out_bin)],
        cwd=cwd,
        timeout=COMPILE_TIMEOUT_S,
        env=_compile_env(),
    )
    if timed_out or rc != 0:
        return False, f"{compiler} {opt_flag} failed (rc={rc}): {(out + err).strip()[:240]}"
    return True, "ok"


def _ensure_fresh_rillc_v2() -> tuple[bool, str]:
    needs_build = False
    if not RILLC_V2.is_file() or not os.access(RILLC_V2, os.X_OK):
        needs_build = True
    elif COMPILER_SRC.is_file() and RILLC_V2.stat().st_mtime < COMPILER_SRC.stat().st_mtime:
        needs_build = True

    if not needs_build:
        return True, "fresh"

    rc, out, err, _, timed_out = _run_cmd(
        [sys.executable, str(EVAL_SELFHOST), "--dev"],
        cwd=REPO_ROOT,
        timeout=240.0,
    )
    data = _parse_last_json(out)
    ok = (
        not timed_out
        and rc == 0
        and data.get("passed") is True
        and data.get("scenarios_passed") == 7
        and data.get("twin_match") is True
        and RILLC_V2.is_file()
    )
    if not ok:
        return False, f"selfhost rebuild failed (rc={rc}): {(err or out).strip()[:240]}"
    return True, "rebuilt"


def run_gate0() -> int:
    rc, out, err, _, timed_out = _run_cmd(
        [sys.executable, str(EVAL_SELFHOST), "--gate0"],
        cwd=REPO_ROOT,
        timeout=90.0,
    )
    if out.strip():
        print(out.strip())
    else:
        payload = {
            "passed": False,
            "invariants_ok": False,
            "error": err.strip() or ("timeout" if timed_out else f"rc={rc}"),
        }
        print(json.dumps(payload))
    return rc if not timed_out else 1


def run_gate1() -> int:
    rc, out, err, _, timed_out = _run_cmd(
        [sys.executable, str(EVAL_SELFHOST), "--dev"],
        cwd=REPO_ROOT,
        timeout=240.0,
    )
    data = _parse_last_json(out)
    scenarios_passed = int(data.get("scenarios_passed", 0))
    twin_match = bool(data.get("twin_match", False))
    passed = (
        not timed_out
        and rc == 0
        and data.get("passed") is True
        and scenarios_passed == 7
        and twin_match is True
    )
    payload = {
        "passed": passed,
        "scenarios_passed": scenarios_passed,
        "twin_match": twin_match,
        "invariants_ok": passed,
    }
    print(json.dumps(payload))
    return 0 if passed else 1


def _fmt_ms(val: float | None, timed_out: bool = False) -> str:
    if timed_out:
        return ">2000ms (T/O)"
    if val is None:
        return "ERR"
    return f"{val:.3f}"


def run_dev() -> int:
    invariants_ok = True
    errors: list[str] = []

    fresh_ok, fresh_msg = _ensure_fresh_rillc_v2()
    if not fresh_ok:
        invariants_ok = False
        errors.append(fresh_msg)

    try:
        cfg = json.loads(ARCH_CFG_PATH.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        cfg = {}
        invariants_ok = False
        errors.append(f"arch.json error: {exc}")

    task_results: dict[str, dict[str, Any]] = {}

    if invariants_ok:
        with tempfile.TemporaryDirectory(dir="/tmp", prefix="rill_bench_") as td:
            tmp_dir = Path(td)
            for task in DEV_TASKS:
                t_res: dict[str, Any] = {
                    "oracle_stdout": None,
                    "match_ok": False,
                    "runners": {},
                    "errors": [],
                }
                rill_src = BENCH_DIR / "rill" / f"{task}.rill"
                c_src = BENCH_DIR / "c" / f"{task}.c"
                cpp_src = BENCH_DIR / "cpp" / f"{task}.cpp"
                py_src = BENCH_DIR / "py" / f"{task}.py"
                bash_src = BENCH_DIR / "bash" / f"{task}.sh"

                rill_bin = tmp_dir / f"{task}_rill"
                c_o0_bin = tmp_dir / f"{task}_c_o0"
                c_o2_bin = tmp_dir / f"{task}_c_o2"
                cpp_o2_bin = tmp_dir / f"{task}_cpp_o2"

                ok_r, msg_r = _compile_rill_and_verify(rill_src, rill_bin, cfg, tmp_dir)
                if not ok_r:
                    invariants_ok = False
                    t_res["errors"].append(f"rill compile/elf: {msg_r}")

                ok_c0, msg_c0 = _compile_native("gcc", "-O0", c_src, c_o0_bin, tmp_dir)
                if not ok_c0:
                    invariants_ok = False
                    t_res["errors"].append(msg_c0)

                ok_c2, msg_c2 = _compile_native("gcc", "-O2", c_src, c_o2_bin, tmp_dir)
                if not ok_c2:
                    invariants_ok = False
                    t_res["errors"].append(msg_c2)

                ok_cpp, msg_cpp = _compile_native("g++", "-O2", cpp_src, cpp_o2_bin, tmp_dir)
                if not ok_cpp:
                    invariants_ok = False
                    t_res["errors"].append(msg_cpp)

                if ok_r:
                    t_res["runners"]["rill"] = _time_runner(
                        [str(rill_bin)], tmp_dir, NATIVE_TIMEOUT_S
                    )
                else:
                    t_res["runners"]["rill"] = {"ok": False, "timed_out": False, "median_ms": None, "stdout": None, "error": msg_r}

                if ok_c0:
                    t_res["runners"]["c_o0"] = _time_runner(
                        [str(c_o0_bin)], tmp_dir, NATIVE_TIMEOUT_S
                    )
                else:
                    t_res["runners"]["c_o0"] = {"ok": False, "timed_out": False, "median_ms": None, "stdout": None, "error": msg_c0}

                if ok_c2:
                    t_res["runners"]["c_o2"] = _time_runner(
                        [str(c_o2_bin)], tmp_dir, NATIVE_TIMEOUT_S
                    )
                else:
                    t_res["runners"]["c_o2"] = {"ok": False, "timed_out": False, "median_ms": None, "stdout": None, "error": msg_c2}

                if ok_cpp:
                    t_res["runners"]["cpp_o2"] = _time_runner(
                        [str(cpp_o2_bin)], tmp_dir, NATIVE_TIMEOUT_S
                    )
                else:
                    t_res["runners"]["cpp_o2"] = {"ok": False, "timed_out": False, "median_ms": None, "stdout": None, "error": msg_cpp}

                t_res["runners"]["py"] = _time_runner(
                    [sys.executable, str(py_src)], tmp_dir, PY_TIMEOUT_S
                )
                t_res["runners"]["bash"] = _time_runner(
                    ["bash", str(bash_src)],
                    tmp_dir,
                    BASH_TIMEOUT_S,
                    stop_on_first_timeout=True,
                )

                oracle = t_res["runners"]["c_o2"].get("stdout")
                t_res["oracle_stdout"] = oracle
                oracle_valid = (
                    t_res["runners"]["c_o2"].get("ok") is True
                    and isinstance(oracle, str)
                    and bool(INT_LINE_RE.match(oracle))
                )
                if not oracle_valid:
                    invariants_ok = False
                    t_res["errors"].append(f"invalid c_o2 oracle output: {oracle!r}")

                match_ok = oracle_valid
                for rname in ("rill", "c_o0", "c_o2", "cpp_o2", "py", "bash"):
                    rinfo = t_res["runners"][rname]
                    if rname == "bash" and rinfo.get("timed_out"):
                        continue
                    if not rinfo.get("ok"):
                        match_ok = False
                        t_res["errors"].append(f"{rname} failed: {rinfo.get('error')}")
                    elif rinfo.get("stdout") != oracle:
                        match_ok = False
                        t_res["errors"].append(
                            f"{rname} stdout mismatch: {rinfo.get('stdout')!r} != {oracle!r}"
                        )

                t_res["match_ok"] = match_ok
                if not match_ok:
                    invariants_ok = False
                    errors.extend(f"{task}: {e}" for e in t_res["errors"])
                task_results[task] = t_res

    ratios_c_o0: list[float] = []
    ratios_py: list[float] = []
    ratios_c_o2: list[float] = []
    total_rill_ms = 0.0

    if invariants_ok:
        for task in MAIN_DEV_TASKS:
            runners = task_results[task]["runners"]
            rill_ms = max(float(runners["rill"]["median_ms"]), 0.001)
            c_o0_ms = max(float(runners["c_o0"]["median_ms"]), 0.001)
            c_o2_ms = max(float(runners["c_o2"]["median_ms"]), 0.001)
            py_ms = max(float(runners["py"]["median_ms"]), 0.001)
            ratios_c_o0.append(c_o0_ms / rill_ms)
            ratios_py.append(py_ms / rill_ms)
            ratios_c_o2.append(c_o2_ms / rill_ms)
            total_rill_ms += float(runners["rill"]["median_ms"])

    speedup_vs_gcc_o0 = round(_geomean(ratios_c_o0), 4) if invariants_ok else 0.0
    geom_speedup_vs_py = round(_geomean(ratios_py), 4) if invariants_ok else 0.0
    geom_ratio_vs_gcc_o2 = round(_geomean(ratios_c_o2), 4) if invariants_ok else 0.0
    total_rill_ms = round(total_rill_ms, 3)

    binaries: dict[str, dict[str, Any]] = {}
    for bname, bpath in (("rillc_v2", RILLC_V2), ("rillc_v3", RILLC_V3)):
        if bpath.is_file():
            binaries[bname] = {
                "sha256": _sha256_file(bpath),
                "bytes": bpath.stat().st_size,
            }

    passed = invariants_ok and speedup_vs_gcc_o0 > 0.0

    summary_payload = {
        "mode": "dev",
        "passed": passed,
        "primary": speedup_vs_gcc_o0,
        "speedup_vs_gcc_o0": speedup_vs_gcc_o0,
        "geom_speedup_vs_py": geom_speedup_vs_py,
        "geom_ratio_vs_gcc_o2": geom_ratio_vs_gcc_o2,
        "total_rill_ms": total_rill_ms,
        "invariants_ok": invariants_ok,
        "errors": errors,
        "binaries": binaries,
        "tasks": task_results,
    }

    out_dir = REPO_ROOT / "artifacts" / "bench"
    out_dir.mkdir(parents=True, exist_ok=True)
    summary_path = out_dir / "eval_summary.json"
    eyecheck_path = out_dir / "eyecheck_sample.txt"
    summary_path.write_text(json.dumps(summary_payload, indent=2) + "\n", encoding="utf-8")

    lines = [
        "Rill Speed Showdown Benchmark (dev)",
        f"Passed: {passed} | Invariants OK: {invariants_ok}",
        "",
        f"{'Task':<18} | {'Output':>12} | {'rill(ms)':>9} | {'c-O0(ms)':>9} | {'c-O2(ms)':>9} | {'cpp-O2(ms)':>10} | {'py(ms)':>9} | {'bash(ms)':>13}",
        "-" * 106,
    ]
    for task in DEV_TASKS:
        t_res = task_results.get(task)
        if not t_res:
            lines.append(f"{task:<18} | {'N/A':>12} | {'ERR':>9} | {'ERR':>9} | {'ERR':>9} | {'ERR':>10} | {'ERR':>9} | {'ERR':>13}")
            continue
        r = t_res["runners"]
        out_str = str(t_res.get("oracle_stdout") or "ERR")
        lines.append(
            f"{task:<18} | {out_str:>12} | "
            f"{_fmt_ms(r['rill']['median_ms']):>9} | "
            f"{_fmt_ms(r['c_o0']['median_ms']):>9} | "
            f"{_fmt_ms(r['c_o2']['median_ms']):>9} | "
            f"{_fmt_ms(r['cpp_o2']['median_ms']):>10} | "
            f"{_fmt_ms(r['py']['median_ms']):>9} | "
            f"{_fmt_ms(r['bash']['median_ms'], r['bash'].get('timed_out', False)):>13}"
        )

    lines.extend(
        [
            "",
            "Main 5 Tasks (01_fib36..05_collatz_max) Aggregate Metrics:",
            f"  speedup_vs_gcc_o0 (primary): {speedup_vs_gcc_o0:.4f}x",
            f"  geom_speedup_vs_py:          {geom_speedup_vs_py:.4f}x",
            f"  geom_ratio_vs_gcc_o2:        {geom_ratio_vs_gcc_o2:.4f}x",
            f"  total_rill_ms:               {total_rill_ms:.3f} ms",
            "",
            "Twin Binaries:",
        ]
    )
    for bname in ("rillc_v2", "rillc_v3"):
        info = binaries.get(bname)
        if info:
            lines.append(f"  {bname}: {info['bytes']} bytes | sha256={info['sha256']}")
        else:
            lines.append(f"  {bname}: (absent)")
    if errors:
        lines.extend(["", "Errors:"])
        for err in errors:
            lines.append(f"  - {err}")
    lines.append("")
    eyecheck_path.write_text("\n".join(lines), encoding="utf-8")

    stdout_payload = {
        "passed": passed,
        "primary": speedup_vs_gcc_o0,
        "speedup_vs_gcc_o0": speedup_vs_gcc_o0,
        "geom_speedup_vs_py": geom_speedup_vs_py,
        "geom_ratio_vs_gcc_o2": geom_ratio_vs_gcc_o2,
        "total_rill_ms": total_rill_ms,
        "invariants_ok": invariants_ok,
    }
    print(json.dumps(stdout_payload))

    artifacts_ok = (
        summary_path.is_file()
        and summary_path.stat().st_size > 0
        and eyecheck_path.is_file()
        and eyecheck_path.stat().st_size > 0
    )
    return 0 if (passed and artifacts_ok) else 1


def run_holdout() -> int:
    holdout_dir = Path(os.environ.get("RSI_HOLDOUT_DIR", "/tmp/rsi-rill-holdout"))
    invariants_ok = True

    try:
        cfg = json.loads(ARCH_CFG_PATH.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        cfg = {}
        invariants_ok = False

    if not holdout_dir.is_dir() or not RILLC_V2.is_file() or not os.access(RILLC_V2, os.X_OK):
        invariants_ok = False

    ratios_c_o0: list[float] = []

    if invariants_ok:
        with tempfile.TemporaryDirectory(dir="/tmp", prefix="rill_holdout_") as td:
            tmp_dir = Path(td)
            for task in HOLDOUT_TASKS:
                rill_src = holdout_dir / f"{task}.rill"
                c_src = holdout_dir / f"{task}.c"
                if not rill_src.is_file() or not c_src.is_file():
                    invariants_ok = False
                    break

                rill_bin = tmp_dir / f"{task}_rill"
                c_o0_bin = tmp_dir / f"{task}_c_o0"
                c_o2_bin = tmp_dir / f"{task}_c_o2"

                ok_r, _ = _compile_rill_and_verify(rill_src, rill_bin, cfg, tmp_dir)
                ok_c0, _ = _compile_native("gcc", "-O0", c_src, c_o0_bin, tmp_dir)
                ok_c2, _ = _compile_native("gcc", "-O2", c_src, c_o2_bin, tmp_dir)
                if not (ok_r and ok_c0 and ok_c2):
                    invariants_ok = False
                    break

                res_r = _time_runner([str(rill_bin)], tmp_dir, NATIVE_TIMEOUT_S)
                res_c0 = _time_runner([str(c_o0_bin)], tmp_dir, NATIVE_TIMEOUT_S)
                res_c2 = _time_runner([str(c_o2_bin)], tmp_dir, NATIVE_TIMEOUT_S)

                oracle = res_c2.get("stdout")
                if (
                    not (res_r.get("ok") and res_c0.get("ok") and res_c2.get("ok"))
                    or not isinstance(oracle, str)
                    or not INT_LINE_RE.match(oracle)
                    or res_r.get("stdout") != oracle
                    or res_c0.get("stdout") != oracle
                ):
                    invariants_ok = False
                    break

                rill_ms = max(float(res_r["median_ms"]), 0.001)
                c_o0_ms = max(float(res_c0["median_ms"]), 0.001)
                ratios_c_o0.append(c_o0_ms / rill_ms)

    primary_score = round(_geomean(ratios_c_o0), 4) if (invariants_ok and len(ratios_c_o0) == len(HOLDOUT_TASKS)) else 0.0
    passed = invariants_ok and primary_score > 0.0
    payload = {
        "passed": passed,
        "primary_score": primary_score,
        "invariants_ok": invariants_ok,
    }
    print(json.dumps(payload))
    return 0 if passed else 1


def main() -> int:
    parser = argparse.ArgumentParser(description="Frozen Stage 3 Speed Showdown eval harness for Rill")
    grp = parser.add_mutually_exclusive_group(required=True)
    grp.add_argument("--gate0", action="store_true", help="Run Gate 0 architecture + compiler audit")
    grp.add_argument("--gate1", action="store_true", help="Run Stage 2 self-hosting regression gate")
    grp.add_argument("--dev", action="store_true", help="Run 6-task multi-language speed benchmark suite")
    grp.add_argument("--holdout", action="store_true", help="Run unseen holdout benchmark suite")
    args = parser.parse_args()

    if args.gate0:
        return run_gate0()
    if args.gate1:
        return run_gate1()
    if args.dev:
        return run_dev()
    return run_holdout()


if __name__ == "__main__":
    raise SystemExit(main())
