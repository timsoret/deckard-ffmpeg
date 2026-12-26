#!/usr/bin/env python3
"""
Deckard FFmpeg 5-Run Rolling-Median CI Benchmark Auditor & Spike Quarantiner (I-029 / Law 9).

Fetches the last N completed CI runs from GitHub Actions (or reads local logs
via --from-dir), extracts all gated checkasm kernel speedups and real-footage
E2E speedups across Linux x86-64 (grouped by exact CPU silicon) and macOS
Apple Silicon M1 (Virtual), computes rolling medians, and quarantines any
single-run shared-VM jitter spike exceeding `(1 + spike_threshold) * median`
(default: +20%).

Outputs machine-readable JSON for README/website/Chief-of-Staff verification
so single-run cloud VM spikes can never leak into public benchmarks.
"""

import argparse
import datetime
import json
import os
import re
import statistics
import subprocess
import sys
import urllib.parse
import urllib.request


def norm_cpu(raw: str) -> str:
    s = re.sub(r"\(R\)|\(TM\)|\(r\)|\(tm\)", "", raw or "")
    s = re.sub(r"\s+CPU\s+@\s+.*$", "", s)
    s = re.sub(r"\s+\d+-Core Processor$", "", s)
    s = re.sub(r"\s+", " ", s).strip()
    if s.upper().startswith("INTEL XEON PLATINUM "):
        s = "Intel Xeon Platinum " + s.split()[-1].upper()
    elif s.upper().startswith("INTEL XEON "):
        s = "Intel Xeon " + " ".join(s.split()[2:])
    return s or "unknown"


class StripAuthRedirect(urllib.request.HTTPRedirectHandler):
    """GitHub Actions log download 302-redirects to Azure Blob Storage, which rejects Bearer auth."""
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        new_req = super().redirect_request(req, fp, code, msg, headers, newurl)
        if new_req and urllib.parse.urlparse(newurl).netloc != urllib.parse.urlparse(req.full_url).netloc:
            new_req.remove_header("Authorization")
        return new_req


def get_github_token() -> str:
    for env_key in ("GITHUB_TOKEN", "GH_TOKEN"):
        v = os.environ.get(env_key, "").strip()
        if v:
            return v
    try:
        p = subprocess.run(["git", "credential", "fill"],
                           input="protocol=https\nhost=github.com\n\n",
                           text=True, capture_output=True, check=True, timeout=10)
        for line in p.stdout.splitlines():
            if line.startswith("password="):
                return line.split("=", 1)[1].strip()
    except Exception:
        pass
    return ""


def make_opener(token: str):
    opener = urllib.request.build_opener(StripAuthRedirect)
    hdrs = {"Accept": "application/vnd.github+json", "User-Agent": "deckard-ci-median-audit/1.0"}
    if token:
        hdrs["Authorization"] = f"Bearer {token}"

    def gh_get(url: str) -> str:
        req = urllib.request.Request(url, headers=hdrs)
        with opener.open(req, timeout=45) as r:
            return r.read().decode("utf-8", errors="replace")

    return gh_get


RE_SUITE_HDR = re.compile(r"===\s+(?:Same-ISA AVX2-vs-AVX2|FFmpeg 9\.1 ARM64 Same-ISA NEON-vs-NEON|libdav1d (?:Same-ISA AVX2-vs-AVX2|ARM64 Same-ISA NEON-vs-NEON)):\s+([A-Za-z0-9_]+)")
RE_KERNEL_ROW = re.compile(r"^(?:\S+Z\s+)?([A-Za-z0-9_.]+(?:_avx2|_avx512|_fma3|_neon))\s+([0-9]+\.[0-9]+)\s+([0-9]+\.[0-9]+)\s+([0-9]+\.[0-9]+)x\b")
RE_CPU_LINUX = re.compile(r"=== Linux CI CPU:\s*(.+?)\s*===")
RE_CPU_MAC = re.compile(r"Deckard High-Water Gate \[ffmpeg-arm64\] \| Profile:\s*([^|]+)")

