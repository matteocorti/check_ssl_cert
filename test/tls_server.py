"""Loopback TLS fixture for clients whose s_server cannot bind to 127.0.0.1:0."""
import socket
import ssl
import sys

context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(sys.argv[1], sys.argv[2])
with socket.socket() as server:
    server.bind(("127.0.0.1", 0))
    server.listen(5)
    print("ACCEPT 127.0.0.1:{}".format(server.getsockname()[1]), flush=True)
    while True:
        connection, _ = server.accept()
        with connection:
            connection.settimeout(5)
            try:
                with context.wrap_socket(connection, server_side=True) as tls:
                    if tls.recv(4096):
                        tls.sendall(b"HTTP/1.0 200 OK\r\nContent-Length: 0\r\n\r\n")
            except OSError:
                # Clients may abort the handshake or disconnect after inspection.
                continue
