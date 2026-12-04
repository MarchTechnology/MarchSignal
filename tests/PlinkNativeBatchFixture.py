"""Native Plink batch controls against a disposable loopback-only server."""
import base64
import hashlib
import importlib.metadata
import json
import os
from pathlib import Path
import secrets
import socket
import subprocess
import sys
import threading
import winreg

import paramiko


def assert_default_settings_safe():
    # No named production session, no registry writes, no password values read.
    root = r"Software\SimonTatham\PuTTY\Sessions"
    unsafe = []
    for view in (winreg.KEY_WOW64_64KEY, winreg.KEY_WOW64_32KEY):
        access = winreg.KEY_READ | view
        try:
            with winreg.OpenKey(winreg.HKEY_CURRENT_USER, root + r"\127.0.0.1", 0, access):
                unsafe.append("LoopbackNamedSession")
        except FileNotFoundError:
            pass
        try:
            key = winreg.OpenKey(winreg.HKEY_CURRENT_USER, root + r"\Default%20Settings", 0, access)
        except FileNotFoundError:
            continue
        with key:
            for name in ("ProxyMethod", "ProxyType", "LogType", "SshNoShell", "SshNoAuth",
                         "AgentFwd", "X11Forward", "ProxyLocalhost"):
                try:
                    value, kind = winreg.QueryValueEx(key, name)
                except FileNotFoundError:
                    continue
                if kind != winreg.REG_DWORD or value != 0:
                    unsafe.append(name)
            for name in ("HostName", "PublicKeyFile", "DetachedCertificate", "AuthPlugin",
                         "PreConnectCommand", "PortForwardings", "SSHManualHostKeys",
                         "RemoteCommand", "LogHost", "GSSCustom"):
                try:
                    value, kind = winreg.QueryValueEx(key, name)
                except FileNotFoundError:
                    continue
                if kind != winreg.REG_SZ or value != "":
                    unsafe.append(name)
    return sorted(set(unsafe))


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
        if secrets.compare_digest(username.encode(), self.username.encode()) and secrets.compare_digest(
            password.encode(), self.password.encode()
        ):
            self.accepted += 1
            return paramiko.AUTH_SUCCESSFUL
        self.rejected += 1
        return paramiko.AUTH_FAILED

    def check_channel_request(self, kind, chanid):
        self.channels_denied += 1
        return paramiko.OPEN_FAILED_ADMINISTRATIVELY_PROHIBITED


def fingerprint(key):
    return "SHA256:" + base64.b64encode(hashlib.sha256(key.asbytes()).digest()).decode().rstrip("=")


def exercise(plink, workdir, host_key, pin, username, password, case):
    unsafe = assert_default_settings_safe()
    if unsafe:
        raise RuntimeError("Unsafe default settings: " + ",".join(unsafe))
    server = AuthOnlyServer(username, password)
    done = threading.Event()
    errors = []
    peer_loopback = []
    pwfile = workdir / ("synthetic-" + case + ".txt")
    pwfile.write_text((password + "-wrong" if case == "WrongPassword" else password) + "\n", encoding="ascii")
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as listener:
            listener.bind(("127.0.0.1", 0))
            listener.listen(1)
            listener.settimeout(12)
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

            worker = threading.Thread(target=serve, name="native-plink-fixture", daemon=True)
            worker.start()
            env = os.environ.copy()
            for name in list(env):
                if name.upper() in {"PLINK_PROTOCOL", "PUTTYHOME", "SSH_AUTH_SOCK", "SSH_ASKPASS", "SSH_ASKPASS_REQUIRE"}:
                    env.pop(name, None)
            try:
                result = subprocess.run(
                    [str(plink), "-ssh", "-4", "-batch", "-noagent", "-noshare",
                     "-a", "-x", "-T", "-no-trivial-auth", "-hostkey", pin,
                     "-P", str(address[1]), "-l", username, "-pwfile", str(pwfile), "127.0.0.1"],
                    stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                    cwd=workdir, env=env, timeout=25, check=False,
                )
            finally:
                done.set()
                worker.join(15)
        # Do not emit raw output; only fixed diagnostic classifications.
        output = (result.stdout + result.stderr).decode("utf-8", errors="replace").lower()
        pin_diagnostic = "host key" in output and any(x in output for x in ("manually configured", "does not match", "did not match", "not match"))
        password_diagnostic = any(x in output for x in ("access denied", "authentication failed", "password", "authentication refused"))
        channel_diagnostic = any(x in output for x in ("channel", "session", "administratively prohibited"))
        common = (address[0] == "127.0.0.1" and peer_loopback == [True]
                  and not worker.is_alive() and result.returncode != 0)
        if case == "WrongHostKey":
            expected_disconnect = all(x in {"EOFError", "SSHException", "ConnectionResetError"} for x in errors)
            passed = common and pin_diagnostic and expected_disconnect and server.attempts == 0 and server.channels_denied == 0
        elif case == "WrongPassword":
            passed = (common and password_diagnostic and not errors and server.attempts == 1
                      and server.accepted == 0 and server.rejected == 1 and server.channels_denied == 0)
        else:
            passed = (common and channel_diagnostic and not errors and server.attempts == 1
                      and server.accepted == 1 and server.rejected == 0 and server.channels_denied == 1)
        return {
            "Case": case, "LoopbackBound": address[0] == "127.0.0.1",
            "LoopbackPeer": peer_loopback == [True], "NativeExitCode": result.returncode,
            "HostKeyRejectionDiagnostic": pin_diagnostic, "PasswordDiagnostic": password_diagnostic,
            "ChannelDiagnostic": channel_diagnostic, "ServerAttempts": server.attempts,
            "ServerAccepted": server.accepted, "ServerRejected": server.rejected,
            "ServerChannelsDenied": server.channels_denied, "WorkerStopped": not worker.is_alive(),
            "ServerErrors": errors, "Pass": bool(passed),
        }
    finally:
        pwfile.unlink(missing_ok=True)


def main():
    unsafe = assert_default_settings_safe()
    if unsafe:
        print(json.dumps({"DefaultSettingsGuard": False, "BlockedFields": unsafe, "Pass": False}), flush=True)
        return 1
    plink = Path(sys.argv[1]).resolve(strict=True)
    workdir = Path.cwd()
    host_key = paramiko.RSAKey.generate(2048)
    pin = fingerprint(host_key)
    wrong_pin = fingerprint(paramiko.RSAKey.generate(2048))
    username = "marchsignal-fixture"
    password = secrets.token_urlsafe(24)
    cases = [
        exercise(plink, workdir, host_key, wrong_pin, username, password, "WrongHostKey"),
        exercise(plink, workdir, host_key, pin, username, password, "WrongPassword"),
        exercise(plink, workdir, host_key, pin, username, password, "CorrectPassword"),
    ]
    result = {"DefaultSettingsGuard": True, "ParamikoVersion": importlib.metadata.version("paramiko"),
              "HostKeyFingerprint": pin, "Cases": cases,
              "SyntheticPasswordFilesRemoved": not any(workdir.glob("synthetic-*.txt")),
              "Pass": all(case["Pass"] for case in cases)}
    result["Pass"] = result["Pass"] and result["SyntheticPasswordFilesRemoved"]
    print(json.dumps(result), flush=True)
    return 0 if result["Pass"] else 1


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        # Type only: do not disclose raw exception data or command arguments.
        print(json.dumps({"Pass": False, "ErrorType": type(exc).__name__}), flush=True)
        raise SystemExit(1)
