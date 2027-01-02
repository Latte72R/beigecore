"""Directed guests for the Verilator core. Run from the repository root."""
import os
import pty
import re
import resource
import subprocess
import sys
import tempfile
import termios
import time
from pathlib import Path

from elftools.elf.elffile import ELFFile

out, rom, cc, objcopy, *filters = sys.argv[1:]
out = Path(out)
sim = out / "Vcore_top"
resource.setrlimit(resource.RLIMIT_CORE, (0, 0))


def build(case, **params):
    stem = out / str(case)
    binary = stem.with_suffix(".bin")
    image = stem.with_suffix(".hex")
    flags = [f"-D{k}={v}" for k, v in params.items()]
    subprocess.run([cc, "-nostdlib", "-march=rv64imac_zicsr", "-mabi=lp64",
                    "-Wl,-Ttext=0x80000000", f"-DCASE={case}", *flags,
                    "test/regression/guest.S", "-o", stem], check=True)
    subprocess.run([objcopy, "-O", "binary", stem, binary], check=True)
    with image.open("w") as f:
        subprocess.run([sys.executable, "test/bin2hex.py", "8", binary], stdout=f, check=True)
    return image


def terminal(cmd, env, log, keys):
    master, slave = pty.openpty()
    try:
        original = termios.tcgetattr(slave)
        with subprocess.Popen(cmd, stdin=slave, stdout=log, env=env, stderr=log) as proc:
            try:
                deadline = time.monotonic() + 10
                while termios.tcgetattr(slave)[3] & termios.ISIG:
                    assert proc.poll() is None and time.monotonic() < deadline
                    time.sleep(0.001)
                os.write(master, keys)
                start = time.monotonic()
                assert proc.wait(timeout=30) == 0
                if keys == b"\x01":
                    assert time.monotonic() - start >= 0.49
            finally:
                if proc.poll() is None:
                    proc.kill()
        assert termios.tcgetattr(slave) == original
    finally:
        os.close(master)
        os.close(slave)


def run(case, **params):
    image = build(case, **params)
    env = dict(os.environ, DBG_ADDR="0x80005000", UART_RX="AB" if case in (1, 12) else "")
    cmd = [sim, rom, image, "100000" if case == 45 else "20000"]
    logfile = image.with_suffix(".log")
    with logfile.open("wb") as log:
        if case == 45:
            terminal(cmd, env, log, b"\x03\x01\x01")
        else:
            subprocess.run(cmd, stdin=subprocess.DEVNULL, stdout=log, stderr=log,
                           env=env, timeout=30, check=True)
    log = logfile.read_text()
    if case == 45:
        assert re.findall(r"RX ([0-9a-f]{2})", log) == ["03", "01"]
        exit_log = image.with_suffix(".exit.log")
        with exit_log.open("wb") as f:
            terminal(cmd[:-1], env, f, b"\x01x")
        output = exit_log.read_text()
        assert "RX " not in output and "system poweroff" not in output
        timeout_log = image.with_suffix(".timeout.log")
        with timeout_log.open("wb") as f:
            terminal(cmd[:-1], env, f, b"\x01")
        with timeout_log.open() as f:
            assert [line.strip() for line in f if line.startswith("RX ")] == ["RX 01"]
    tx = bytes.fromhex("".join(re.findall(r"TX ([0-9a-f]{2})", log)))
    assert tx == {1: b"ABP", 45: b"03P"}.get(case, b"P") and "system poweroff" in log, tx
    return log


