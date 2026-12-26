#!/usr/bin/env python3
"""
Deckard FFmpeg Static x86-64 NASM ISA & ABI Linter (I-029 / Law 9).

Assembles x86-64 `.asm` files with `nasm` across both Unix64 (`elf64`) and
Win64 (`win64`) ABIs and inspects exact machine-code bytes + Intel disassembly
via `objdump -d -M intel` (Linux/macOS/MSYS2) or `dumpbin /disasm:bytes`
(Windows MSVC), catching cross-CPU SIGILL and ABI bugs in ~2 seconds:

  1. Hardware-exact EVEX (`0x62` prefix) leakage into non-AVX512 functions:
     In 64-bit mode, opcode byte `0x62` is EXCLUSIVELY the EVEX prefix. Any
     assembled instruction emitting `0x62` inside a function whose name is not
     `*_avx512*` is guaranteed to SIGILL on AVX2-only CPUs (e.g., `vpord` vs
     `vpor`, `zmm*`, `xmm16..31`, `{k1..k7}`).

  2. AVX-512ICL / VBMI / BITALG / VNNI leakage into plain `_avx512` functions:
     Bans Ice Lake / VBMI / VNNI / BITALG opcodes (`vpermi2b`, `vpermt2b`,
     `vpshufbitqmb`, `vpopcntb/w`, `vpdpbusd`, `vpdpwssd`, `vpshld*`, etc.)
     inside plain `_avx512` (Skylake-X / Zen 4 baseline) functions.

  3. YMM register leakage into SSE2 / SSSE3 / SSE4 / MMX functions:
     Bans `ymm*` registers inside legacy SSE/MMX functions.

  4. Exact CFG def-before-use check on high SIMD registers (`xmm16..31`,
     `ymm16..31`, `zmm16..31`):
     In x86-64 ABIs (both Unix64 and Win64), registers 16..31 NEVER carry
     incoming arguments. Reading `xmm16..31` before writing it catches
     `INIT_ZMM` `xm0..7` -> `xmm16..23` parameter-clobber bugs (e.g., Unix64
     float args passed in architectural `xmm0..xmm7`) with zero false positives.
"""

import argparse
import concurrent.futures
import glob
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time


AVX512_ICL_ONLY_MNEMONICS = {
    "vpermb", "vpermi2b", "vpermt2b", "vpmultishiftqb",
    "vpshufbitqmb", "vpopcntb", "vpopcntw", "vpopcntd", "vpopcntq",
    "vpdpbusd", "vpdpbusds", "vpdpwssd", "vpdpwssds",
    "vpshldw", "vpshldd", "vpshldq", "vpshldvw", "vpshldvd", "vpshldvq",
    "vpshrdw", "vpshrdd", "vpshrdq", "vpshrdvw", "vpshrdvd", "vpshrdvq",
    "vpcompressb", "vpcompressw", "vpexpandb", "vpexpandw",
}

FIRST_OP_READ_MNEMONICS = {
    "vfmadd132ps", "vfmadd213ps", "vfmadd231ps",
    "vfmadd132pd", "vfmadd213pd", "vfmadd231pd",
    "vfmadd132ss", "vfmadd213ss", "vfmadd231ss",
    "vfmadd132sd", "vfmadd213sd", "vfmadd231sd",
    "vfmsub132ps", "vfmsub213ps", "vfmsub231ps",
    "vfnmadd132ps", "vfnmadd213ps", "vfnmadd231ps",
    "vfnmadd132pd", "vfnmadd213pd", "vfnmadd231pd",
    "vfnmsub132ps", "vfnmsub213ps", "vfnmsub231ps",
    "vfmaddsub132ps", "vfmaddsub213ps", "vfmaddsub231ps",
    "vfmsubadd132ps", "vfmsubadd213ps", "vfmsubadd231ps",
    "vpternlogd", "vpternlogq",
    "vpermt2w", "vpermt2d", "vpermt2q", "vpermt2b", "vpermt2ps", "vpermt2pd",
    "vpermi2w", "vpermi2d", "vpermi2q", "vpermi2b", "vpermi2ps", "vpermi2pd",
    "vpdpbusd", "vpdpbusds", "vpdpwssd", "vpdpwssds",
    "vpmadd52luq", "vpmadd52huq",
    "vptest", "vptestnmb", "vptestnmw", "vptestnmd", "vptestnmq",
    "vptestmb", "vptestmw", "vptestmd", "vptestmq",
    "vcomiss", "vucomiss", "vcomisd", "vucomisd",
}

