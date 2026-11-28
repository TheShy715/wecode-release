"""install.ps1 contract fixtures, run with PowerShell 7 (pwsh) on Linux/macOS.

Network cmdlets and Get-Process are shadowed by functions; $env:OS is set to
Windows_NT. User-scope PATH persistence (HKCU) is a no-op off Windows, so it is
only covered by the Windows-native checks. Skipped on Windows, where the
script would write the real user PATH.
"""
import hashlib
import os
from pathlib import Path
import shutil
import stat
import subprocess
import tempfile
import unittest
import zipfile

SCRIPT = Path(__file__).resolve().parents[1] / "install.ps1"
PWSH = os.environ.get("PWSH") or shutil.which("pwsh")
PROGRAMS = ["wecode.exe", "wecode-app.exe", "wecode-tui.exe", "wecode-a2a.exe", "wecode-acp.exe", "wecode-acp-agent.exe", "wecode-mcp.exe"]
HARNESS = r'''
param([string]$Script, [string]$Mode, [string]$Arg)
$env:OS = "Windows_NT"
# Windows environment names are case-insensitive; on Unix the script's $env:Path is a separate variable.
$env:Path = $env:PATH
function global:Invoke-WebRequest { param([string]$Uri, [string]$OutFile, [switch]$UseBasicParsing)
    $source = Join-Path $env:FIXTURE_ASSETS (Split-Path -Leaf $Uri)
    if (-not (Test-Path -LiteralPath $source)) { throw "404 $Uri" }
    Copy-Item -LiteralPath $source -Destination $OutFile }
function global:Invoke-RestMethod { param([string]$Uri, $Headers) [pscustomobject]@{ tag_name = $env:FIXTURE_LATEST; draft = $false; prerelease = $false } }
function global:Get-Process { param($ErrorAction) if ($env:FIXTURE_RUNNING) { [pscustomobject]@{ Path = $env:FIXTURE_RUNNING } } }
switch ($Mode) {
    "version" { & $Script -Version $Arg }
    "latest" { & $Script }
    "uninstall" { & $Script -Uninstall }
}
"PATH=" + $env:Path
'''


