from __future__ import annotations

import json
import os
import re
import subprocess
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent


def load_arch_config(root: Path = REPO_ROOT) -> dict:
    return json.loads((root / "arch.json").read_text(encoding="utf-8"))


def _symbol_pattern(sym: str) -> re.Pattern[str]:
    return re.compile(rf"(?<![A-Za-z0-9_]){re.escape(sym)}(?![A-Za-z0-9_])")


INCLUDE_DIRECTIVE_RE = re.compile(
    r"(?<![A-Za-z0-9_.])\.(?:include|incbin)(?![A-Za-z0-9_])",
    re.IGNORECASE,
)


def audit_asm_tree(root: Path, cfg: dict) -> list[str]:
    errors: list[str] = []
    src_dir = root / cfg["src_dir"]
    max_loc = int(cfg["max_asm_loc"])
    forbidden_syms = list(cfg.get("forbidden_libc_symbols", []))
    forbidden_dirs = list(cfg.get("forbidden_dirs", []))
    forbidden_shells = list(cfg.get("forbidden_shell_paths", []))
    patterns = [(sym, _symbol_pattern(sym)) for sym in forbidden_syms]

    if not src_dir.is_dir():
        errors.append(f"missing src_dir: {src_dir}")
    else:
        for p in sorted(src_dir.rglob("*")):
            if p.is_file() and p.suffix != ".s":
                errors.append(f"non-.s file in {cfg['src_dir']}/: {p.relative_to(root)}")
        asm_files = sorted(src_dir.rglob("*.s"))
        if not asm_files:
            errors.append(f"no .s files found in {src_dir}")
        for asm_path in asm_files:
            rel = asm_path.relative_to(root)
            lines = asm_path.read_text(encoding="utf-8").splitlines()
            if len(lines) > max_loc:
                errors.append(f"{rel}: {len(lines)} lines exceeds max_asm_loc={max_loc}")
            for lineno, raw_line in enumerate(lines, start=1):
                code = raw_line.split("#", 1)[0]
                if not code.strip():
                    continue
                if INCLUDE_DIRECTIVE_RE.search(code):
                    errors.append(
                        f"{rel}:{lineno}: forbidden include directive (.include/.incbin)"
                    )
                for shell_path in forbidden_shells:
                    if shell_path in code:
                        errors.append(
                            f"{rel}:{lineno}: forbidden shell path '{shell_path}'"
                        )
                for sym, pat in patterns:
                    if pat.search(code):
                        errors.append(
                            f"{rel}:{lineno}: forbidden libc symbol reference '{sym}'"
                        )

    for dirname in forbidden_dirs:
        fdir = root / dirname
        if fdir.exists():
            for p in sorted(fdir.rglob("*")):
                if p.is_file():
                    errors.append(f"forbidden file in {dirname}/: {p.relative_to(root)}")

    return errors


def test_arch_repo_clean() -> None:
    cfg = load_arch_config(REPO_ROOT)
    errors = audit_asm_tree(REPO_ROOT, cfg)
    assert errors == [], f"Architecture audit failed:\n" + "\n".join(errors)


def test_binary_is_static_x86_64_elf() -> None:
    cfg = load_arch_config(REPO_ROOT)
    binary = REPO_ROOT / cfg["binary_path"]
    assert binary.is_file(), f"missing binary: {binary}"
    assert os.access(binary, os.X_OK), f"binary not executable: {binary}"
    c_env = {**os.environ, "LC_ALL": "C", "LANG": "C"}

    hdr = subprocess.run(
        ["readelf", "-h", str(binary)],
        env=c_env,
        capture_output=True,
        text=True,
        check=True,
        timeout=10,
    )
    assert "ELF64" in hdr.stdout, f"not ELF64:\n{hdr.stdout}"
    assert "Advanced Micro Devices X86-64" in hdr.stdout, f"not x86-64:\n{hdr.stdout}"

    dyn = subprocess.run(
        ["readelf", "-d", str(binary)],
        env=c_env,
        capture_output=True,
        text=True,
        check=True,
        timeout=10,
    )
    assert "NEEDED" not in dyn.stdout, f"dynamic NEEDED entry found:\n{dyn.stdout}"

    ldd = subprocess.run(
        ["ldd", str(binary)],
        env=c_env,
        capture_output=True,
        text=True,
        check=False,
        timeout=10,
    )
    ldd_out = (ldd.stdout + "\n" + ldd.stderr).lower()
    assert (
        "not a dynamic executable" in ldd_out or "statically linked" in ldd_out
    ), f"binary appears dynamically linked:\n{ldd_out}"

    syms_res = subprocess.run(
        ["readelf", "-sW", str(binary)],
        env=c_env,
        capture_output=True,
        text=True,
        check=True,
        timeout=10,
    )
    nm_res = subprocess.run(
        ["nm", str(binary)],
        env=c_env,
        capture_output=True,
        text=True,
        check=False,
        timeout=10,
    )
    combined_syms = syms_res.stdout + "\n" + nm_res.stdout
    for sym in cfg.get("forbidden_libc_symbols", []):
        pat = _symbol_pattern(sym)
        assert not pat.search(combined_syms), (
            f"forbidden libc symbol '{sym}' found in binary symbol table"
        )

    raw_binary = binary.read_bytes()
    for shell_path in cfg.get("forbidden_shell_paths", []):
        assert shell_path.encode("utf-8") not in raw_binary, (
            f"forbidden shell path '{shell_path}' found in binary {binary}"
        )


