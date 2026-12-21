"""Debug probe: when does a test server accept IPv4 and IPv6 connections,
and does the Swift client connect if it starts as soon as either one does?

usage: probe.py SERVER_WORKDIR CLIENT TRIALS -- SERVER_COMMAND...
"""
import os
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time


def free_port():
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(('', 0))
    port = s.getsockname()[1]
    s.close()
    return port


def can_connect(family, host, port):
    try:
        s = socket.socket(family, socket.SOCK_STREAM)
    except OSError as e:
        return e.errno
    try:
        return s.connect_ex((host, port))
    finally:
        s.close()


def summary(text):
    for line in text.splitlines():
        if 'Error' in line or 'Message' in line or 'refused' in line:
            return line.strip()[:160]
    lines = [l for l in text.splitlines() if l.strip()]
    return (lines[-1].strip()[:160] if lines else '')


def run_client(client, port):
    start = time.monotonic()
    try:
        p = subprocess.run([client, '--protocol=binary', '--transport=buffered',
                            '--port=%d' % port], capture_output=True, text=True, timeout=30)
        code, out = p.returncode, p.stdout + p.stderr
    except subprocess.TimeoutExpired as e:
        code, out = 'timeout', (e.stdout or b'').decode() if isinstance(e.stdout, bytes) else str(e.stdout)
    return code, time.monotonic() - start, summary(out)


def trial(workdir, server_cmd, client, n):
    port = free_port()
    log = tempfile.NamedTemporaryFile(prefix='probe-server-', suffix='.log', delete=False)
    cmd = server_cmd + ['--protocol=binary', '--transport=buffered', '--port=%d' % port]
    t0 = time.monotonic()
    server = subprocess.Popen(cmd, cwd=workdir, stdout=log, stderr=subprocess.STDOUT,
                              start_new_session=True)
    first = {'v4': None, 'v6': None, 'log': None}
    last_error = {'v4': None, 'v6': None}
    early = None
    early_proc = None
    while time.monotonic() - t0 < 20:
        now = time.monotonic() - t0
        for name, family, host in (('v4', socket.AF_INET, '127.0.0.1'),
                                   ('v6', socket.AF_INET6, '::1')):
            if first[name] is None:
                rc = can_connect(family, host, port)
                if rc == 0:
                    first[name] = now
                else:
                    last_error[name] = os.strerror(rc)
        if first['log'] is None:
            with open(log.name, errors='replace') as f:
                if 'Running ' in f.read():
                    first['log'] = now
        if early_proc is None and (first['v4'] is not None or first['v6'] is not None):
            result = []
            early_proc = threading.Thread(target=lambda: result.append(run_client(client, port)))
            early_proc.start()
        if first['v4'] is not None and first['v6'] is not None and first['log'] is not None:
            break
        if server.poll() is not None:
            break
        time.sleep(0.01)
    if early_proc is not None:
        early_proc.join()
        early = result[0]
    time.sleep(1)
    late = run_client(client, port) if server.poll() is None else ('server exited', 0, '')
    try:
        os.killpg(server.pid, signal.SIGHUP)
    except ProcessLookupError:
        pass
    try:
        server.wait(timeout=10)
    except subprocess.TimeoutExpired:
        os.killpg(server.pid, signal.SIGKILL)
        server.wait()

    def fmt(t):
        return 'never' if t is None else '%.3fs' % t
    print('trial %d port %d: log line %s, IPv4 accepts %s (last error: %s), '
          'IPv6 accepts %s (last error: %s)'
          % (n, port, fmt(first['log']), fmt(first['v4']), last_error['v4'],
             fmt(first['v6']), last_error['v6']))
    print('    client started at first accept: exit %s after %.2fs: %s' % early if early
          else '    client never started')
    print('    client started 1s later:        exit %s after %.2fs: %s' % late)
    sys.stdout.flush()


def main():
    sep = sys.argv.index('--')
    workdir, client, trials = sys.argv[1], sys.argv[2], int(sys.argv[3])
    server_cmd = sys.argv[sep + 1:]
    for n in range(1, trials + 1):
        trial(workdir, server_cmd, client, n)


if __name__ == '__main__':
    main()