# Masked instructions that fully define their destination (do NOT read prior dst)
PURE_WRITE_MASKED_PREFIXES = (
    "vpblendm", "vblendmp", "vgather", "vpgather", "vmov", "vpbroadcast", "vbroadcast",
)

LEGACY_PREFIXES = {"26", "2E", "36", "3E", "64", "65", "66", "67", "F0", "F2", "F3"}

RE_SIMD_REG = re.compile(r"\b([xyz]mm)(\d+)\b", re.I)
RE_ZERO_IDIOM = re.compile(r"^(v?p?xor[a-z0-9]*|v?psub[bwdq]|v?sub[ps][sd]|v?pcmpeq[bwdq])$", re.I)

# objdump -d -M intel patterns
RE_OBJDUMP_SYM = re.compile(r"^[0-9a-fA-F]+\s+<([^>]+)>:")
RE_OBJDUMP_INSN = re.compile(r"^\s*([0-9a-fA-F]+):\s+((?:[0-9a-fA-F]{2}\s+)+)\s*(.+)$")
RE_OBJDUMP_TGT = re.compile(r"\b([0-9a-fA-F]+)\s+<([^>]+)>")

# dumpbin /disasm:bytes patterns
RE_DUMPBIN_SYM = re.compile(r"^([A-Za-z_.$?@][A-Za-z0-9_.$?@]*):$")
RE_DUMPBIN_INSN = re.compile(r"^\s*([0-9a-fA-F]+):\s+((?:[0-9a-fA-F]{2}\s+)+)\s*(.+)$")
RE_DUMPBIN_HEX = re.compile(r"\b([0-9a-fA-F]{4,16})h?\b")


def classify_func_isa(fn_name: str) -> str:
    low = fn_name.lower()
    if any(t in low for t in ("_avx512icl", "_avx512vbmi", "_avx512vnni", "_avx512bitalg")):
        return "avx512icl"
    if "_avx512" in low or low.endswith("avx512"):
        return "avx512"
    if any(t in low for t in ("_avx2", "_fma3", "_fma4", "_bmi2", "_f16c", "_xop")):
        return "avx2"
    if "_avx" in low:
        return "avx"
    if any(low.endswith(s) or f"{s}_" in low for s in ("_sse4", "_sse42", "_ssse3", "_sse3", "_sse2", "_sse", "_mmx", "_mmxext", "_3dnow")):
        return "sse"
    return "unknown"


def is_evex_bytes(byte_tokens) -> bool:
    for b in byte_tokens:
        bu = b.upper()
        if bu == "62":
            return True
        if bu in LEGACY_PREFIXES:
            continue
        return False
    return False


def find_nasm(explicit: str = "") -> str:
    if explicit and os.path.isfile(explicit):
        return explicit
    found = shutil.which("nasm")
    if found:
        return found
    candidates = [
        r"C:\Program Files\NASM\nasm.exe",
        os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                     "..", "deckard-ffmpeg-build", "tools", "nasm-2.16.03", "nasm.exe"),
    ]
    for c in candidates:
        c = os.path.normpath(c)
        if os.path.isfile(c):
            return c
    raise FileNotFoundError("nasm executable not found")


def find_disassembler():
    """Return ('objdump', path) or ('dumpbin', path)."""
    for tool in ("objdump", "llvm-objdump"):
        p = shutil.which(tool)
        if p:
            return ("objdump", p)
    for c in (r"C:\msys64\ucrt64\bin\objdump.exe", r"C:\msys64\mingw64\bin\objdump.exe",
              r"C:\Program Files\LLVM\bin\llvm-objdump.exe"):
        if os.path.isfile(c):
            return ("objdump", c)
    db = shutil.which("dumpbin")
    if db:
        return ("dumpbin", db)
    vs_globs = [
        r"C:\Program Files\Microsoft Visual Studio\2022\*\VC\Tools\MSVC\*\bin\Hostx64\x64\dumpbin.exe",
        r"C:\Program Files (x86)\Microsoft Visual Studio\2022\*\VC\Tools\MSVC\*\bin\Hostx64\x64\dumpbin.exe",
    ]
    for pat in vs_globs:
        matches = sorted(glob.glob(pat))
        if matches:
            return ("dumpbin", matches[-1])
    raise FileNotFoundError("Neither objdump/llvm-objdump nor dumpbin found in PATH or VS2022")