E2E_PATTERNS = [
    ("swscale_4k10_lanczos_1t",  re.compile(r"swscale 4K10->1080p BGRA \(Lanczos full, 1T\):\s*[0-9.]+ ms->[0-9.]+ ms \(([0-9.]+)x\)")),
    ("swscale_4k10_lanczos_mt",  re.compile(r"swscale 4K10->1080p BGRA \(Lanczos full, [34]T\):\s*[0-9.]+ ms->[0-9.]+ ms \(([0-9.]+)x\)")),
    ("swscale_4k10_bicubic_1t",  re.compile(r"swscale 4K10->1080p BGRA \(bicubic full, 1T\):\s*[0-9.]+ ms->[0-9.]+ ms \(([0-9.]+)x\)")),
    ("swscale_4k10_p010_1t",     re.compile(r"swscale 4K10->1080p P010LE \(bicubic, 1T\):\s*[0-9.]+ ms->[0-9.]+ ms \(([0-9.]+)x\)")),
    ("swscale_4k10_p010_mt",     re.compile(r"swscale 4K10->1080p P010LE \(bicubic, [34]T\):\s*[0-9.]+ ms->[0-9.]+ ms \(([0-9.]+)x\)")),
    ("swscale_4k10_nv12_1t",     re.compile(r"swscale 4K10->1080p NV12 \(bilinear, 1T\):\s*[0-9.]+ ms->[0-9.]+ ms \(([0-9.]+)x\)")),
    ("prores_422hq_4k_1t",       re.compile(r"4K ProRes 422 HQ 10b: Decode 1T[^)]*\): [0-9.]+ fps->[0-9.]+ fps \((?:([0-9.]+)x|\+([0-9.]+)%)\)")),
    ("prores_4444_4k_1t",        re.compile(r"4K ProRes 4444 12b: Decode 1T[^)]*\): [0-9.]+ fps->[0-9.]+ fps \((?:([0-9.]+)x|\+([0-9.]+)%)\)")),
    ("dnxhr_hqx_4k_1t",          re.compile(r"4K DNxHR HQX 10b: Decode 1T[^)]*\): [0-9.]+ fps->[0-9.]+ fps \((?:([0-9.]+)x|\+([0-9.]+)%)\)")),
    ("mkv_cueless_seek",         re.compile(r"Cue-less 4K60 HEVC MKV: av_seek_frame \(20s\): [0-9.]+ ms->[0-9.]+ ms \(([0-9.]+)x\)")),
    ("av1_4k_exact_seek_4t",     re.compile(r"4K60 AV1 10b HDR10: Exact Seek \(13\.7s, 4T\): [0-9.]+ ms->[0-9.]+ ms \(([0-9.]+)x\)")),
    ("av2_8b_1t",                re.compile(r"8b-bus:\s*stock=[0-9.]+ms vs deckard=[0-9.]+ms \(([0-9.]+)x\)")),
    ("av2_10b_422_1t",           re.compile(r"10b-422-tools:\s*stock=[0-9.]+ms (?:vs )?deckard=[0-9.]+ms \(([0-9.]+)x\)")),
    ("av2_10b_444_1t",           re.compile(r"10b-444-tools:\s*stock=[0-9.]+ms (?:vs )?deckard=[0-9.]+ms \(([0-9.]+)x\)")),
    ("gif_harvesters_1t_vs_wuffs", re.compile(r"harvesters\.gif:.*?Dk1T=[0-9.]+ms\(([0-9.]+)x W/")),
    ("gif_hibiscus_1t_vs_wuffs",   re.compile(r"hibiscus\.regular\.gif:.*?Dk1T=[0-9.]+ms\(([0-9.]+)x W/")),
    ("gif_1080p_mt_vs_wuffs",      re.compile(r"real_1080p_dither256\.gif:.*?(?:Dk[34]T|3T)=[0-9.]+ms\(([0-9.]+)x W")),
    ("hevc_4k_10b_1t_pct",       re.compile(r"4K HEVC 10-bit HDR10 1T \(Pure AVX2\): Upstream9\.1=[0-9.]+s \([0-9.]+ fps\) vs Deckard=[0-9.]+s \([0-9.]+ fps\) delta=([+-][0-9.]+)%")),
    ("hevc_4k_8b_1t_pct",        re.compile(r"4K HEVC 8-bit 1T \(Pure AVX2[^)]*\): Upstream9\.1=[0-9.]+s \([0-9.]+ fps\) vs Deckard=[0-9.]+s \([0-9.]+ fps\) delta=([+-][0-9.]+)%")),
    ("h264_4k_1t_pct",           re.compile(r"No-AVX2=[0-9.]+s \([0-9.]+ fps\) vs AVX2=[0-9.]+s \([0-9.]+ fps\) delta=([+-][0-9.]+)%")),
]