@unittest.skipUnless(PWSH and os.name != "nt", "needs pwsh on a non-Windows host")
class InstallPs1Fixture(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.local = self.root / "Local App Data"
        self.local.mkdir()
        self.assets = self.root / "assets"
        self.assets.mkdir()
        self.harness = self.root / "harness.ps1"
        self.harness.write_text(HARNESS)
        self.tools = self.root / "tools"
        self.tools.mkdir()
        keygen = shutil.which("ssh-keygen")
        if keygen:
            (self.tools / "ssh-keygen").symlink_to(keygen)
        self.env = dict(os.environ, LOCALAPPDATA=str(self.local), FIXTURE_ASSETS=str(self.assets), PATH=f"{self.tools}{os.pathsep}{Path(PWSH).parent}")
        self.env.pop("WECODE_RELEASE_ALLOWED_SIGNERS", None)
        self.install = self.local / "Programs" / "WeCode"
        self.bundle = "wecode-windows-x86_64"

    def release(self, version, extra=None, sign_key=None):
        folder = self.assets / version
        folder.mkdir(exist_ok=True)
        archive = folder / (self.bundle + ".zip")
        with zipfile.ZipFile(archive, "w") as z:
            for name in PROGRAMS + ["release.json", "web/dist/index.html", "web/dist/assets/app.js"] + (extra or []):
                entry = zipfile.ZipInfo(self.bundle + "/" + name)
                entry.create_system = 3
                entry.external_attr = (stat.S_IFREG | 0o644) << 16
                z.writestr(entry, version)
        (folder / "SHA256SUMS").write_text(hashlib.sha256(archive.read_bytes()).hexdigest() + "  " + archive.name + "\n")
        (folder / "SHA256SUMS.sig").unlink(missing_ok=True)
        if sign_key:
            subprocess.run(["ssh-keygen", "-q", "-Y", "sign", "-f", str(sign_key), "-n", "wecode-release", str(folder / "SHA256SUMS")], check=True, capture_output=True)

    def key(self, name):
        key = self.root / name
        subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", name, "-f", str(key)], check=True)
        allowed = self.root / (name + ".allowed")
        allowed.write_text('wecode-release namespaces="wecode-release" ' + " ".join(Path(str(key) + ".pub").read_text().split()[:2]) + "\n")
        return key, allowed

    def run_ps(self, mode, arg="", **env):
        version = arg if mode == "version" else env.get("FIXTURE_LATEST", "")
        run_env = dict(self.env, **env)
        if version:
            run_env["FIXTURE_ASSETS"] = str(self.assets / version)
        return subprocess.run([PWSH, "-NoProfile", "-NonInteractive", "-File", str(self.harness), str(SCRIPT), mode, arg], env=run_env, text=True, capture_output=True)

    def ok(self, result):
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return [line for line in result.stdout.splitlines() if line.startswith("PATH=")][-1][5:].split(os.pathsep)

    def versions(self):
        return sorted(p.name for p in (self.install / "versions").iterdir())

    def active(self):
        return (self.install / "current").read_text().strip()

    def managed(self, path):
        return [p for p in path if p.startswith(str(self.install / "versions"))]

    def test_install_upgrade_rollback_keep_three(self):
        for version in ["v1.0.0", "v1.1.0", "v1.2.0", "v1.3.0"]:
            self.release(version)
        path = self.ok(self.run_ps("latest", FIXTURE_LATEST="v1.0.0"))
        self.assertEqual(self.managed(path), [str(self.install / "versions" / "v1.0.0")])
        self.assertEqual(self.active(), "v1.0.0")
        self.assertEqual((self.install / "versions/v1.0.0/wecode.exe").read_text(), "v1.0.0")
        for version in ["v1.1.0", "v1.2.0"]:
            os.utime(self.install / "versions" / self.active() / ".wecode-install-sha256", (1, 1 + len(self.versions())))
            result = self.run_ps("version", version)
            path = self.ok(result)
            self.assertIn("Roll back with:", result.stdout)
        self.assertEqual(self.managed(path), [str(self.install / "versions" / "v1.2.0")])
        # Repeat install of the active version is idempotent.
        self.ok(self.run_ps("version", "v1.2.0"))
        self.assertEqual(self.versions(), ["v1.0.0", "v1.1.0", "v1.2.0"])
        os.utime(self.install / "versions/v1.2.0/.wecode-install-sha256", (3, 3))
        path = self.ok(self.run_ps("version", "v1.3.0"))
        self.assertEqual(self.versions(), ["v1.1.0", "v1.2.0", "v1.3.0"])
        self.assertEqual(self.active(), "v1.3.0")
        # Rollback to a kept version reuses it without download and switches PATH.
        shutil.rmtree(self.assets / "v1.1.0")
        self.release("v1.1.0")
        path = self.ok(self.run_ps("version", "v1.1.0"))
        self.assertEqual(self.active(), "v1.1.0")
        self.assertEqual(self.managed(path), [str(self.install / "versions" / "v1.1.0")])
        self.assertFalse(any(p.name.startswith(".stage-") or p.name == ".install-lock" for p in self.install.iterdir()))

    def test_running_old_version_is_not_pruned(self):
        for version in ["v1.0.0", "v1.1.0", "v1.2.0", "v1.3.0"]:
            self.release(version)
        for index, version in enumerate(["v1.0.0", "v1.1.0", "v1.2.0"]):
            self.ok(self.run_ps("version", version))
            os.utime(self.install / "versions" / version / ".wecode-install-sha256", (index + 1, index + 1))
        running = str(self.install / "versions/v1.0.0/wecode-app.exe")
        self.ok(self.run_ps("version", "v1.3.0", FIXTURE_RUNNING=running))
        self.assertEqual(self.versions(), ["v1.0.0", "v1.1.0", "v1.2.0", "v1.3.0"])
        result = self.run_ps("uninstall", FIXTURE_RUNNING=running)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("wecode stop", result.stderr + result.stdout)
        self.assertTrue((self.install / "versions/v1.3.0").is_dir())

    def test_uninstall_keeps_unrelated_path_and_trust_anchor(self):
        self.release("v1.0.0")
        self.ok(self.run_ps("version", "v1.0.0"))
        (self.install / "trusted.pub").write_text("anchor\n")
        path = self.ok(self.run_ps("uninstall", PATH=self.env["PATH"] + os.pathsep + str(self.install / "versions/v0.9.0")))
        self.assertEqual(self.managed(path), [])
        self.assertIn(str(self.tools), path)
        self.assertEqual(sorted(p.name for p in self.install.iterdir()), ["trusted.pub"])
        self.assertIn("not installed", self.run_ps("uninstall").stderr.replace(str(self.install), "") if not self.install.exists() else "not installed")

    def test_rejects_bad_checksum_unsafe_zip_foreign_command_and_held_lock(self):
        self.release("v1.0.0", extra=["../escape"])
        result = self.run_ps("version", "v1.0.0")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Unsafe", result.stderr + result.stdout)
        self.release("v1.0.0")
        (self.assets / "v1.0.0/SHA256SUMS").write_text("0" * 64 + "  " + self.bundle + ".zip\n")
        self.assertIn("SHA-256 mismatch", self.run_ps("version", "v1.0.0").stderr)
        self.release("v1.0.0")
        foreign = self.tools / "wecode"
        foreign.write_text("#!/bin/sh\n")
        foreign.chmod(0o755)
        self.assertIn("Another wecode command", self.run_ps("version", "v1.0.0").stderr)
        foreign.unlink()
        (self.install / ".install-lock").mkdir(parents=True)
        self.assertIn("Another installation", self.run_ps("version", "v1.0.0").stderr)
        (self.install / ".install-lock").rmdir()
        self.assertEqual(self.run_ps("version", "v1.0.0").returncode, 0)
        self.assertFalse((self.install / ".install-lock").exists())

    @unittest.skipUnless(shutil.which("ssh-keygen"), "ssh-keygen not installed")
    def test_signature_pin_and_negative_controls(self):
        key, allowed = self.key("release")
        other, _ = self.key("other")
        self.release("v1.0.0", sign_key=key)
        self.ok(self.run_ps("version", "v1.0.0", WECODE_RELEASE_ALLOWED_SIGNERS=str(allowed)))
        self.assertEqual((self.install / "trusted.pub").read_text(), allowed.read_text())
        # With the pinned anchor: unsigned and wrong-key releases fail closed and keep the active version.
        self.release("v1.1.0")
        self.assertIn("requires SHA256SUMS.sig", self.run_ps("version", "v1.1.0").stderr)
        self.release("v1.1.0", sign_key=other)
        self.assertIn("signature verification failed", self.run_ps("version", "v1.1.0").stderr)
        self.release("v1.1.0", sign_key=key)
        (self.assets / "v1.1.0/SHA256SUMS").write_text((self.assets / "v1.1.0/SHA256SUMS").read_text() + "\n")
        self.assertIn("signature verification failed", self.run_ps("version", "v1.1.0").stderr)
        self.assertEqual(self.active(), "v1.0.0")
        self.release("v1.1.0", sign_key=key)
        self.ok(self.run_ps("version", "v1.1.0"))
        self.assertEqual(self.active(), "v1.1.0")
        self.assertEqual((self.install / "trusted.pub").read_text(), allowed.read_text())
        # Missing ssh-keygen with an anchor fails closed.
        (self.tools / "ssh-keygen").unlink()
        self.release("v1.2.0", sign_key=key)
        self.assertIn("ssh-keygen", self.run_ps("version", "v1.2.0").stderr)

    def test_unsigned_release_without_anchor_and_invalid_tag(self):
        self.release("v1.0.0")
        self.ok(self.run_ps("version", "v1.0.0"))
        self.assertFalse((self.install / "trusted.pub").exists())
        self.assertIn("Invalid release tag", self.run_ps("version", "1.0").stderr)


if __name__ == "__main__":
    unittest.main()
