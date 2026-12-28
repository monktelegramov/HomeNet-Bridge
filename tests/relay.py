"""Loopback-only frp test. Usage: python tests/relay.py PATH_TO_FRP_BINARIES"""
import datetime
import ipaddress
import os
from pathlib import Path
import secrets
import socket
import subprocess
import sys
import tempfile
import time
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec

root = Path(__file__).resolve().parents[1]
bin_dir = Path(sys.argv[1]).resolve()
now = datetime.datetime.now(datetime.timezone.utc)
env = dict(os.environ, HNB_RELAY_HOST="127.0.0.1", HNB_RELAY_TOKEN=secrets.token_urlsafe(32))

def certificate(folder, name, issuer=None):
    key = ec.generate_private_key(ec.SECP256R1())
    subject = x509.Name([x509.NameAttribute(x509.NameOID.COMMON_NAME, name)])
    cert = (x509.CertificateBuilder().subject_name(subject)
            .issuer_name(issuer[0].subject if issuer else subject)
            .serial_number(x509.random_serial_number()).public_key(key.public_key())
            .not_valid_before(now-datetime.timedelta(minutes=1))
            .not_valid_after(now+datetime.timedelta(hours=1))
            .add_extension(x509.BasicConstraints(ca=not issuer, path_length=None), True)
            .add_extension(x509.SubjectAlternativeName([x509.IPAddress(ipaddress.ip_address("127.0.0.1"))]), False)
            .sign(issuer[1] if issuer else key, hashes.SHA256()))
    (folder / (name+".pem")).write_bytes(cert.public_bytes(serialization.Encoding.PEM))
    if issuer:
        (folder / (name+".key")).write_bytes(key.private_bytes(serialization.Encoding.PEM,
            serialization.PrivateFormat.PKCS8, serialization.NoEncryption()))
    return cert, key

with tempfile.TemporaryDirectory() as tmp, socket.socket() as tcp, socket.socket(type=socket.SOCK_DGRAM) as udp:
    folder = Path(tmp)
    ca = certificate(folder, "ca")
    for name in ("server", "client"):
        certificate(folder, name, ca)
    tcp.bind(("127.0.0.1", 0))
    tcp.listen()
    udp.bind(("127.0.0.1", 0))
    tcp.settimeout(4)
    udp.settimeout(4)
    processes = []
    try:
        for prog in ("frps", "frpc"):
            text = (root / "relay" / (prog+".toml")).read_text()
            text = text.replace("0.0.0.0", "127.0.0.1").replace("7000", "27891")
            text = text.replace("51820", "27892").replace("51821", "27893")
            for remote, sock in ((27892,udp), (27893,tcp)):
                text = text.replace("localPort = "+str(remote), "localPort = "+str(sock.getsockname()[1]))
            (folder / (prog+".toml")).write_text(text)
            exe = str(bin_dir / (prog + (".exe" if os.name == "nt" else "")))
            args = ["-c", prog+".toml"]
            subprocess.run([exe, "verify", *args], cwd=folder, env=env, check=True)
            processes.append(subprocess.Popen([exe,*args], cwd=folder, env=env, stdout=subprocess.DEVNULL))
            time.sleep(1)
            assert processes[-1].poll() is None
        payload = secrets.token_bytes(1280)
        with socket.create_connection(("127.0.0.1",27893), timeout=4) as c:
            c.sendall(payload)
            with tcp.accept()[0] as h:
                h.settimeout(4)
                assert h.makefile("rb").read(len(payload)) == payload
                h.sendall(b"ok")
                assert c.recv(2)==b"ok"
        with socket.socket(type=socket.SOCK_DGRAM) as c:
            c.settimeout(4)
            c.sendto(payload, ("127.0.0.1",27892))
            data, addr = udp.recvfrom(2048)
            assert data == payload
            udp.sendto(data, addr)
            assert c.recv(2048)==payload
        print("TCP and UDP loopback passed")
    finally:
        for p in processes:
            p.terminate()
            p.wait(timeout=5)