def parse_job_log(log_text: str, is_mac: bool):
    cpu = "Apple M1 (Virtual)" if is_mac else "unknown"
    if not is_mac:
        for line in log_text.splitlines():
            if "$CPU_MODEL" in line or "echo " in line:
                continue
            m = RE_CPU_LINUX.search(line)
            if m:
                cpu = norm_cpu(m.group(1))
                break
    else:
        m = RE_CPU_MAC.search(log_text)
        if m:
            cpu = m.group(1).split("(")[0].strip() or "Apple M1 (Virtual)"

    kernels = {}
    cur_suite = ""
    for line in log_text.splitlines():
        if "echo " in line or "print(" in line:
            continue
        ms = RE_SUITE_HDR.search(line)
        if ms:
            cur_suite = ms.group(1)
            continue
        mk = RE_KERNEL_ROW.match(line)
        if mk and cur_suite:
            kname = f"{cur_suite}:{mk.group(1)}"
            kernels[kname] = float(mk.group(4))

    e2e = {}
    for name, pat in E2E_PATTERNS:
        m = pat.search(log_text)
        if not m:
            continue
        if name.endswith("_pct"):
            e2e[name] = round(1.0 + float(m.group(1)) / 100.0, 4)
        else:
            if m.lastindex and m.lastindex >= 2 and m.group(1) is None and m.group(2) is not None:
                e2e[name] = round(1.0 + float(m.group(2)) / 100.0, 4)
            else:
                e2e[name] = float(m.group(1))

    return cpu, kernels, e2e


def summarize_bucket(samples_by_metric: dict, spike_thr: float):
    """
    samples_by_metric: { metric_key: [(run_number, run_id, value), ...] }
    Returns (medians_dict, quarantined_list)
    """
    medians = {}
    quarantined = []
    for key in sorted(samples_by_metric):
        pts = samples_by_metric[key]
        vals = [v for _, _, v in pts]
        med = statistics.median(vals)
        spikes = []
        clean_vals = []
        for rnum, rid, v in pts:
            if len(vals) >= 3 and med > 0 and v > med * (1.0 + spike_thr):
                ratio = round(v / med, 3)
                spikes.append({"run_number": rnum, "run_id": rid, "value": v, "spike_ratio": ratio})
                quarantined.append({
                    "metric": key,
                    "run_number": rnum,
                    "run_id": rid,
                    "value": v,
                    "rolling_median": round(med, 3),
                    "spike_ratio": ratio,
                })
            else:
                clean_vals.append(v)

        medians[key] = {
            "n": len(vals),
            "median": round(med, 3),
            "min": round(min(vals), 3),
            "max": round(max(vals), 3),
            "clean_max": round(max(clean_vals), 3) if clean_vals else round(med, 3),
            "spike_ratio": round(max(vals) / med, 3) if med > 0 else 1.0,
            "runs": [v for _, _, v in pts],
            "run_numbers": [rnum for rnum, _, _ in pts],
            "outliers_quarantined": len(spikes),
        }
    return medians, quarantined


