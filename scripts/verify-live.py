"""Check the installed Bytebar, then request a clean quit and reopen it. macOS only."""
import ctypes
import os
from pathlib import Path
import signal
import subprocess
import time

app = Path('/Applications/Bytebar.app')
binary = str(app / 'Contents/MacOS/Bytebar')
lib = ctypes.CDLL(None)
lib.mach_absolute_time.restype = ctypes.c_uint64

def ticks(pid):
    info = (ctypes.c_uint64 * 64)()
    if lib.proc_pid_rusage(pid, 2, ctypes.byref(info)) != 0:
        raise RuntimeError(f'Cannot measure PID {pid}')
    return info[2] + info[3]

def tree():
    output = subprocess.check_output(['ps', '-axww', '-o', 'pid=,ppid=,command='], text=True)
    procs = [line.strip().split(None, 2) for line in output.splitlines()]
    guards = [(int(pid), int(parent)) for pid, parent, cmd in procs
              if cmd == binary + ' --sampler-guard']
    if len(guards) != 1:
        return None
    guard, ui = guards[0]
    children = [int(pid) for pid, parent, cmd in procs
                if int(parent) == guard and cmd.startswith('/usr/bin/nettop ')]
    if len(children) == 1 and any(int(pid) == ui and cmd.split(' ')[0] == binary
                                  for pid, _, cmd in procs):
        return [ui, guard, children[0]]
    return None

def running(pid):
    try:
        os.kill(pid, 0)
        return True
    except ProcessLookupError:
        return False

def wait_for_sampler():
    for _ in range(30):
        ids = tree()
        if ids:
            return ids
        time.sleep(.5)
    raise RuntimeError('Expected one Bytebar → supervisor → nettop chain. Check the menu for a pause.')

ids = wait_for_sampler()
print('Bytebar, supervisor, nettop PIDs', ids, flush=True)
print('Leave the menu closed and the Mac idle for two minutes.', flush=True)
time.sleep(5)
start = lib.mach_absolute_time()
base = list(map(ticks, ids))
for i in range(12):
    time.sleep(10)
    if tree() != ids:
        raise RuntimeError('Process chain changed during measurement. Check the Bytebar menu.')
    elapsed = lib.mach_absolute_time() - start
    cpu = [100 * (ticks(pid) - initial) / elapsed for pid, initial in zip(ids, base)]
    print(f'{10*(i+1)}s cumulative CPU %', *(round(x, 3) for x in cpu), flush=True)

# SIGTERM goes through NSApp.terminate and applicationWillTerminate, just like Quit.
if tree() != ids:
    raise RuntimeError('Process identity changed. Skipping quit.')
os.kill(ids[0], signal.SIGTERM)
for _ in range(50):
    if not any(map(running, ids)):
        break
    time.sleep(.2)
left = list(filter(running, ids))
if left:
    raise RuntimeError(f'Processes survived quit: {left}. Stopping without launching duplicates.')
print('Quit passed. All three PIDs are gone.', flush=True)
subprocess.run(['open', str(app)], check=True)
print('Relaunched with PIDs', wait_for_sampler(), flush=True)
if sum(cpu) >= 1:
    raise RuntimeError(f'Idle target missed. Combined average {sum(cpu):.3f}% of one core.')
print(f'Idle check passed. Combined average {sum(cpu):.3f}% of one core.')