def check_trace(case, log, params):
    with (out / str(case)).open("rb") as f:
        symbols = ELFFile(f).get_section_by_name(".symtab")
        pc = {s.name: f"{s['st_value']:016x}" for s in symbols.iter_symbols()}
    events = [line.split() for line in log.splitlines() if line.startswith("K\t")]
    dispatch = {addr: (int(rvc), int(dst), int(mode)) for addr, rvc, dst, mode in
                re.findall(r"DISPATCH (\w+) (\d) +(\d+) +(\d)", log)}

    def cycles(kind, label):
        return [int(e[1]) for e in events if e[2] == kind and e[4] == pc[label]]

    def once(kind, label):
        times = cycles(kind, label)
        assert len(times) == 1, (kind, label, times)
        return times[0]

    def tag(label):
        return next(int(e[3]) for e in events if e[2] == "A" and e[4] == pc[label])

    def redirects(kind, label):
        return [int(e[1]) for e in events if e[2:5] == ["R", kind, pc[label]]]

    if "branch" in pc:
        assert redirects("CTRL", "branch")
    if case == 1:
        assert "RETRY" in log and log.count("BUS 0 0000000010000000") == 2
    elif case in (2, 30, 53, 55):
        assert len(cycles("W", "handler")) == 128 and not cycles("W", "fault")
    elif case in (3, 5, 18):
        assert log.count("BUS 1 0000000080004000") == (1 if case == 5 else 2)
        assert log.count("BUS 1 0000000000100000") == 1
        if case == 18:
            assert "RENAME " + pc["atomic"] not in log
    elif case == 7:
        assert "PENDING_JAL" in log
        assert once("C", "branch") > once("C", "branch_jal")
        assert not cycles("A", "next")
    elif case == 8:
        start = int(pc["wide"], 16)
        assert start % 8 == params["OFFSET"]
        for label, delta, compressed in [("wide", 0, 0), ("narrow", 4, 1), ("after", 6, 0)]:
            assert int(pc[label], 16) == start + delta and dispatch[pc[label]][0] == compressed
            once("W", label)
    elif case == 9:
        names = ["first", "second", "third"]
        assert [tag(n) for n in names] == [15, 0, 1]
        regs = [(pc[n], dispatch[pc[n]][1]) for n in names]
        returned = [(addr, int(reg)) for addr, reg in re.findall(r"RESTORE (\w+) +(\d+)", log)
                    if addr in dict(regs)]
        assert returned == regs[::-1] and len(set(dict(regs).values())) == 3
    elif case == 11:
        addr = f"{0x80005000 + params['OFFSET']:016x}"
        assert "EARLY " + addr in log and "RETRY" in log and "BUS 0 " + addr not in log
    elif case == 12:
        assert log.count("RETRY") >= 2 and log.count("BUS 0 0000000010000000") == 1
    elif case == 14:
        for addr in ("0000000080004000", "0000000000001000"):
            assert "EARLY " + addr in log and log.count("BUS 0 " + addr) == 1
    elif case == 15:
        assert (tag("store"), tag("load")) == (15, 0)
        assert once("C", "store") < once("C", "load")
    elif case == 16:
        assert "KILL_LOAD" in log and not cycles("C", "wrong") and not cycles("W", "wrong")
        trace = subprocess.check_output([sys.executable, "test/konata.py", out / "16.log"], text=True)
        for name in ("store", "load", "wrong"):
            ids = re.findall(rf"^L\t(\d+)\t0\t{pc[name]}:", trace, re.M)
            assert len(ids) == 1
            assert re.findall(rf"^R\t{ids[0]}\t\d+\t(\d+)", trace, re.M) == [str(int(name == "wrong"))]
            if name != "wrong":
                assert once("C", name) < once("W", name)
    elif case == 20:
        assert "PORT_WAIT" in log
        assert len(cycles("W", "loop")) == 32
    elif case == 21:
        assert once("C", "independent") < once("C", "producer") < once("C", "dependent")
        assert once("W", "producer") < once("W", "dependent") < once("W", "independent")
    elif case == 22:
        assert "BYPASS " + pc["consumer"] in log
    elif case == 23:
        assert once("C", "product") == once("C", "load") == once("C", "alu")
        assert once("W", "product") < once("W", "load") < once("W", "alu")
    elif case == 26:
        assert "KILL_DIV" in log and not cycles("C", "wrong") and not cycles("W", "wrong")
        assert once("A", "older") < once("C", "younger") < once("C", "older")
    elif case == 27:
        assert redirects("PRED", "jump") and len(redirects("CTRL", "jump")) == 2
        assert "RESTORE " + pc["train"] in log and "RESTORE " + pc["jump"] not in log
    elif case == 29:
        delegated = params["DELEGATE"]
        assert dispatch[pc["supervisor" if delegated else "machine"]][2] == (1 if delegated else 3)
        assert dispatch[pc["caller"]][2] == dispatch[pc["pass"]][2] == params["ORIGIN"]
    elif case == 35:
        assert redirects("CTRL", "forward")[0] < redirects("PRED", "forward")[0]
        assert redirects("PRED", "backward")[0] < redirects("CTRL", "backward")[0]
    elif case == 52:
        assert dispatch[pc["caller"]][2] == params["ORIGIN"]
    elif case == 57:
        # Interrupt and mret BACKEND redirects must record non-zero PCs (#81).
        backends = [e for e in events if e[2:4] == ["R", "BACKEND"]]
        intr = [e for e in backends if e[6] == pc["handler"]]
        mrets = [e for e in backends if e[6] != pc["handler"]]
        assert len(intr) >= 3 and len(mrets) >= 3
        assert all(e[4] != "0000000000000000" and e[5] == "00000000" for e in intr), intr[:3]
        assert all(int(e[4], 16) > int(pc["handler"], 16) and e[5] == "30200073" for e in mrets), mrets[:3]
    elif case == 59:
        # Only the initial setup sd should write to 0x80004000 (not illegal STORE/AMO).
        assert log.count("BUS 1 0000000080004000") == 1
        # Konata BACKEND redirects must record the faulting PC and bits (#81).
        for label, bits in [("fault_store", "0064f023"), ("fault_load", "0004f383"),
                            ("fault_amo", "006483af"), ("fault_op32", "026293bb")]:
            matched = [e for e in events if e[2:6] == ["R", "BACKEND", pc[label], bits]]
            assert len(matched) == 1, (label, matched)


