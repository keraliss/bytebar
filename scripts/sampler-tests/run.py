"""Run with python3 scripts/sampler-tests/run.py on macOS."""
import os, subprocess, tempfile, time, ctypes
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
root = Path(__file__).resolve().parents[2]
os.chdir(root)
lib = ctypes.CDLL(None)
lib.mach_absolute_time.restype = ctypes.c_uint64
def ticks(pid):
    info = (ctypes.c_uint64 * 64)()
    assert lib.proc_pid_rusage(pid, 2, ctypes.byref(info)) == 0
    return info[2] + info[3]

def alive(pid):
    try:
        os.kill(pid, 0)
        return True
    except ProcessLookupError:
        return False

def check(mode):
    log = tmp / (mode + '.log')
    env = dict(os.environ, BYTEBAR_FIXTURE=str(tmp/'fixture'), MODE=mode, PIDS=str(log))
    p = subprocess.Popen([tmp/'driver'], stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=env)
    try:
        for _ in range(100):
            if log.exists() and log.stat().st_size: break
            time.sleep(.05)
        guard, child = map(int, log.read_text().split())
        if mode == 'crash':
            p.kill()
        if mode == 'idle':
            ids = [p.pid, guard, child]
            start = lib.mach_absolute_time()
            before = list(map(ticks, ids))
            time.sleep(60)
            cpu = [(ticks(pid)-base)*100/(lib.mach_absolute_time()-start) for pid,base in zip(ids,before)]
            print("60s fixture CPU % driver, guard, child", cpu, flush=True)
            assert sum(cpu) < 1
        if mode in ('spin','stall','fail'):
            time.sleep(dict(spin=13,stall=54,fail=22)[mode])
            assert p.poll() is None
            assert not alive(child)
        started = time.monotonic()
        out = p.communicate(b'quit\n', timeout=4)[0]
        if mode == 'spin': assert b'High sampler CPU' in out, out
        if mode == 'stall': assert b'No sampler output' in out, out
        if mode == 'fail': assert b'Sampler exited' in out, out
        if mode == 'idle': assert out.count(b'sample') >= 25, out
        rows = log.read_text().splitlines()
        assert len(rows) == (2 if mode in ('fail','stall') else 1), rows
        for row in rows:
            supervisor, pid = map(int, row.split())
            for _ in range(40):
                if not alive(pid) and not alive(supervisor): break
                time.sleep(.05)
            assert not alive(pid) and not alive(supervisor), row
        print(mode, 'PASS', rows, 'shutdown seconds', round(time.monotonic()-started,3), flush=True)
    finally:
        if p.poll() is None: p.kill()
        p.wait()

with tempfile.TemporaryDirectory() as folder:
    tmp = Path(folder)
    subprocess.run(['clang','-O0','scripts/sampler-tests/fixture.c','-o',tmp/'fixture'],check=True)
    subprocess.run(['swiftc','-O','-D','SAMPLER_TEST','-module-cache-path',tmp/'modules',
                    'Sources/Bytebar/Sampler.swift','Sources/Bytebar/SamplerGuard.swift',
                    'scripts/sampler-tests/Driver.swift','-o',tmp/'driver'],check=True)
    with ThreadPoolExecutor(6) as pool:
        list(pool.map(check, ['quit','crash','spin','idle','fail','stall']))
