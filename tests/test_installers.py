import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile
import unittest


REPO = Path(__file__).resolve().parents[1]


class InstallerTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.bin = self.root / "bin"
        self.opt = self.root / "opt"
        self.local = self.root / "local"
        self.config = self.root / "custom config"
        for path in (self.bin, self.opt, self.local, self.root / "home"):
            path.mkdir()

        # Redirect system destinations in a disposable checkout.
        for component in ("nvim", "yazi", "lib"):
            dest = self.root / component
            shutil.copytree(REPO / component, dest)
            script = dest / "install.sh"
            if script.exists():
                script.write_text(script.read_text().replace("/opt", str(self.opt))
                                  .replace("/usr/local/bin", str(self.local)))

        self.env = dict(PATH=f"{self.bin}:/usr/bin:/bin", HOME=str(self.root / "home"),
                        XDG_CONFIG_HOME=str(self.config), ARCH="x86_64",
                        FIXTURE=str(self.root / "archive"))
        for name in "apt-get pacman ya yazi fd rg fzf zoxide jq pdftotext glow".split():
            self.stub(name, "exit 0")
        self.stub("sudo", 'exec "$@"')
        self.stub("uname", 'echo "$ARCH"')
        self.stub("curl", 'case "$2" in */nvim-linux-"$ASSET".tar.gz) cp "$FIXTURE" "$4" ;; *) exit 1 ;; esac')
        self.env["ASSET"] = "x86_64"

    def stub(self, name, body):
        script = self.bin / name
        script.write_text("#!/bin/sh\n" + body + "\n")
        script.chmod(0o755)

    def install(self, component):
        return subprocess.run([self.root / component / "install.sh"], env=self.env,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)

    def archive(self, arch):
        binary = self.root / "fixture-nvim"
        binary.write_text("#!/bin/sh\necho NVIM-test\n")
        binary.chmod(0o755)
        with tarfile.open(self.env["FIXTURE"], "w:gz") as tar:
            tar.add(binary, arcname=f"nvim-linux-{arch}/bin/nvim")

    def test_corrupt_update_preserves_existing_binary(self):
        old = self.opt / "nvim-linux-x86_64/bin/nvim"
        old.parent.mkdir(parents=True)
        old.write_text("#!/bin/sh\necho old\n")
        old.chmod(0o755)
        active = self.local / "nvim"
        active.symlink_to(old)
        Path(self.env["FIXTURE"]).write_bytes(b"damaged")
        self.assertNotEqual(self.install("nvim").returncode, 0)
        self.assertTrue(active.is_file(), "active Neovim disappeared")
        self.assertEqual(subprocess.check_output([active], text=True).strip(), "old")

    def test_arm64_release_and_xdg_config(self):
        self.env.update(ARCH="aarch64", ASSET="arm64")
        self.archive("arm64")
        for _ in range(2):
            result = self.install("nvim")
            self.assertEqual(result.returncode, 0, result.stdout)
            self.assertEqual((self.config / "nvim").resolve(), self.root / "nvim")

    def test_default_config_directory(self):
        del self.env["XDG_CONFIG_HOME"]
        self.archive("x86_64")
        for component in ("nvim", "yazi"):
            with self.subTest(component=component):
                result = self.install(component)
                self.assertEqual(result.returncode, 0, result.stdout)
                link = self.root / "home/.config" / component
                self.assertEqual(link.resolve(), self.root / component)

    def test_unknown_arch_stops_before_packages(self):
        self.env["ARCH"] = "riscv64"
        marker = self.root / "sudo-called"
        self.stub("sudo", f"touch '{marker}'; exit 1")
        self.assertNotEqual(self.install("nvim").returncode, 0)
        self.assertFalse(marker.exists())

    def test_yazi_uses_xdg_config(self):
        result = self.install("yazi")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertEqual((self.config / "yazi").resolve(), self.root / "yazi")