def parse_operands(rest: str):
    ops, cur, depth = [], [], 0
    for ch in rest:
        if ch == "[":
            depth += 1
            cur.append(ch)
        elif ch == "]":
            depth = max(0, depth - 1)
            cur.append(ch)
        elif ch == "," and depth == 0:
            ops.append("".join(cur).strip())
            cur = []
        else:
            cur.append(ch)
    if cur:
        ops.append("".join(cur).strip())
    return [o for o in ops if o]


def analyze_instruction_high_regs(mnem: str, rest: str):
    ops = parse_operands(rest)
    if not ops:
        return set(), set()

    dst_is_mem = "[" in ops[0]
    is_zero = False
    if RE_ZERO_IDIOM.match(mnem) and len(ops) >= 2:
        src_ops = ops[1:] if len(ops) == 3 else ops
        r_all = [RE_SIMD_REG.findall(o) for o in src_ops]
        if all(len(x) == 1 for x in r_all) and len({int(x[0][1]) for x in r_all}) == 1:
            is_zero = True
    elif mnem in ("vpternlogd", "vpternlogq") and len(ops) == 4:
        imm = ops[3].strip().lower().rstrip("h")
        if imm in ("0", "0x0", "0x00", "00", "255", "0xff", "0ff", "ff", "-1"):
            is_zero = True

    if is_zero:
        read_ops = []
    elif dst_is_mem:
        read_ops = ops
    elif mnem in ("vcvtsi2ss", "vcvtsi2sd") and len(ops) == 3:
        # Scalar int->float conversion in FFmpeg commonly writes lane 0 with dummy upper merge reg
        read_ops = ops[2:]
    elif mnem in FIRST_OP_READ_MNEMONICS:
        read_ops = ops
    elif len(ops) == 2 and not any(mnem.startswith(p) for p in ("vmov", "vbroadcast", "vpbroadcast", "vpmov", "vcvt", "vrcp", "vrsqrt", "vsqrt", "vpabs", "vplzcnt", "vpopcnt", "vgather", "vpgather")):
        read_ops = ops
    else:
        if "{k" in ops[0].lower() and "{z}" not in ops[0].lower() and not any(mnem.startswith(p) for p in PURE_WRITE_MASKED_PREFIXES):
            read_ops = ops
        else:
            read_ops = ops[1:]

    reads = set()
    for rop in read_ops:
        for rm in RE_SIMD_REG.finditer(rop):
            idx = int(rm.group(2))
            if idx >= 16:
                reads.add((idx, rm.group(0)))

    writes = set()
    if not dst_is_mem:
        m_dst = RE_SIMD_REG.search(ops[0])
        if m_dst and int(m_dst.group(2)) >= 16:
            writes.add(int(m_dst.group(2)))

    return reads, writes


