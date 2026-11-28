import hashlib
import os
from pathlib import Path
import platform
import shutil
import stat
import subprocess
import tempfile
import unittest
import zipfile

SCRIPT = Path(__file__).resolve().parents[1] / "install.sh"

@unittest.skipUnless(platform.system() in ("Linux", "Darwin"), "Unix installer fixture")
class InstallFixture(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.home = self.root / "home"
        self.home.mkdir()
        tools = self.root / "tools"
        tools.mkdir()
        self.assets = self.root / "assets"
        self.assets.mkdir()
        os_name = {"Linux":"linux","Darwin":"macos"}[platform.system()]
        arch = {"aarch64":"arm64","amd64":"x86_64"}.get(platform.machine().lower(),platform.machine().lower())
        if os_name == "macos" and subprocess.run(["sysctl","-in","sysctl.proc_translated"],capture_output=True,text=True).stdout.strip() == "1":
            arch = "arm64"
        self.bundle = f"wecode-{os_name}-{arch}"
        self.zip = self.assets / (self.bundle + ".zip")
        for name in "unzip awk grep cmp mktemp uname getconf sysctl mkdir rm rmdir cat mv cp chmod ln sha256sum shasum basename sed ls ps sort head tr ssh-keygen".split():
            path = shutil.which(name)
            if path:
                (tools/name).symlink_to(path)
        self.env = dict(os.environ,HOME=str(self.home),PATH=str(tools),FIXTURE_ASSETS=str(self.assets))
        curl = tools / "curl"
        curl.write_text('#!/bin/sh\nout=\nwhile [ "$#" -gt 1 ]; do\n  if [ "$1" = "-o" ]; then out=$2; shift 2; else shift; fi\ndone\ncp "$FIXTURE_ASSETS/$(basename "$1")" "$out"\n')
        curl.chmod(0o755)

    def make_zip(self, unsafe=False, symlink=False):
        with zipfile.ZipFile(self.zip,"w") as z:
            names = ["wecode","wecode-app","wecode-tui","wecode-a2a","wecode-acp","wecode-acp-agent","wecode-mcp","wecode-process-supervisor","release.json","web/dist/index.html","web/dist/assets/example.js"]
            if unsafe:
                names.append("../escaped")
            if symlink:
                names.append("escape-link")
            for name in names:
                entry = zipfile.ZipInfo(self.bundle+"/"+name)
                entry.create_system = 3
                entry.external_attr = ((stat.S_IFLNK if name=="escape-link" else stat.S_IFREG) | 0o755) << 16
                script = "#!/bin/sh\nif [ \"$1\" = --version ]; then echo wecode 0.0.0-dev; else echo \"$0\"; fi\n"
                z.writestr(entry, script if "/" not in name and name != "release.json" else "{}")
        self.write_sum()

    def write_sum(self, bad=False):
        digest = "0"*64 if bad else hashlib.sha256(self.zip.read_bytes()).hexdigest()
        (self.assets/"SHA256SUMS").write_text(digest+"  "+self.zip.name+"\n")

    def run_install(self, version="v1.2.3"):
        return subprocess.run(["/bin/sh",str(SCRIPT),"--version",version],env=self.env,text=True,capture_output=True)

    def run_script(self, *args):
        return subprocess.run(["/bin/sh",str(SCRIPT),*args],env=self.env,text=True,capture_output=True)

    def active(self):
        return (self.home/".local/opt/wecode/current").read_text().strip()

    def versions(self):
        return sorted(p.name for p in (self.home/".local/opt/wecode/versions").iterdir())

    def launched(self):
        result = subprocess.run([str(self.home/".local/bin/wecode"),"arg"],env=self.env,text=True,capture_output=True)
        self.assertEqual(result.returncode,0,result.stderr)
        return result.stdout.strip()

    def test_success_and_repeat(self):
        self.make_zip()
        for _ in range(2):
            result = self.run_install()
            self.assertEqual(result.returncode,0,result.stdout+result.stderr)
        self.assertTrue((self.home/".local/bin/wecode").is_file())
        self.assertTrue(self.launched().endswith("/versions/v1.2.3/wecode"))

    def test_update_switches_and_rolls_back_without_touching_user_data(self):
        self.make_zip()
        data = self.home/".wecode/config.json"
        data.parent.mkdir()
        data.write_text("user configuration")
        self.assertEqual(self.run_install("v1.2.3").returncode,0)
        updated = self.run_install("v1.2.4")
        self.assertEqual(updated.returncode,0,updated.stdout+updated.stderr)
        self.assertIn("Switched WeCode v1.2.3 -> v1.2.4",updated.stdout)
        self.assertEqual(self.active(),"v1.2.4")
        self.assertTrue(self.launched().endswith("/versions/v1.2.4/wecode"))
        back = self.run_install("v1.2.3")
        self.assertEqual(back.returncode,0,back.stdout+back.stderr)
        self.assertEqual(self.active(),"v1.2.3")
        self.assertTrue(self.launched().endswith("/versions/v1.2.3/wecode"))
        self.assertEqual(self.versions(),["v1.2.3","v1.2.4"])
        self.assertEqual(data.read_text(),"user configuration")

    def test_failed_update_keeps_the_active_version(self):
        self.make_zip()
        self.assertEqual(self.run_install("v1.2.3").returncode,0)
        self.write_sum(bad=True)
        failed = self.run_install("v1.2.4")
        self.assertNotEqual(failed.returncode,0)
        self.assertEqual(self.active(),"v1.2.3")
        self.assertEqual(self.versions(),["v1.2.3"])
        self.assertTrue(self.launched().endswith("/versions/v1.2.3/wecode"))

    def test_three_versions_are_kept_locally(self):
        self.make_zip()
        for number in range(1,6):
            self.assertEqual(self.run_install(f"v1.2.{number}").returncode,0)
            os.utime(self.home/f".local/opt/wecode/versions/v1.2.{number}/.wecode-install-sha256",(1000+number,1000+number))
        self.assertEqual(self.versions(),["v1.2.3","v1.2.4","v1.2.5"])
        self.assertEqual(self.active(),"v1.2.5")


    def test_version_reports_the_active_release_tag(self):
        self.make_zip()
        self.assertEqual(self.run_install("v1.2.3").returncode, 0)
        result = subprocess.run([str(self.home/".local/bin/wecode"), "--version"], env=self.env, text=True, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "wecode 1.2.3")
        self.assertEqual(self.run_install("v1.2.4").returncode, 0)
        result = subprocess.run([str(self.home/".local/bin/wecode"), "--version"], env=self.env, text=True, capture_output=True)
        self.assertEqual(result.stdout.strip(), "wecode 1.2.4")
        self.assertEqual(self.launched().endswith("/versions/v1.2.4/wecode"), True)

    def test_previous_pinned_entry_is_upgraded(self):
        self.make_zip()
        entry = self.home/".local/bin/wecode"
        entry.parent.mkdir(parents=True)
        entry.write_text('#!/bin/sh\n# WeCode installer managed entry v1\nexec "$HOME/.local/opt/wecode/versions/v1.0.0/wecode" "$@"\n')
        entry.chmod(0o755)
        self.assertEqual(self.run_install("v1.2.3").returncode,0)
        self.assertTrue(self.launched().endswith("/versions/v1.2.3/wecode"))

    def test_uninstall_removes_program_and_keeps_data(self):
        self.make_zip()
        data = self.home/".wecode/config.json"
        data.parent.mkdir()
        data.write_text("user configuration")
        self.assertEqual(self.run_install().returncode,0)
        removed = self.run_script("--uninstall")
        self.assertEqual(removed.returncode,0,removed.stdout+removed.stderr)
        self.assertFalse((self.home/".local/bin/wecode").exists())
        self.assertFalse((self.home/".local/opt/wecode").exists())
        self.assertEqual(data.read_text(),"user configuration")

    def test_uninstall_leaves_an_unrelated_command(self):
        self.make_zip()
        self.assertEqual(self.run_install().returncode,0)
        entry = self.home/".local/bin/wecode"
        entry.write_text("unrelated")
        removed = self.run_script("--uninstall")
        self.assertEqual(removed.returncode,0)
        self.assertEqual(entry.read_text(),"unrelated")

    def test_checksum_mismatch(self):
        self.make_zip()
        self.write_sum(bad=True)
        result = self.run_install()
        self.assertNotEqual(result.returncode,0)
        self.assertIn("SHA-256 mismatch",result.stderr)
        self.assertFalse((self.home/".local/bin/wecode").exists())

    def test_traversal(self):
        self.make_zip(unsafe=True)
        result = self.run_install()
        self.assertNotEqual(result.returncode,0)
        self.assertIn("Unsafe",result.stderr)
        self.assertFalse((self.home/".local/bin/wecode").exists())

    def test_symlink(self):
        self.make_zip(symlink=True)
        result = self.run_install()
        self.assertNotEqual(result.returncode,0)
        self.assertIn("non-regular",result.stderr)

    def test_unrelated_command_preserved(self):
        self.make_zip()
        entry = self.home/".local/bin/wecode"
        entry.parent.mkdir(parents=True)
        entry.write_text("unrelated")
        result = self.run_install()
        self.assertNotEqual(result.returncode,0)
        self.assertEqual(entry.read_text(),"unrelated")
    def sign_sums(self, key_dir=None):
        key_dir = Path(key_dir or (self.root / "signkey"))
        key_dir.mkdir(parents=True, exist_ok=True)
        key = key_dir / "id_ed25519"
        if not key.exists():
            subprocess.run(
                ["ssh-keygen", "-t", "ed25519", "-f", str(key), "-N", "", "-C", "wecode-release-test", "-q"],
                check=True,
            )
        sums = self.assets / "SHA256SUMS"
        sig = self.assets / "SHA256SUMS.sig"
        if sig.exists():
            sig.unlink()
        subprocess.run(
            ["ssh-keygen", "-Y", "sign", "-f", str(key), "-n", "wecode-release", str(sums)],
            check=True, capture_output=True, text=True,
        )
        parts = key.with_suffix(".pub").read_text().split()
        allowed = key_dir / "allowed_signers"
        allowed.write_text(f'wecode-release namespaces="wecode-release" {parts[0]} {parts[1]}\n')
        self.env["WECODE_RELEASE_ALLOWED_SIGNERS"] = str(allowed)
        return allowed

    def test_signed_checksums_install_and_pin_the_trust_anchor(self):
        self.make_zip()
        self.sign_sums()
        result = self.run_install()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        trusted = self.home / ".local/opt/wecode/trusted.pub"
        self.assertTrue(trusted.is_file())
        self.assertTrue(self.launched().endswith("/versions/v1.2.3/wecode"))

    def test_tampered_signed_checksums_are_rejected(self):
        self.make_zip()
        self.sign_sums()
        self.write_sum(bad=True)
        result = self.run_install()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("signature verification failed", result.stderr)
        self.assertFalse((self.home / ".local/bin/wecode").exists())

    def test_trusted_anchor_rejects_an_unsigned_release(self):
        self.make_zip()
        self.sign_sums()
        self.assertEqual(self.run_install("v1.2.3").returncode, 0)
        (self.assets / "SHA256SUMS.sig").unlink()
        failed = self.run_install("v1.2.4")
        self.assertNotEqual(failed.returncode, 0)
        self.assertIn("unsigned", failed.stderr)
        self.assertEqual(self.active(), "v1.2.3")

    def test_unsigned_release_without_a_trust_anchor_still_installs(self):
        self.make_zip()
        result = self.run_install()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertFalse((self.home / ".local/opt/wecode/trusted.pub").exists())


    def test_concurrent_install_is_refused_and_keeps_the_active_version(self):
        self.make_zip()
        self.assertEqual(self.run_install("v1.2.3").returncode, 0)
        lock = self.home/".local/opt/wecode/.install-lock"
        self.assertFalse(lock.exists())
        lock.mkdir()
        blocked = self.run_install("v1.2.4")
        self.assertNotEqual(blocked.returncode, 0)
        self.assertIn("Another installation", blocked.stderr)
        self.assertTrue(lock.is_dir())
        self.assertEqual(self.active(), "v1.2.3")
        self.assertEqual(self.versions(), ["v1.2.3"])
        lock.rmdir()
        self.assertEqual(self.run_install("v1.2.4").returncode, 0)
        self.assertFalse(lock.exists())



if __name__ == "__main__":
    unittest.main()
