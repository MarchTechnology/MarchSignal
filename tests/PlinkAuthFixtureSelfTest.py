"""Test-only loopback SSH authentication fixture; no remote command execution."""
import base64
import hashlib
import hmac
import importlib.metadata
import json
import secrets
import socket
import threading

import paramiko


class AuthOnlyServer(paramiko.ServerInterface):
    def __init__(self, username, password):
        self.username = username
        self.password = password
        self.attempts = 0
        self.accepted = 0
        self.rejected = 0
        self.channels_denied = 0

    def get_allowed_auths(self, username):
        return "password"

    def check_auth_password(self, username, password):
        self.attempts += 1
        if hmac.compare_digest(username.encode(), self.username.encode()) and hmac.compare_digest(
            password.encode(), self.password.encode()
        ):
            self.accepted += 1
            return paramiko.AUTH_SUCCESSFUL
        self.rejected += 1
        return paramiko.AUTH_FAILED

    def check_channel_request(self, kind, chanid):
        self.channels_denied += 1
        return paramiko.OPEN_FAILED_ADMINISTRATIVELY_PROHIBITED


def exercise(host_key, username, password, positive):
    server = AuthOnlyServer(username, password)
    errors = []
    done = threading.Event()
    peer_loopback = []
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen(1)
        listener.settimeout(10)
        address = listener.getsockname()

        def serve():
            try:
                conn, peer = listener.accept()
                with conn:
                    peer_loopback.append(peer[0] == "127.0.0.1")
                    if not peer_loopback[-1]:
                        raise RuntimeError("Non-loopback peer")
                    transport = paramiko.Transport(conn)
                    try:
                        transport.add_server_key(host_key)
                        transport.start_server(server=server)
                        done.wait(25)
                    finally:
                        transport.close()
            except Exception as exc:
                errors.append(type(exc).__name__)

        worker = threading.Thread(target=serve, name="fixture-server", daemon=True)
        worker.start()
        pin_verified = False
        auth_rejected = False
        authenticated = False
        channel_denied = False
        try:
            with socket.create_connection(address, timeout=5) as conn:
                client = paramiko.Transport(conn)
                try:
                    client.banner_timeout = 10
                    client.auth_timeout = 10
                    client.start_client(timeout=10)
                    pin_verified = hmac.compare_digest(
                        client.get_remote_server_key().asbytes(), host_key.asbytes()
                    )
                    if not pin_verified:
                        raise RuntimeError("Synthetic host key mismatch")
                    try:
                        client.auth_password(
                            username, password if positive else password + "-wrong",
                            fallback=False,
                        )
                    except paramiko.AuthenticationException:
                        auth_rejected = True
                    authenticated = client.is_authenticated()
                    if positive and authenticated:
                        try:
                            channel = client.open_session(timeout=5)
                        except paramiko.ChannelException as exc:
                            channel_denied = exc.code == paramiko.OPEN_FAILED_ADMINISTRATIVELY_PROHIBITED
                        else:
                            channel.close()
                finally:
                    client.close()
        finally:
            done.set()
            worker.join(10)

    result = {
        "LoopbackBound": address[0] == "127.0.0.1",
        "LoopbackPeer": peer_loopback == [True],
        "HostKeyVerified": pin_verified,
        "Authenticated": authenticated,
        "AuthenticationRejected": auth_rejected,
        "ServerAttempts": server.attempts,
        "ServerAccepted": server.accepted,
        "ServerRejected": server.rejected,
        "ChannelDenied": channel_denied,
        "ServerChannelsDenied": server.channels_denied,
        "WorkerStopped": not worker.is_alive(),
        "ServerErrors": errors,
    }
    expected = (
        authenticated and not auth_rejected and server.accepted == 1
        and server.rejected == 0 and channel_denied and server.channels_denied == 1
        if positive else
        not authenticated and auth_rejected and server.accepted == 0
        and server.rejected == 1 and server.channels_denied == 0
    )
    result["Pass"] = bool(
        expected and result["LoopbackBound"] and result["LoopbackPeer"]
        and pin_verified and server.attempts == 1 and result["WorkerStopped"] and not errors
    )
    return result


def main():
    host_key = paramiko.RSAKey.generate(2048)
    fingerprint = base64.b64encode(hashlib.sha256(host_key.asbytes()).digest()).decode().rstrip("=")
    username = "marchsignal-fixture"
    password = secrets.token_urlsafe(24)
    negative = exercise(host_key, username, password, False)
    positive = exercise(host_key, username, password, True)
    result = {
        "ParamikoVersion": importlib.metadata.version("paramiko"),
        "HostKeyFingerprint": "SHA256:" + fingerprint,
        "Negative": negative,
        "Positive": positive,
        "Pass": negative["Pass"] and positive["Pass"],
    }
    print(json.dumps(result), flush=True)
    return 0 if result["Pass"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
