"""Offline checks with a disposable HOME, fake op and a real terminal."""
import os
import pathlib
import pty
import secrets
import select
import subprocess
import tempfile
import termios
import time

root = pathlib.Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as tmp:
    home = pathlib.Path(tmp)
    token = home / ".config/1password/service-account-token"
    valid, invalid = secrets.token_hex(24), secrets.token_hex(24)
    env = dict(HOME=tmp, PATH=tmp + ":/usr/bin:/bin", EXPECTED=valid)
    op = home / "op"
    op.write_text("""#!/bin/sh
echo "$OP_SERVICE_ACCOUNT_TOKEN" >&2
if [ -n "$OUTAGE" ]; then echo "$OUTAGE" >&2; exit 1; fi
test "$*" = "vault get cli-access-only" &&
test "$OP_SERVICE_ACCOUNT_TOKEN" = "$EXPECTED"
""")
    op.chmod(0o700)

    def run(value=None, prompt=None, success=True, read_key=False, outage=None):
        script = """
set -ex
source common.sh
init_colors
prepare_service_account
test "$OP_SERVICE_ACCOUNT_TOKEN" = "$EXPECTED"
"""
        if read_key:
            script += 'provision_key "$HOME/key" op://fixture pem\n'
        child_env = env.copy()
        if value is not None:
            child_env["OP_SERVICE_ACCOUNT_TOKEN"] = value
        if outage:
            child_env["OUTAGE"] = outage
        master, slave = pty.openpty()
        try:
            with subprocess.Popen(
                ["/bin/bash", "-c", script], cwd=root, env=child_env,
                stdin=slave if prompt is not None or outage else subprocess.DEVNULL,
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            ) as child:
                output = b""
                if prompt is not None:
                    while not output.endswith(b": "):
                        assert select.select([child.stdout], [], [], 5)[0]
                        chunk = os.read(child.stdout.fileno(), 4096)
                        assert chunk
                        output += chunk
                    for _ in range(100):
                        if not termios.tcgetattr(slave)[3] & termios.ECHO:
                            break
                        time.sleep(.01)
                    else:
                        raise AssertionError("Terminal echo enabled")
                    os.write(master, prompt.encode() + b"\n")
                output += child.communicate(timeout=5)[0]
                assert all(x.encode() not in output for x in (valid, invalid))
                if outage:
                    assert b"Token preserved" in output and b"hidden input" not in output
                    assert outage.encode() not in output
                assert (child.returncode == 0) == success
        finally:
            os.close(master)
            os.close(slave)

    run(success=False)
    assert not token.exists()
    run(valid)
    assert token.read_text().strip() == valid
    assert token.stat().st_mode & 0o777 == 0o600
    assert token.parent.stat().st_mode & 0o777 == 0o700
    inode = token.stat().st_ino
    run()
    run(invalid)
    assert token.stat().st_ino == inode
    for error in ("DNS timeout", "HTTP 503", "unknown CLI failure"):
        run(success=False, outage=error)
        run(invalid, success=False, outage=error)
        assert token.stat().st_ino == inode and token.read_text().strip() == valid
    run(read_key=True, success=False)
    assert not (home / "key").exists()
    token.write_text(invalid)
    run(success=False)
    assert token.read_text() == invalid
    token.unlink()
    run(valid, success=False, outage="connection reset")
    run(prompt=invalid, success=False)
    run(prompt="", success=False)
    assert not token.exists()
    run(prompt=valid)
    assert token.read_text().strip() == valid
    loader = (root / "config/zshrc").read_text().rsplit("\n() {", 1)[1]
    result = subprocess.run(
        ["zsh", "-fxc", "() {" + loader + '\nset +x\n[[ "$OP_SERVICE_ACCOUNT_TOKEN" == "$EXPECTED" ]]'],
        env=env, capture_output=True,
    )
    assert result.returncode == 0
    assert valid.encode() not in result.stdout + result.stderr
    token.unlink()
    token.symlink_to(op)
    run(valid, success=False)
    print("PASS")
