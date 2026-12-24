#
# Licensed to the Apache Software Foundation (ASF) under one
# or more contributor license agreements. See the NOTICE file
# distributed with this work for additional information
# regarding copyright ownership. The ASF licenses this file
# to you under the Apache License, Version 2.0 (the
# "License"); you may not use this file except in compliance
# with the License. You may obtain a copy of the License at
#
#   http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing,
# software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
# KIND, either express or implied. See the License for the
# specific language governing permissions and limitations
# under the License.
#

import multiprocessing
import os
import shutil
import sys
import tempfile
import time
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.realpath(__file__))))

from crossrunner import run  # noqa: E402

CONNECTION = '''
import os, socket, sys, time

args = dict(arg.lstrip('-').split('=', 1) for arg in sys.argv[1:] if '=' in arg)
if 'domain-socket' in args and 'use-port' not in args:
    sock, address = socket.socket(socket.AF_UNIX), args['domain-socket']
else:
    sock, address = socket.socket(), ('127.0.0.1', int(args['port']))
'''

SERVER = CONNECTION + '''
time.sleep(float(args['listen-after']))
if 'exit' in args:
    sys.exit(1)
sock.bind(address)
sock.listen(5)
while True:
    sock.accept()
'''

# The runner starts a client again if its output looks as if the server was not
# up yet. This output does not, so the client has a single attempt.
CLIENT = CONNECTION + '''
try:
    sock.connect(address)
except OSError:
    sys.exit('The client was started too early.')
'''


class TestServerStart(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.dir)
        os.mkdir(os.path.join(self.dir, 'log'))
        for name, source in (('server.py', SERVER), ('client.py', CLIENT)):
            with open(os.path.join(self.dir, name), 'w') as f:
                f.write(source)
        run.stop = multiprocessing.Event()
        run.ports = run.PortAllocator()

    def run_test(self, socket, delay, *args):
        def program(name):
            return {
                'name': name,
                'workdir': self.dir,
                'command': [sys.executable, name + '.py'] + list(args),
                'protocol': 'binary',
                'transport': 'buffered',
            }

        start = time.time()
        _, result = run.run_test(self.dir, self.dir, {
            'server': program('server'),
            'client': program('client'),
            'delay': delay,
            'stop_signal': 1,
            'timeout': 5,
            'protocol': 'binary',
            'transport': 'buffered',
            'socket': socket,
        }, 0, async_mode=False)
        client_log = 'server-client_binary_buffered-%s_client.log' % socket
        client_started = os.path.exists(os.path.join(self.dir, 'log', client_log))
        return result, client_started, time.time() - start

    def test_client_waits_until_server_listens(self):
        for socket in ('ip', 'domain', 'domain-socketactivated'):
            with self.subTest(socket=socket):
                result, client_started, _ = self.run_test(socket, 10, '--listen-after=1')
                self.assertTrue(client_started)
                self.assertEqual(result, 0)

    def test_server_listens_on_port_despite_domain_socket(self):
        # as the http server of py does
        result, client_started, elapsed = self.run_test(
            'domain', 30, '--listen-after=1', '--use-port=1')
        self.assertTrue(client_started)
        self.assertEqual(result, 0)
        self.assertLess(elapsed, 15)

    def test_server_does_not_listen_in_time(self):
        for socket in ('ip', 'domain'):
            with self.subTest(socket=socket):
                result, client_started, _ = self.run_test(socket, 0.5, '--listen-after=60')
                self.assertFalse(client_started)
                self.assertEqual(result, run.RESULT_ERROR)

    def test_server_exits_before_it_listens(self):
        for socket in ('ip', 'domain'):
            with self.subTest(socket=socket):
                result, client_started, elapsed = self.run_test(
                    socket, 30, '--listen-after=0.5', '--exit=1')
                self.assertFalse(client_started)
                self.assertEqual(result, run.RESULT_ERROR)
                self.assertLess(elapsed, 15)


if __name__ == '__main__':
    unittest.main()