def negative_tests():
    for arg, diagnostic in [("overlap", "Overlapping ROB rollback requests"),
                            ("reject", "Free List cannot accept returned physical register")]:
        result = subprocess.run([sim, rom, out / "1.hex", "100", "+" + arg],
                                stdin=subprocess.DEVNULL, capture_output=True, timeout=30, text=True)
        assert result.returncode and diagnostic in result.stdout + result.stderr
    print("PASS 28 rollback diagnostics")
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        cmd = [sys.executable, "test/test.py", "-o", root / "results", "/bin/true", root]
        assert subprocess.run(cmd, capture_output=True).returncode == 1
        (root / "missing").symlink_to((out / "1").resolve())
        (root / "ok").symlink_to((out / "1").resolve())
        (root / "ok.bin.hex").touch()
        assert subprocess.run(cmd + ["-x", "missing"], capture_output=True).returncode == 0
        assert subprocess.run(cmd + ["-x", "missing", "-x", "ok"], capture_output=True).returncode == 1
        assert subprocess.run(cmd, capture_output=True).returncode == 1
        exact_cmd = [sys.executable, "test/test.py", "--exact", "-o", root / "results", "/bin/true", root]
        assert subprocess.run(exact_cmd + ["ok"], capture_output=True).returncode == 0
        assert subprocess.run(exact_cmd + ["o"], capture_output=True).returncode == 1
        assert subprocess.run(exact_cmd + ["ok", "nonexistent"], capture_output=True).returncode == 1
    print("PASS 10 empty suite, exclusions, exact match and missing hex")


if __name__ == "__main__":
    if not __debug__:
        sys.exit("Regression checks require Python assertions")
    required = {"rv64ui-p-", "rv64um-p-", "rv64uc-p-", "rv64ua-p-"}
    assert required <= set(filters), f"Missing test filters: {required - set(filters)}"
    print("PASS 50 default ISA filters")
    for case in [1, 2, 3, 5, 6, 7, 8, 9, 11, 12, 14, 15, 16, 17, 18, 19, 20,
                 21, 22, 23, 26, 27, 29, 30, 34, 35, 37, 39, 40, 44, 45, 51, 52, 53, 54, 55,
                 56, 57, 58, 59, 60]:
        variants = [{}]
        if case == 8:
            variants = [dict(OFFSET=n) for n in (0, 2, 4, 6)]
        elif case == 11:
            variants = [dict(OFFSET=n) for n in (0, 7)]
        elif case == 29:
            variants = [dict(ORIGIN=mode, DELEGATE=0) for mode in (0, 1, 3)]
            variants.append(dict(ORIGIN=0, DELEGATE=256))
        elif case == 34:
            variants = [dict(GAP=n) for n in (0, 16)]
        elif case == 40:
            variants = []
            for k in (2, 16, 32, 62):
                for d in (2**k - 1, 2**k + 1):
                    q, r = divmod(2**64 - 1, d)
                    variants.append(dict(DIVISOR=d, QUOTIENT=q, REMAINDER=r))
        elif case == 51:
            variants = [dict(IRQ=n) for n in (1, 3, 7)]
        elif case == 52:
            variants = [dict(ORIGIN=mode, MTM=m, STM=s)
                        for mode in (3, 1, 0) for m in (0, 2) for s in (0, 2)]
        elif case == 53:
            variants = [dict(PROBE=0x14d), dict(PROBE=0xfb0), dict(WRITE=1)]
        for params in variants:
            print(f"Running {case:02} {params}", flush=True)
            check_trace(case, run(case, **params), params)
        print(f"PASS {case:02}" + {8: " 31", 16: " 48", 21: " 49"}.get(case, ""))
    negative_tests()