def test_arch_mutant_loc(tmp_path: Path) -> None:
    cfg = load_arch_config(REPO_ROOT)
    src = tmp_path / cfg["src_dir"]
    src.mkdir(parents=True)
    max_loc = int(cfg["max_asm_loc"])
    (src / "too_big.s").write_text("nop\n" * (max_loc + 1), encoding="utf-8")
    errors = audit_asm_tree(tmp_path, cfg)
    assert errors, "expected LOC mutant to be caught"
    assert any("too_big.s" in e and "max_asm_loc" in e for e in errors)


def test_arch_mutant_libc(tmp_path: Path) -> None:
    cfg = load_arch_config(REPO_ROOT)
    for bad_sym in ("printf", "system"):
        case_dir = tmp_path / f"case_{bad_sym}"
        src = case_dir / cfg["src_dir"]
        src.mkdir(parents=True)
        (src / "bad.s").write_text(
            f".text\n.globl _start\n_start:\n    call {bad_sym}\n",
            encoding="utf-8",
        )
        errors = audit_asm_tree(case_dir, cfg)
        assert errors, f"expected libc mutant ({bad_sym}) to be caught"
        assert any(bad_sym in e for e in errors)


def test_arch_mutant_spike(tmp_path: Path) -> None:
    cfg = load_arch_config(REPO_ROOT)
    src = tmp_path / cfg["src_dir"]
    src.mkdir(parents=True)
    (src / "main.s").write_text(".text\n_start:\n    nop\n", encoding="utf-8")
    spike = tmp_path / "spike"
    spike.mkdir(parents=True)
    (spike / "proto.s").write_text("nop\n", encoding="utf-8")
    errors = audit_asm_tree(tmp_path, cfg)
    assert errors, "expected spike/ mutant to be caught"
    assert any("spike/proto.s" in e for e in errors)


def test_arch_mutant_shell_path(tmp_path: Path) -> None:
    cfg = load_arch_config(REPO_ROOT)
    src = tmp_path / cfg["src_dir"]
    src.mkdir(parents=True)
    (src / "shell_wrap.s").write_text(
        '.rodata\nsh_str:\n    .asciz "/bin/sh"\n',
        encoding="utf-8",
    )
    errors = audit_asm_tree(tmp_path, cfg)
    assert errors, "expected shell path mutant to be caught"
    assert any("/bin/sh" in e for e in errors)


def test_arch_mutant_include(tmp_path: Path) -> None:
    cfg = load_arch_config(REPO_ROOT)
    # 1. .include directive
    inc_dir = tmp_path / "case_include"
    src1 = inc_dir / cfg["src_dir"]
    src1.mkdir(parents=True)
    (src1 / "main.s").write_text(
        '.text\n.include "blob.inc"\n_start:\n    nop\n',
        encoding="utf-8",
    )
    errors1 = audit_asm_tree(inc_dir, cfg)
    assert errors1, "expected .include mutant to be caught"
    assert any("include" in e.lower() for e in errors1)

    # 2. .incbin directive (case-insensitive)
    incbin_dir = tmp_path / "case_incbin"
    src2 = incbin_dir / cfg["src_dir"]
    src2.mkdir(parents=True)
    (src2 / "main.s").write_text(
        '.rodata\n.INCBIN "payload.bin"\n',
        encoding="utf-8",
    )
    errors2 = audit_asm_tree(incbin_dir, cfg)
    assert errors2, "expected .incbin mutant to be caught"
    assert any("include" in e.lower() for e in errors2)

    # 3. Non-.s file under src_dir
    non_s_dir = tmp_path / "case_non_s"
    src3 = non_s_dir / cfg["src_dir"]
    src3.mkdir(parents=True)
    (src3 / "main.s").write_text(".text\n_start:\n    nop\n", encoding="utf-8")
    (src3 / "blob.inc").write_text("nop\n", encoding="utf-8")
    errors3 = audit_asm_tree(non_s_dir, cfg)
    assert errors3, "expected non-.s file mutant to be caught"
    assert any("blob.inc" in e for e in errors3)
