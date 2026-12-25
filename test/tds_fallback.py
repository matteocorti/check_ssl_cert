"""Exercise the embedded TDS client without MemoryBIO or a live SQL Server."""
import runpy
import socket
import ssl
import sys
from unittest.mock import Mock, patch

script, certificate, key = sys.argv[1:]
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(certificate, key)
incoming, outgoing = ssl.MemoryBIO(), ssl.MemoryBIO()
server = context.wrap_bio(incoming, outgoing, server_side=True)


def receive(size):
    # Reply to PRELOGIN, then return the server's TLS records in TDS packets.
    data = outgoing.read() or b'\xff'
    return b'\x04\x01' + (len(data) + 8).to_bytes(2, 'big') + bytes(4) + data


def send_tls(packet):
    assert packet[:2] == b'\x12\x01'
    incoming.write(packet[8:])
    try:
        server.do_handshake()
    except ssl.SSLWantReadError:
        pass


peer = Mock(recv=receive, sendall=send_tls)
real_socket = socket.socket


def make_socket(family, *args, **kwargs):
    # Leave the local socket pair connected to the real TLS client.
    if family == socket.AF_INET:
        return peer
    return real_socket(family, *args, **kwargs)


del ssl.MemoryBIO
sys.argv = [script, 'localhost', '1433']
with patch.object(socket, 'socket', make_socket):
    runpy.run_path(script)