def collect_from_github(repo: str, branch: str, window: int, max_scan: int, token: str):
    gh_get = make_opener(token)
    url = f"https://api.github.com/repos/{repo}/actions/runs?branch={urllib.parse.quote(branch)}&status=completed&per_page={max_scan}"
    runs = json.loads(gh_get(url)).get("workflow_runs", [])

    # Collect up to `window` passing macOS jobs and up to `window` passing Linux checkasm/E2E jobs
    mac_samples_k, mac_samples_e = {}, {}
    lin_k_by_cpu, lin_e_by_cpu = {}, {}
    mac_runs, lin_check_runs, lin_e2e_runs = [], [], []

    for r in runs:
        if len(mac_runs) >= window and len(lin_check_runs) >= window and len(lin_e2e_runs) >= window:
            break
        rid = r["id"]
        rnum = r["run_number"]
        sha = r["head_sha"][:10]
        jobs = json.loads(gh_get(f"https://api.github.com/repos/{repo}/actions/runs/{rid}/jobs")).get("jobs", [])
        for j in jobs:
            if j.get("conclusion") != "success":
                continue
            jname = j["name"]
            if jname.startswith("macOS") and len(mac_runs) < window:
                log = gh_get(f"https://api.github.com/repos/{repo}/actions/jobs/{j['id']}/logs")
                _, ks, es = parse_job_log(log, is_mac=True)
                for k, v in ks.items():
                    mac_samples_k.setdefault(k, []).append((rnum, rid, v))
                for k, v in es.items():
                    mac_samples_e.setdefault(k, []).append((rnum, rid, v))
                mac_runs.append({"run_number": rnum, "run_id": rid, "sha": sha})
            elif jname.startswith("Linux x86_64 (GCC") and len(lin_check_runs) < window:
                log = gh_get(f"https://api.github.com/repos/{repo}/actions/jobs/{j['id']}/logs")
                cpu, ks, es = parse_job_log(log, is_mac=False)
                for k, v in ks.items():
                    lin_k_by_cpu.setdefault(cpu, {}).setdefault(k, []).append((rnum, rid, v))
                for k, v in es.items():
                    lin_e_by_cpu.setdefault(cpu, {}).setdefault(k, []).append((rnum, rid, v))
                lin_check_runs.append({"run_number": rnum, "run_id": rid, "sha": sha, "cpu": cpu})
            elif jname.startswith("Linux x86_64 (Same-Compiler") and len(lin_e2e_runs) < window:
                log = gh_get(f"https://api.github.com/repos/{repo}/actions/jobs/{j['id']}/logs")
                cpu, _, es = parse_job_log(log, is_mac=False)
                bucket = cpu if cpu != "unknown" else "Linux_x86_64_E2E"
                for k, v in es.items():
                    lin_e_by_cpu.setdefault(bucket, {}).setdefault(k, []).append((rnum, rid, v))
                lin_e2e_runs.append({"run_number": rnum, "run_id": rid, "sha": sha, "cpu": bucket})

    return {
        "mac_runs": mac_runs,
        "lin_check_runs": lin_check_runs,
        "lin_e2e_runs": lin_e2e_runs,
        "mac_k": mac_samples_k,
        "mac_e": mac_samples_e,
        "lin_k_by_cpu": lin_k_by_cpu,
        "lin_e_by_cpu": lin_e_by_cpu,
    }