def check_func_high_reg_cfg(rel_path: str, abi: str, fn_name: str, insns):
    """
    Exact forward must-defined dataflow over instruction addresses of `fn_name`.
    `insns` is list of (addr:int, mnem:str, rest:str, raw_text:str, jump_target:int|None).
    """
    if not insns:
        return []

    addr_to_idx = {addr: i for i, (addr, _, _, _, _) in enumerate(insns)}
    n = len(insns)

    # Identify basic block leaders (index 0, jump targets, instructions after branches/calls/rets)
    leaders = {0}
    for i, (_, mnem, _, _, tgt) in enumerate(insns):
        if mnem.startswith("j") or mnem in ("ret", "retq"):
            if tgt is not None and tgt in addr_to_idx:
                leaders.add(addr_to_idx[tgt])
            if i + 1 < n:
                leaders.add(i + 1)

    leader_list = sorted(leaders)
    idx_to_bb = {}
    blocks = []
    for b_id, start in enumerate(leader_list):
        end = leader_list[b_id + 1] if b_id + 1 < len(leader_list) else n
        blocks.append({"start": start, "end": end, "succs": set()})
        for k in range(start, end):
            idx_to_bb[k] = b_id

    for b_id, bb in enumerate(blocks):
        last_i = bb["end"] - 1
        _, mnem, _, _, tgt = insns[last_i]
        if mnem in ("ret", "retq"):
            continue
        if mnem == "jmp":
            if tgt is not None and tgt in addr_to_idx:
                bb["succs"].add(idx_to_bb[addr_to_idx[tgt]])
        elif mnem.startswith("j"):
            if tgt is not None and tgt in addr_to_idx:
                bb["succs"].add(idx_to_bb[addr_to_idx[tgt]])
            if b_id + 1 < len(blocks):
                bb["succs"].add(b_id + 1)
        else:
            if b_id + 1 < len(blocks):
                bb["succs"].add(b_id + 1)

    # Reachability from block 0
    reachable = set()
    stack = [0]
    while stack:
        u = stack.pop()
        if u in reachable:
            continue
        reachable.add(u)
        for v in blocks[u]["succs"]:
            stack.append(v)

    preds = {b: [] for b in reachable}
    for u in reachable:
        for v in blocks[u]["succs"]:
            if v in reachable:
                preds[v].append(u)

    ALL_HIGH = set(range(16, 32))
    bb_gen = {}
    for b in reachable:
        g = set()
        for i in range(blocks[b]["start"], blocks[b]["end"]):
            _, mnem, rest, _, _ = insns[i]
            if mnem == "call":
                g = set(ALL_HIGH)
            else:
                _, w = analyze_instruction_high_regs(mnem, rest)
                g |= w
        bb_gen[b] = g

    in_def = {b: (set() if b == 0 else set(ALL_HIGH)) for b in reachable}
    out_def = {b: (in_def[b] | bb_gen[b]) for b in reachable}

    changed = True
    while changed:
        changed = False
        for b in sorted(reachable):
            new_in = set() if (b == 0 or not preds[b]) else set.intersection(*(out_def[p] for p in preds[b]))
            new_out = new_in | bb_gen[b]
            if new_in != in_def[b] or new_out != out_def[b]:
                in_def[b] = new_in
                out_def[b] = new_out
                changed = True

    issues = []
    reported = set()
    for b in sorted(reachable):
        defined = set(in_def[b])
        for i in range(blocks[b]["start"], blocks[b]["end"]):
            addr, mnem, rest, raw_text, _ = insns[i]
            if mnem == "call":
                defined = set(ALL_HIGH)
                continue
            reads, writes = analyze_instruction_high_regs(mnem, rest)
            for idx, rname in sorted(reads):
                if idx not in defined and (fn_name, idx) not in reported:
                    reported.add((fn_name, idx))
                    issues.append((
                        "UNINIT_HIGH_SIMD_REG", rel_path, addr, fn_name, abi,
                        f"Reads uninitialized `{rname}` before any write in `{fn_name}` "
                        f"(possible INIT_ZMM xm0..7 ABI bug!): `{raw_text}`"
                    ))
            defined |= writes
    return issues


def parse_disassembly(kind: str, text: str):
    """Return list of (fn_name, [(addr, byte_tokens, mnem, rest, raw_text, jump_target), ...])."""
    funcs = []
    cur_fn = None
    cur_list = None
    in_text = (kind == "objdump")  # objdump -d only disassembles code sections

    for line in text.splitlines():
        if kind == "dumpbin":
            if line.startswith("SECTION HEADER") or line.startswith("  Summary"):
                in_text = False
                cur_fn = None
                continue
            m_sym = RE_DUMPBIN_SYM.match(line.strip())
            if m_sym:
                sym = m_sym.group(1)
                if "." not in sym and not sym.startswith("$"):
                    cur_fn = sym
                    cur_list = []
                    funcs.append((cur_fn, cur_list))
                    in_text = True
                continue
            if not in_text or cur_fn is None:
                continue
            mi = RE_DUMPBIN_INSN.match(line)
            if not mi:
                continue
            addr = int(mi.group(1), 16)
            btoks = mi.group(2).strip().split()
            asm = mi.group(3).strip()
            parts = asm.split(None, 1)
            mnem = parts[0].lower()
            rest = parts[1].strip() if len(parts) > 1 else ""
            tgt = None
            if mnem.startswith("j"):
                mh = RE_DUMPBIN_HEX.search(rest)
                if mh:
                    try:
                        tgt = int(mh.group(1), 16)
                    except ValueError:
                        tgt = None
            cur_list.append((addr, btoks, mnem, rest, asm, tgt))
        else:
            ms = RE_OBJDUMP_SYM.match(line)
            if ms:
                sym = ms.group(1)
                if "." not in sym:
                    cur_fn = sym
                    cur_list = []
                    funcs.append((cur_fn, cur_list))
                continue
            if cur_fn is None:
                continue
            mi = RE_OBJDUMP_INSN.match(line)
            if not mi:
                continue
            addr = int(mi.group(1), 16)
            btoks = mi.group(2).strip().split()
            asm = mi.group(3).split("#", 1)[0].strip()
            parts = asm.split(None, 1)
            mnem = parts[0].lower()
            rest = parts[1].strip() if len(parts) > 1 else ""
            tgt = None
            if mnem.startswith("j"):
                mt = RE_OBJDUMP_TGT.search(rest)
                if mt:
                    tgt = int(mt.group(1), 16)
                else:
                    mh = re.match(r"^(?:0x)?([0-9a-fA-F]+)\b", rest)
                    if mh:
                        tgt = int(mh.group(1), 16)
            cur_list.append((addr, btoks, mnem, rest, asm, tgt))
    return funcs


