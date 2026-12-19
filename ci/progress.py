#!/usr/bin/env python3
"""Condense compiler output, report elapsed and quiet time, preserve failures."""
import collections
import re
import shutil
import subprocess
import sys
import threading
import time

def run(label, command, interval=60):
    start = last = time.monotonic()
    stage, count = 'starting', 0
    tail = collections.deque(maxlen=32)
    stop = threading.Event()

    def report():
        while not stop.wait(interval):
            now = time.monotonic()
            free = shutil.disk_usage('.').free / 2**30
            print(f'[{label}] {int(now-start)}s elapsed | {stage} | {count} lines | '
                  f'last output {max(0,int(now-last))}s ago | {free:.1f} GiB free', flush=True)

    with subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as proc:
        reporter = threading.Thread(target=report, daemon=True)
        reporter.start()
        try:
            for raw in proc.stdout:
                last = time.monotonic()
                count += 1
                line = raw.decode('utf-8', 'replace').rstrip()
                tail.append(line)
                if re.match(r'^#\d+ \[', line) or '==> ' in line:
                    stage = line[:100]
                    print(line[:200], flush=True)
                elif (re.match(r'^#\d+ (DONE|ERROR|CACHED|CANCELED)', line)
                      or re.search(r'error:|failed|cannot |warning:|undefined reference|'
                                   r'\*\*\*|No such file|no space|Cache ID|DLL Name|\.rsrc|'
                                   r'Killed|clipped|^ERROR', line, re.I)):
                    print(line, flush=True)
            status = proc.wait()
        finally:
            stop.set()
            reporter.join()
    if status:
        print(f'[{label}] Last {len(tail)} lines before exit {status}', flush=True)
        print(*tail, sep='\n', flush=True)
    else:
        print(f'[{label}] completed in {int(time.monotonic()-start)}s', flush=True)
    return status if status >= 0 else 128-status

if __name__ == '__main__':
    sys.exit(run(sys.argv[1], sys.argv[2:]))