def main():
    ap = argparse.ArgumentParser(description="Deckard 5-Run Rolling-Median CI JSON Auditor & Spike Quarantiner")
    ap.add_argument("--repo", default="timsoret/deckard-ffmpeg")
    ap.add_argument("--branch", default="deckard/9.1")
    ap.add_argument("--window", type=int, default=5, help="Rolling window of passing runs per platform (default: 5)")
    ap.add_argument("--max-scan", type=int, default=20, help="Max completed runs to scan from GitHub API")
    ap.add_argument("--spike-threshold", type=float, default=0.20,
                    help="Quarantine single-run spikes > (1 + threshold) * rolling_median (default: 0.20)")
    ap.add_argument("--output", "-o", default="", help="Write JSON report to path (default: stdout summary)")
    ap.add_argument("--markdown", default="", help="Optional Markdown audit summary output path")
    args = ap.parse_args()

    token = get_github_token()
    raw = collect_from_github(args.repo, args.branch, args.window, args.max_scan, token)

    all_quarantined = []
    mac_k_med, q = summarize_bucket(raw["mac_k"], args.spike_threshold)
    for x in q:
        x["platform"] = "macos_arm64"
    all_quarantined.extend(q)

    mac_e_med, q = summarize_bucket(raw["mac_e"], args.spike_threshold)
    for x in q:
        x["platform"] = "macos_arm64_e2e"
    all_quarantined.extend(q)

    lin_platforms = {}
    for cpu in sorted(set(raw["lin_k_by_cpu"]) | set(raw["lin_e_by_cpu"])):
        km, qk = summarize_bucket(raw["lin_k_by_cpu"].get(cpu, {}), args.spike_threshold)
        em, qe = summarize_bucket(raw["lin_e_by_cpu"].get(cpu, {}), args.spike_threshold)
        for x in qk + qe:
            x["platform"] = f"linux_x86_64:{cpu}"
        all_quarantined.extend(qk + qe)
        lin_platforms[cpu] = {"kernels": km, "e2e": em}

    all_quarantined.sort(key=lambda x: x["spike_ratio"], reverse=True)

    report = {
        "schema_version": 1,
        "generated_utc": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "repo": args.repo,
        "branch": args.branch,
        "window_size": args.window,
        "spike_threshold": args.spike_threshold,
        "runs": {
            "macos_arm64": raw["mac_runs"],
            "linux_x86_64_checkasm": raw["lin_check_runs"],
            "linux_x86_64_e2e": raw["lin_e2e_runs"],
        },
        "platforms": {
            "macos_arm64": {
                "cpu": "Apple M1 (Virtual)",
                "kernels": mac_k_med,
                "e2e": mac_e_med,
            },
            "linux_x86_64": lin_platforms,
        },
        "quarantined_spikes": all_quarantined,
        "summary": {
            "macos_kernels_tracked": len(mac_k_med),
            "macos_e2e_tracked": len(mac_e_med),
            "linux_cpus_observed": sorted(lin_platforms.keys()),
            "total_spikes_quarantined": len(all_quarantined),
        },
    }

    if args.output:
        os.makedirs(os.path.dirname(os.path.abspath(args.output)), exist_ok=True)
        with open(args.output, "w", encoding="utf-8") as f:
            json.dump(report, f, separators=(",", ":"))
            f.write("\n")

    if args.markdown:
        lines = [
            f"# Deckard CI {args.window}-Run Rolling-Median Audit ({report['generated_utc']})",
            "",
            f"- **macOS Apple M1 runs:** " + ", ".join(f"#{r['run_number']} (`{r['sha']}`)" for r in raw["mac_runs"]),
            f"- **Linux x86-64 checkasm runs:** " + ", ".join(f"#{r['run_number']} ({r['cpu']})" for r in raw["lin_check_runs"]),
            f"- **Quarantined >{int(args.spike_threshold*100)}% VM spikes:** `{len(all_quarantined)}`",
            "",
            "## Apple M1 (Virtual) 5-Run E2E Medians",
            "| Metric | N | Median | Clean Max | Raw Max | Quarantined |",
            "|---|---:|---:|---:|---:|---:|",
        ]
        for k, d in sorted(mac_e_med.items()):
            lines.append(f"| `{k}` | {d['n']} | **{d['median']:.2f}x** | {d['clean_max']:.2f}x | {d['max']:.2f}x | {d['outliers_quarantined']} |")
        if all_quarantined:
            lines += ["", "## Top Quarantined Shared-VM Spikes (Excluded from Headlines)",
                      "| Platform | Metric | Run | Raw Spike | Rolling Median | Spike Ratio |",
                      "|---|---|---:|---:|---:|---:|"]
            for s in all_quarantined[:20]:
                lines.append(f"| `{s['platform']}` | `{s['metric']}` | #{s['run_number']} | `{s['value']:.2f}x` | **{s['rolling_median']:.2f}x** | `{s['spike_ratio']:.2f}x` |")
        with open(args.markdown, "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")

    print(f"CI Median Audit complete: macOS={len(mac_k_med)} kernels + {len(mac_e_med)} E2E ({len(raw['mac_runs'])} runs) | "
          f"Linux CPUs={sorted(lin_platforms.keys())} | quarantined_spikes={len(all_quarantined)}")
    for s in all_quarantined[:10]:
        print(f"  [QUARANTINED] {s['platform']} {s['metric']} Run #{s['run_number']}: {s['value']:.2f}x vs median {s['rolling_median']:.2f}x ({s['spike_ratio']:.2f}x)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