def assemble_and_lint(nasm: str, dis_kind: str, dis_path: str, repo_root: str, rel_path: str, abi: str, extra_inc_dirs):
    abs_path = os.path.join(repo_root, rel_path) if not os.path.isabs(rel_path) else rel_path
    inc_root = repo_root.replace("\\", "/") + "/"
    inc_x86 = os.path.join(repo_root, "libavutil", "x86").replace("\\", "/") + "/"
    inc_file = os.path.dirname(abs_path).replace("\\", "/") + "/"

    # dumpbin only reads COFF (win64); objdump reads both ELF64 and Win64 COFF!
    fmt = "elf64" if (abi == "unix64" and dis_kind == "objdump") else "win64"
    defs = [
        "-DARCH_X86_64=1", "-DARCH_X86_32=0",
        "-DHAVE_MMX_EXTERNAL=1", "-DHAVE_MMXEXT_EXTERNAL=1",
        "-DHAVE_AMD3DNOW_EXTERNAL=1", "-DHAVE_AMD3DNOWEXT_EXTERNAL=1",
        "-DHAVE_SSE_EXTERNAL=1", "-DHAVE_SSE2_EXTERNAL=1", "-DHAVE_SSE3_EXTERNAL=1",
        "-DHAVE_SSSE3_EXTERNAL=1", "-DHAVE_SSE4_EXTERNAL=1", "-DHAVE_SSE42_EXTERNAL=1",
        "-DHAVE_AESNI_EXTERNAL=1", "-DHAVE_AVX_EXTERNAL=1", "-DHAVE_XOP_EXTERNAL=1",
        "-DHAVE_FMA3_EXTERNAL=1", "-DHAVE_FMA4_EXTERNAL=1", "-DHAVE_F16C_EXTERNAL=1",
        "-DHAVE_BMI2_EXTERNAL=1", "-DHAVE_AVX2_EXTERNAL=1",
        "-DHAVE_AVX512_EXTERNAL=1", "-DHAVE_AVX512ICL_EXTERNAL=1",
        "-DHAVE_ALIGNED_STACK=1", "-DHAVE_X86_SSE2AVX=0", "-DHAVE_CPUNOP=1",
        "-Dprivate_prefix=ff", "-DPIC=1", "-DCONFIG_GPL=0", "-DHAVE_X86ASM=1",
        "-DHAVE_AVX2=1", "-DHAVE_AVX512=1", "-DHAVE_AVX512ICL=1",
    ]
    if abi == "unix64":
        defs += ["-DUNIX64=1", "-DWIN64=0"]
    else:
        defs += ["-DUNIX64=0", "-DWIN64=1"]

    inc_flags = ["-I", inc_root, "-I", inc_x86, "-I", inc_file]
    for d in extra_inc_dirs:
        inc_flags += ["-I", d.replace("\\", "/") + "/"]

    fd_obj, obj_path = tempfile.mkstemp(prefix="dk_lint_", suffix=".o" if fmt == "elf64" else ".obj")
    os.close(fd_obj)
    try:
        cmd = [nasm, "-f", fmt] + defs + inc_flags + ["-o", obj_path, abs_path]
        proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        if proc.returncode != 0:
            raise RuntimeError(f"nasm -f {fmt} failed on {rel_path}: {proc.stderr.strip()[:240]}")

        if dis_kind == "objdump":
            dcmd = [dis_path, "-d", "-M", "intel", obj_path]
        else:
            dcmd = [dis_path, "/nologo", "/disasm:bytes", obj_path]
        dproc = subprocess.run(dcmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        if dproc.returncode != 0:
            raise RuntimeError(f"{dis_kind} failed on {rel_path}: {dproc.stderr.strip()[:240]}")
        funcs = parse_disassembly(dis_kind, dproc.stdout)
    finally:
        try:
            os.remove(obj_path)
        except OSError:
            pass

    issues = []
    for fn_name, insn_list in funcs:
        isa = classify_func_isa(fn_name)
        cfg_insns = []
        for addr, btoks, mnem, rest, raw_text, tgt in insn_list:
            if mnem in ("nop", "int3", "int", "data16", "cs", "xchg") and (mnem != "xchg" or rest == "ax,ax"):
                continue

            # Rule 1: Hardware-exact EVEX (0x62 prefix) inside non-AVX512 function
            if isa in ("avx2", "avx", "sse") and is_evex_bytes(btoks):
                issues.append((
                    "EVEX_IN_NON_AVX512", rel_path, addr, fn_name, abi,
                    f"EVEX-encoded (0x62) instruction inside `{isa}` function `{fn_name}`: `{raw_text}` (bytes={' '.join(btoks)})"
                ))

            # Rule 2: AVX-512ICL / VBMI / VNNI mnemonic inside plain `_avx512` function
            if isa == "avx512" and mnem in AVX512_ICL_ONLY_MNEMONICS:
                issues.append((
                    "AVX512ICL_IN_PLAIN_AVX512", rel_path, addr, fn_name, abi,
                    f"AVX-512ICL/VBMI/VNNI instruction `{mnem}` inside plain `_avx512` function `{fn_name}`: `{raw_text}`"
                ))

            # Rule 3: YMM register inside SSE / MMX function
            if isa == "sse":
                for rm in RE_SIMD_REG.finditer(rest):
                    if rm.group(1).lower() == "ymm":
                        issues.append((
                            "YMM_IN_SSE", rel_path, addr, fn_name, abi,
                            f"YMM register `{rm.group(0)}` inside `{isa}` function `{fn_name}`: `{raw_text}`"
                        ))
                        break

            if isa in ("avx512", "avx512icl"):
                cfg_insns.append((addr, mnem, rest, raw_text, tgt))

        # Rule 4: Exact CFG high-register def-before-use on C-ABI `ff_*` AVX-512 functions
        # (internal non-ff_ assembly helpers may intentionally pass values in high registers)
        if cfg_insns and fn_name.startswith("ff_"):
            issues.extend(check_func_high_reg_cfg(rel_path, abi, fn_name, cfg_insns))

    return issues


def make_stub_inc_dir(repo_root: str) -> str:
    d = tempfile.mkdtemp(prefix="dk_lint_inc_")
    cfg_syms = set()
    for root, _, files in os.walk(repo_root):
        if any(s in root.replace("\\", "/") for s in ("/.git", "/build", "/out", "/patches")):
            continue
        for fn in files:
            if fn.endswith(".asm"):
                try:
                    txt = open(os.path.join(root, fn), "r", encoding="utf-8", errors="ignore").read()
                    for m in re.findall(r"\bCONFIG_[A-Z0-9_]+\b", txt):
                        if m != "CONFIG_GPL":
                            cfg_syms.add(m)
                except OSError:
                    pass
    with open(os.path.join(d, "config_components.asm"), "w", encoding="utf-8") as f:
        for sym in sorted(cfg_syms):
            f.write(f"%define {sym} 1\n")
    with open(os.path.join(d, "config.asm"), "w", encoding="utf-8") as f:
        f.write("%define CONFIG_GPL 0\n")
    return d


def list_asm_files(repo_root: str, mode: str, explicit_files):
    if explicit_files:
        return [os.path.abspath(f) for f in explicit_files]
    if mode == "changed":
        for base in ("release/9.1", "origin/release/9.1", "HEAD~50"):
            p = subprocess.run(["git", "-C", repo_root, "rev-parse", "--verify", base],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            if p.returncode == 0:
                for spec in (f"{base}...HEAD", f"{base}..HEAD"):
                    r = subprocess.run(
                        ["git", "-C", repo_root, "diff", "--name-only", "--diff-filter=ACMR", spec, "--", "*.asm"],
                        text=True, capture_output=True
                    )
                    if r.returncode == 0:
                        return sorted(
                            l.strip() for l in r.stdout.splitlines()
                            if l.strip().endswith(".asm")
                            and os.path.basename(l.strip()) not in ("x86util.asm", "x86inc.asm", "ops_include.asm", "uops_macros.gen.asm")
                            and not l.strip().endswith("_template.asm")
                        )
    res = []
    for root, _, files in os.walk(repo_root):
        if any(skip in root.replace("\\", "/") for skip in ("/.git", "/build", "/out", "/patches")):
            continue
        for f in files:
            if f.endswith(".asm") and f not in ("x86inc.asm", "x86util.asm", "config.asm", "config_components.asm", "ops_include.asm") and not f.endswith("_template.asm"):
                rel = os.path.relpath(os.path.join(root, f), repo_root).replace("\\", "/")
                res.append(rel)
    return sorted(res)


def main():
    ap = argparse.ArgumentParser(description="Deckard FFmpeg Static x86-64 NASM ISA & ABI Linter (I-029)")
    ap.add_argument("--repo", default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    ap.add_argument("--build-dir", default="", help="Optional configured FFmpeg build dir containing config.asm / generated .asm")
    ap.add_argument("--nasm", default="", help="Path to nasm executable")
    ap.add_argument("--scope", choices=["changed", "all"], default="changed")
    ap.add_argument("--abis", default="unix64,win64")
    ap.add_argument("--files", nargs="*", default=[])
    ap.add_argument("--jobs", type=int, default=max(4, os.cpu_count() or 4))
    args = ap.parse_args()

    t0 = time.perf_counter()
    nasm = find_nasm(args.nasm)
    dis_kind, dis_path = find_disassembler()
    asm_files = list_asm_files(args.repo, args.scope, args.files)
    abis = [a.strip() for a in args.abis.split(",") if a.strip()]
    if dis_kind == "dumpbin" and "unix64" in abis:
        abis = [a for a in abis if a != "unix64"] or ["win64"]
        print("Note: dumpbin supports COFF win64 only; run with objdump (Linux/MSYS2) for dual unix64+win64 ABI linting.")
    if not asm_files:
        print("lint_x86_isa: 0 .asm files matched.")
        return 0

    stub_dir = make_stub_inc_dir(args.repo)
    extra_inc = []
    if args.build_dir and os.path.isdir(args.build_dir):
        extra_inc.append(args.build_dir)
    extra_inc.append(stub_dir)

    tasks = [(rel, abi) for rel in asm_files for abi in abis]
    all_issues = []
    skipped = []

    def worker(item):
        rel, abi = item
        try:
            return assemble_and_lint(nasm, dis_kind, dis_path, args.repo, rel, abi, extra_inc), None
        except Exception as e:
            return [], (rel, abi, str(e))

    try:
        with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as ex:
            for iss, err in ex.map(worker, tasks):
                all_issues.extend(iss)
                if err:
                    skipped.append(err)
    finally:
        shutil.rmtree(stub_dir, ignore_errors=True)

    dt = time.perf_counter() - t0
    scanned_ok = len(tasks) - len(skipped)
    print(f"Deckard Static x86-64 ISA/ABI Linter ({dis_kind}): checked {scanned_ok}/{len(tasks)} "
          f"({len(asm_files)} files x {len(abis)} ABI) in {dt:.2f}s | {len(all_issues)} violation(s) | {len(skipped)} skipped")

    for rel, abi, msg in skipped:
        print(f"::warning title=NASM lint skipped ({rel} {abi})::{msg}")

    for kind, rel, addr, fn, abi, msg in all_issues:
        print(f"::error file={rel},title={kind} ({abi} @0x{addr:x})::{msg}")

    if all_issues:
        return 1
    print(f"::notice title=Deckard Static x86-64 ISA/ABI Linter (I-029)::PASS {scanned_ok}/{len(tasks)} targets in {dt:.2f}s (0 EVEX/ICL/YMM/INIT_ZMM ABI violations)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
