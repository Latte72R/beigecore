import argparse
import os
import subprocess
from elftools.elf.elffile import ELFFile

parser = argparse.ArgumentParser()
parser.add_argument("sim_path", help="path to simulator")
parser.add_argument("dir", help="directory includes test")
parser.add_argument("files", nargs="*", help="test hex file names")
parser.add_argument("-r", "--recursive", action="store_true", help="search file recursively")
parser.add_argument(
    "-x",
    "--exclude",
    action="append",
    default=[],
    help="exclude files whose names contain this pattern (repeatable)",
)
parser.add_argument(
    "--exact",
    action="store_true",
    help="match file names exactly and fail if any requested file is missing",
)
parser.add_argument("-e", "--extension", default=".bin.hex", help="hex file extension")
parser.add_argument("-d", "--debug_label", default=".tohost", help="debug device label")
parser.add_argument("-o", "--output_dir", default="results", help="result output directory")
parser.add_argument(
    "-t",
    "--time_limit",
    type=float,
    default=15,
    help="limit of execution time in seconds. set 0 to nolimit",
)
parser.add_argument(
    "--cycles",
    type=int,
    default=0,
    help="cycle limit passed to simulator. set 0 to nolimit",
)
parser.add_argument("--rom", default="test/bootrom.hex", help="hex file of rom")

args = parser.parse_args()


def is_elf(filepath):
    try:
        with open(filepath, "rb") as f:
            magic_number = f.read(4)
            return magic_number == b"\x7fELF"
    except OSError:
        return False


def get_section_address(filepath, section_name):
    try:
        with open(filepath, "rb") as f:
            elffile = ELFFile(f)
            for section in elffile.iter_sections():
                if section.name == section_name:
                    return section.header["sh_addr"]
            return 0
    except Exception:
        return 0


# run test
def test(dbg_addr, romhex, file_name):
    result_file_path = os.path.join(args.output_dir, file_name.replace(os.sep, "_") + ".txt")
    env = dict(os.environ, DBG_ADDR=str(dbg_addr))
    cmd = [args.sim_path, romhex, file_name, str(args.cycles)]
    timeout = None if args.time_limit == 0 else args.time_limit
    timed_out = False
    success = False
    with open(result_file_path, "w") as f:
        try:
            proc = subprocess.run(
                cmd,
                env=env,
                stdin=subprocess.DEVNULL,
                stdout=f,
                stderr=subprocess.STDOUT,
                timeout=timeout,
            )
            success = proc.returncode == 0
        except subprocess.TimeoutExpired:
            timed_out = True
    if timed_out:
        print("TIMEOUT : " + file_name)
    else:
        print(("PASS" if success else "FAIL") + " : " + file_name)
    return (file_name, success, timed_out)


# search files
def dir_walk(dir):
    for entry in os.scandir(dir):
        if entry.is_dir():
            if args.recursive:
                for e in dir_walk(entry.path):
                    yield e
            continue
        if not entry.is_file() or not is_elf(entry.path):
            continue
        if len(args.files) != 0:
            if args.exact:
                if entry.name not in args.files:
                    continue
            elif not any(f in entry.name for f in args.files):
                continue
        if any(pattern in entry.name for pattern in args.exclude):
            print("SKIP :", entry.path, "(excluded)")
            continue
        yield entry.path


if __name__ == "__main__":
    os.makedirs(args.output_dir, exist_ok=True)

    res_strs = []
    res_statuses = []
    matched_names = set()
    for elfpath in dir_walk(args.dir):
        matched_names.add(os.path.basename(elfpath))
        hexpath = elfpath + args.extension
        if not os.path.exists(hexpath):
            print("FAIL : missing", hexpath)
            res_strs.append("FAIL : missing " + hexpath)
            res_statuses.append(False)
            continue
        dbg_addr = get_section_address(elfpath, args.debug_label)
        f, s, timed_out = test(dbg_addr, os.path.abspath(args.rom), os.path.abspath(hexpath))
        status_label = "TIMEOUT" if timed_out else ("PASS" if s else "FAIL")
        res_strs.append(status_label + " : " + f)
        res_statuses.append(s)

    if args.exact and args.files:
        for missing in sorted(set(args.files) - matched_names):
            print("FAIL : missing target", missing)
            res_strs.append("FAIL : missing target " + missing)
            res_statuses.append(False)

    res_strs = sorted(res_strs)
    statusText = "Test Result : " + str(sum(res_statuses)) + " / " + str(len(res_statuses))

    with open(os.path.join(args.output_dir, "result.txt"), "w", encoding="utf-8") as f:
        f.write(statusText + "\n")
        f.write("\n".join(res_strs))

    print(statusText)

    if not res_statuses or not all(res_statuses):
        exit(1)
