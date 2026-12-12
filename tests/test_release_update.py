import importlib.machinery
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
loader = importlib.machinery.SourceFileLoader("release_update", str(ROOT / "helpers/release-update"))
spec = importlib.util.spec_from_loader(loader.name, loader)
updater = importlib.util.module_from_spec(spec)
loader.exec_module(updater)


class ReleaseUpdateTests(unittest.TestCase):
    def test_latest_requires_a_stable_version(self):
        with patch.object(updater, "get_metadata", return_value={
            "tag_name": "v0.10.3", "draft": False, "prerelease": False,
        }):
            self.assertEqual(updater.latest_version(), "0.10.3")
            self.assertGreater(updater.version_key("0.10.3"), updater.version_key("0.9.12"))
        with patch.object(updater, "get_metadata", return_value={
            "tag_name": "v0.10.3-rc.1", "draft": False, "prerelease": True,
        }):
            with self.assertRaises(ValueError):
                updater.latest_version()

    def test_installs_a_validated_commit_for_both_installation_types(self):
        for copied in (False, True):
            with self.subTest(copied=copied), tempfile.TemporaryDirectory() as directory:
                work = Path(directory)
                repo = work / "repo"
                repo.mkdir()
                updater.git(repo, "init", "-q")
                updater.git(repo, "config", "user.name", "Micro-Pandora Test")
                updater.git(repo, "config", "user.email", "test@example.invalid")
                helpers = repo / "helpers"
                helpers.mkdir()
                for name in ("install-copy", "pithosctl", "cava-run", "setup-deps"):
                    shutil.copy2(ROOT / "helpers" / name, helpers / name)

                self.commit_version(repo, "0.9.4")
                config = work / "config"
                plugin = config / "omarchy" / "plugins" / updater.PLUGIN_ID
                legacy_file = plugin.with_name("io.github.dankestrick.omapandora") / "local.qml"
                legacy_file.parent.mkdir(parents=True)
                legacy_file.write_text("// user customization\n")
                cache = work / "cache"
                cache_file = cache / "quickshell/qmlcache/other-plugin"
                cache_file.parent.mkdir(parents=True)
                cache_file.write_text("shared cache entry")
                env = {"XDG_CONFIG_HOME": str(config), "XDG_CACHE_HOME": str(cache)}
                with patch.dict(os.environ, env):
                    if copied:
                        subprocess.run([helpers / "install-copy", repo], check=True, capture_output=True)
                    else:
                        updater.git(work, "clone", "-q", str(repo), str(plugin))

                    commit = self.commit_version(repo, "0.10.0")
                    with (
                        patch.object(updater, "REPOSITORY", str(repo)),
                        patch.object(updater, "get_metadata", side_effect=AssertionError("Install must not look up the latest release or a tag")),
                    ):
                        with self.assertRaisesRegex(ValueError, "full commit SHA"):
                            updater.install_release(plugin, "0.10.0", "v0.10.0")
                        with self.assertRaisesRegex(ValueError, "requested release version"):
                            updater.install_release(plugin, "0.10.1", commit)
                        modified = plugin / "qml-0.9.4/Player.qml"
                        original = modified.read_text()
                        modified.write_text(original + "// user edit\n")
                        with self.assertRaises(ValueError):
                            updater.install_release(plugin, "0.10.0", commit)
                        self.assertEqual(updater.manifest_version(plugin), "0.9.4")
                        self.assertIn("user edit", modified.read_text())

                        modified.write_text(original)
                        if copied:
                            (plugin / ".omapandora-dev-install").unlink()
                            modified.write_text(original + "// synced customization\n")
                        updater.install_release(plugin, "0.10.0", commit)

                    self.assertEqual(updater.manifest_version(plugin), "0.10.0")
                    self.assertEqual(legacy_file.read_text(), "// user customization\n")
                    self.assertEqual(cache_file.read_text(), "shared cache entry")
                    self.assertTrue((plugin / "qml-0.10.0/Player.qml").exists())
                    self.assertFalse((plugin / "qml-0.9.4").exists())
                    self.assertEqual((plugin / ".git").is_dir(), not copied)
                    if copied:
                        backups = list(plugin.parent.glob(f".{updater.PLUGIN_ID}.old.*/plugin"))
                        self.assertEqual(len(backups), 1)
                        self.assertIn("synced customization",
                                      (backups[0] / "qml-0.9.4/Player.qml").read_text())
                        self.assertTrue((plugin / ".omapandora-dev-install").is_file())

    def test_setup_without_json_utility_or_playback_packages(self):
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            tools = work / "bin"
            tools.mkdir()
            for name in ("bash", "chmod", "cmp", "cp", "dirname", "find", "flock", "install",
                         "mkdir", "mktemp", "mv", "python3", "realpath", "rm", "sed", "sha256sum",
                         "sort", "xargs"):
                (tools / name).symlink_to(shutil.which(name))
            for name, code in (("omarchy", 0), ("omarchy-shell", 0), ("pacman", 1)):
                tool = tools / name
                tool.write_text(f"#!/bin/sh\nexit {code}\n")
                tool.chmod(0o755)
            config = work / "config"
            data = work / "data"
            env = {"HOME": str(work), "PATH": str(tools), "XDG_CONFIG_HOME": str(config),
                   "XDG_DATA_HOME": str(data)}
            result = subprocess.run([ROOT / "scripts/setup.sh"], env=env, text=True, capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertNotIn("command not found", result.stderr)
            self.assertIn("Full playback needs ffmpeg.", result.stderr)
            self.assertIn("finish playback setup", result.stderr)
            plugin = config / "omarchy/plugins" / updater.PLUGIN_ID
            self.assertEqual(updater.manifest_version(plugin), updater.manifest_version(ROOT))
            self.assertTrue((data / "applications/io.github.micro23.MicroPandora.desktop").is_file())

    def test_invalid_manifest_does_not_touch_destination(self):
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            source = work / "source"
            source.mkdir()
            config = work / "config"
            env = {**os.environ, "XDG_CONFIG_HOME": str(config)}
            manifest = {"id": updater.PLUGIN_ID, "version": "0.7.24",
                        "entryPoints": {"panel": "qml/Panel.qml"}}
            (source / "qml").mkdir()
            (source / "qml/Panel.qml").touch()
            for change in ({"id": "another.plugin"}, {"version": "0.7"},
                           {"entryPoints": {"panel": "qml/../Panel.qml"}},
                           {"entryPoints": {"panel": "qml/Missing.qml"}}):
                with self.subTest(change=change):
                    (source / "manifest.json").write_text(json.dumps({**manifest, **change}))
                    result = subprocess.run([ROOT / "helpers/install-copy", source], env=env,
                                            text=True, capture_output=True)
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn("manifest.json", result.stderr)
                    self.assertFalse(config.exists())

    def test_atomic_copy_keeps_a_concurrent_edit_and_survives_a_failed_exchange(self):
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            source = work / "source"
            source.mkdir()
            helpers = source / "helpers"
            helpers.mkdir()
            for name in ("install-copy", "pithosctl", "cava-run", "setup-deps"):
                shutil.copy2(ROOT / "helpers" / name, helpers / name)
            ui = source / "qml"
            ui.mkdir()
            (ui / "Panel.qml").write_text("import QtQuick\nItem {}\n")
            manifest = source / "manifest.json"
            original = {"id": updater.PLUGIN_ID, "version": "0.7.24", "entryPoints": {"panel": "qml/Panel.qml"}}
            manifest.write_text(json.dumps(original))
            config = work / "config"
            plugin = config / "omarchy" / "plugins" / updater.PLUGIN_ID
            env = {**os.environ, "XDG_CONFIG_HOME": str(config)}
            generated = helpers / "__pycache__"
            generated.mkdir()
            (generated / "native_pandora.pyc").write_bytes(b"cached bytecode")
            install = [helpers / "install-copy", source]
            subprocess.run(install, check=True, capture_output=True, env=env)
            self.assertFalse((plugin / "helpers/__pycache__").exists())
            manifest.write_text(json.dumps({**original, "version": "0.7.25"}))

            bin_dir = work / "bin"
            bin_dir.mkdir()
            move = bin_dir / "mv"
            real_move = shutil.which("mv")
            move.write_text(f"""#!/usr/bin/env bash
[[ "$1 $2 $3 $4" == '-T --exchange --no-copy --' ]] || exit 4
if [[ ${{FAIL_EXCHANGE:-}} ]]; then exit 5; fi
printf '// edit arrived during the exchange\\n' >> "$6/qml/Panel.qml"
exec "{real_move}" "$@"
""")
            move.chmod(0o755)
            env["PATH"] = f"{bin_dir}:{env['PATH']}"
            failed = subprocess.run(install, capture_output=True, env={**env, "FAIL_EXCHANGE": "1"})
            self.assertNotEqual(failed.returncode, 0)
            self.assertEqual(updater.manifest_version(plugin), "0.7.24")

            completed = subprocess.run(install, check=True, capture_output=True, text=True, env=env)
            backup = next(line.removeprefix("Kept the previous copy at ") for line in completed.stdout.splitlines()
                          if line.startswith("Kept the previous copy at "))
            self.assertEqual(updater.manifest_version(plugin), "0.7.25")
            self.assertEqual(updater.manifest_version(Path(backup)), "0.7.24")
            self.assertIn("edit arrived", (Path(backup) / "qml/Panel.qml").read_text())
            self.assertNotIn("edit arrived", (plugin / "qml/Panel.qml").read_text())

    def commit_version(self, repo, version):
        existing = next(repo.glob("qml-*"), None)
        if existing:
            shutil.rmtree(existing)
        ui = repo / f"qml-{version}"
        ui.mkdir()
        (ui / "Player.qml").write_text("import QtQuick\nItem {}\n")
        (repo / "manifest.json").write_text(json.dumps({
            "schemaVersion": 1,
            "id": updater.PLUGIN_ID,
            "version": version,
            "name": "Micro-Pandora Test",
            "author": "Micro-Pandora",
            "description": "Test player",
            "kinds": ["panel"],
            "entryPoints": {"panel": f"qml-{version}/Player.qml"},
        }))
        updater.git(repo, "add", "-A")
        updater.git(repo, "commit", "-qm", version)
        return updater.git(repo, "rev-parse", "HEAD").decode().strip()
