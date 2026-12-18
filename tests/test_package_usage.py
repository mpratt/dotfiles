import importlib.machinery
import importlib.util
import pathlib
import sys
import unittest

sys.dont_write_bytecode = True
SCRIPT = pathlib.Path(__file__).resolve().parent.parent / "bin" / "package-usage"
loader = importlib.machinery.SourceFileLoader("package_usage", str(SCRIPT))
spec = importlib.util.spec_from_loader("package_usage", loader)
package_usage = importlib.util.module_from_spec(spec)
loader.exec_module(package_usage)

Package = package_usage.Package
Session = package_usage.Session
Tool = package_usage.Tool

DAY = 86400
NOW = 1_000 * DAY


def package(name, **fields):
    defaults = {
        "groups": [],
        "required_by": [],
        "optional_for": [],
        "installed_at": NOW - 400 * DAY,
        "programs": 1,
        "desktop_files": 0,
        "fonts": False,
        "last_used": None,
        "evidence": "",
        "hardware": "",
        "service": "",
    }
    defaults.update(fields)
    return Package(name=name, **defaults)


class FakeResolver:
    def __init__(self, dependencies=None, metas=None):
        self.tree = dependencies or {}
        self.metas = metas or {}

    def dependencies(self, name):
        return set(self.tree.get(name, set()))

    def meta_package(self, group):
        return self.metas.get(group)


def plan(packages, sessions=(), resolver=None, suggestions=(), required=(), days=180):
    return package_usage.plan(
        packages, list(sessions), resolver or FakeResolver(), list(suggestions), list(required), days, NOW
    )


class ParsingTest(unittest.TestCase):
    def test_reads_pacman_info_blocks(self):
        text = (
            "Name            : vlc\n"
            "Groups          : None\n"
            "Required By     : vlc-plugin-ffmpeg\n"
            "                  vlc-plugins-all\n"
            "Optional For    : None\n"
            "Install Date    : Mon Jun 22 21:42:29 2026\n"
            "\n"
            "Name            : xfwm4\n"
            "Groups          : xfce4\n"
            "Required By     : None\n"
            "Optional For    : None\n"
            "Install Date    : Sat Dec 27 21:33:00 2025\n"
        )
        info = package_usage.parse_package_info(text)
        self.assertEqual(info["vlc"]["Required By"], ["vlc-plugin-ffmpeg", "vlc-plugins-all"])
        self.assertEqual(info["xfwm4"]["Groups"], ["xfce4"])
        self.assertEqual(info["xfwm4"]["Optional For"], [])
        self.assertGreater(info["vlc"]["Install Date"], info["xfwm4"]["Install Date"])

    def test_reads_commands_from_timestamped_history(self):
        lines = ["#100\n", "sudo vim /etc/hosts | grep x && FOO=1 make\n", "#200\n", "vim notes\n"]
        last_used = package_usage.parse_bash_history(lines)
        self.assertEqual(last_used["vim"], 200)
        self.assertEqual(last_used["grep"], 100)
        self.assertEqual(last_used["make"], 100)
        self.assertNotIn("sudo", last_used)
        self.assertNotIn("FOO=1", last_used)

    def test_reads_module_names_from_dkms_config(self):
        text = 'PACKAGE_NAME="rtl8812au"\nBUILT_MODULE_NAME[0]="88XXau"\nBUILT_MODULE_NAME[1]=nvidia-drm\n'
        self.assertEqual(package_usage.parse_dkms_modules(text), {"88XXau", "nvidia_drm"})


class PlanTest(unittest.TestCase):
    def verdict(self, result, name):
        return result.verdicts[name][0]

    def test_sorts_recently_used_programs_into_apps_and_command_line(self):
        result = plan([
            package("vlc", desktop_files=1, last_used=NOW - 3 * DAY),
            package("htop", last_used=NOW - 10 * DAY),
        ])
        self.assertEqual(result.sections["Apps"], ["vlc"])
        self.assertEqual(result.sections["Command line"], ["htop"])

    def test_drops_programs_last_used_before_the_window(self):
        result = plan([package("remmina", desktop_files=1, last_used=NOW - 400 * DAY)])
        self.assertEqual(self.verdict(result, "remmina"), "unused")
        self.assertNotIn("remmina", result.kept())

    def test_drops_programs_never_used_since_an_old_install(self):
        result = plan([package("zoom", installed_at=NOW - 300 * DAY)])
        self.assertEqual(self.verdict(result, "zoom"), "unused")

    def test_marks_programs_unknown_when_upgraded_inside_the_window(self):
        result = plan([package("gimp", desktop_files=1, installed_at=NOW - 38 * DAY)])
        self.assertEqual(self.verdict(result, "gimp"), "unknown")
        self.assertEqual(result.unknown, ["gimp"])
        self.assertNotIn("gimp", result.kept())

    def test_keeps_services_hardware_system_and_fonts_without_usage(self):
        result = plan([
            package("cronie", service="cronie.service"),
            package("hplip", hardware="printer backend hp"),
            package("linux-zen", programs=0),
            package("ttf-dejavu", programs=0, fonts=True),
        ])
        self.assertEqual(result.sections["System"], ["cronie", "linux-zen"])
        self.assertEqual(result.sections["Hardware"], ["hplip"])
        self.assertEqual(result.sections["Fonts"], ["ttf-dejavu"])

    def test_keeps_kernel_headers_only_with_their_kernel(self):
        result = plan([
            package("linux-zen", programs=0),
            package("linux-zen-headers", programs=0),
            package("linux-lts-headers", programs=0),
        ])
        self.assertEqual(result.sections["System"], ["linux-zen", "linux-zen-headers"])
        self.assertEqual(self.verdict(result, "linux-lts-headers"), "leftover")

    def test_drops_unused_dependencies_and_leftover_libraries(self):
        result = plan([
            package("tumbler", programs=0, required_by=["thunar"]),
            package("libmcrypt", programs=0),
        ])
        self.assertEqual(self.verdict(result, "tumbler"), "dependency")
        self.assertEqual(self.verdict(result, "libmcrypt"), "leftover")

    def test_keeps_plugins_only_for_kept_programs(self):
        result = plan([
            package("kmail", desktop_files=1, last_used=NOW),
            package("kdepim-addons", programs=0, optional_for=["kmail"]),
            package("openttd-opengfx", programs=0, optional_for=["openttd"]),
        ])
        self.assertEqual(result.sections["Plugins"], ["kdepim-addons"])
        self.assertEqual(self.verdict(result, "openttd-opengfx"), "leftover")

    def test_prunes_entries_another_entry_installs(self):
        resolver = FakeResolver({"composer": {"php"}, "a": {"b"}, "b": {"a"}})
        result = plan([
            package("composer", last_used=NOW),
            package("php", last_used=NOW),
            package("a", last_used=NOW),
            package("b", last_used=NOW),
        ], resolver=resolver)
        self.assertEqual(self.verdict(result, "php"), "covered")
        self.assertEqual(result.sections["Command line"], ["a", "b", "composer"])

    def test_collapses_a_used_desktop_session_into_its_meta_package(self):
        resolver = FakeResolver({"plasma-meta": {"bluedevil", "plasma-workspace"}}, {"plasma": "plasma-meta"})
        result = plan(
            [package("bluedevil", groups=["plasma"], last_used=NOW)],
            sessions=[Session("plasma-workspace", ["plasma"], NOW)],
            resolver=resolver,
        )
        self.assertEqual(result.sections["Desktop"], ["plasma-meta"])
        self.assertEqual(self.verdict(result, "bluedevil"), "covered")

    def test_uses_the_group_name_when_a_desktop_has_no_meta_package(self):
        resolver = FakeResolver({"xfce4": {"xfwm4", "xfce4-session"}})
        result = plan(
            [package("xfwm4", groups=["xfce4"], last_used=NOW - 38 * DAY)],
            sessions=[Session("xfce4-session", ["xfce4"], NOW - 38 * DAY), Session("old-wm", [], NOW - 400 * DAY)],
            resolver=resolver,
        )
        self.assertEqual(result.sections["Desktop"], ["xfce4"])
        self.assertEqual(self.verdict(result, "xfwm4"), "covered")

    def test_adds_suggested_hardware_packages(self):
        result = plan([], suggestions=["amd-ucode"])
        self.assertEqual(result.sections["Hardware"], ["amd-ucode"])


class ToolsTest(unittest.TestCase):
    def test_reads_the_gem_behind_a_wrapper_script(self):
        text = "require 'rubygems'\nload Gem.bin_path('theme-check', 'theme-check', version)\n"
        self.assertEqual(package_usage.parse_gem_wrapper(text), "theme-check")

    def test_detects_uv_tools_installed_from_a_local_folder(self):
        self.assertTrue(package_usage.is_local_uv_receipt('requirements = [{ name = "bb-cams", directory = "/x" }]'))
        self.assertFalse(package_usage.is_local_uv_receipt('requirements = [{ name = "graphifyy" }]'))
        receipt = 'requirements = [{ name = "graphifyy" }]\nentrypoints = [{ name = "graphify", install-path = "/x" }]'
        self.assertFalse(package_usage.is_local_uv_receipt(receipt))

    def test_reads_runtime_dependencies_from_a_gemspec(self):
        text = 's.add_runtime_dependency(%q<nokogiri>.freeze, [">= 1.12"])\ns.add_development_dependency(%q<rake>.freeze)\n'
        self.assertEqual(package_usage.parse_gemspec_dependencies(text), ["nokogiri"])

    def test_leaves_out_tools_another_kept_tool_installs(self):
        tools = [
            Tool("gem", "theme-check", installed_at=NOW, last_used=NOW, dependencies=["nokogiri"]),
            Tool("gem", "nokogiri", installed_at=NOW, last_used=NOW),
        ]
        result = package_usage.plan_tools(tools, 180, NOW)
        self.assertEqual([tool.name for tool in result.kept], ["theme-check"])
        self.assertEqual(result.verdicts["gem nokogiri"][0], "covered")

    def test_keeps_used_tools_and_comments_out_the_rest(self):
        tools = [
            Tool("yarn", "@shopify/cli", installed_at=NOW - 70 * DAY, last_used=NOW),
            Tool("installer", "claude", installed_at=NOW, last_used=NOW, url="https://claude.ai/install.sh"),
            Tool("npm", "coffeescript", installed_at=NOW - 400 * DAY, last_used=None),
            Tool("npm", "wscat", installed_at=NOW - 10 * DAY, last_used=None),
            Tool("uv", "bb-cams", installed_at=NOW, last_used=NOW, local=True),
        ]
        result = package_usage.plan_tools(tools, 180, NOW)
        text = package_usage.render_tools(result, 180, "2026-12-17")
        self.assertIn("\nyarn @shopify/cli\n", text)
        self.assertIn("\ninstaller claude https://claude.ai/install.sh\n", text)
        self.assertNotIn("coffeescript", text)
        self.assertIn("\n# npm wscat\n", text)
        self.assertIn("\n# uv bb-cams\n", text)
        self.assertEqual(result.managers, {"yarn"})

    def test_adds_managers_of_kept_tools_to_the_command_line(self):
        result = plan([], required=["yarn"])
        self.assertEqual(result.sections["Command line"], ["yarn"])


class RenderTest(unittest.TestCase):
    def test_writes_sections_and_only_counts_unknown_packages(self):
        result = plan([
            package("htop", last_used=NOW),
            package("gimp", desktop_files=1, installed_at=NOW - 38 * DAY),
        ])
        text = package_usage.render_list(result, 180, "2026-12-17")
        self.assertIn("\n# Command line\nhtop\n", text)
        self.assertIn("1 package with unknown use", text)
        self.assertNotIn("gimp", text)
        self.assertNotIn("# Apps", text)

if __name__ == "__main__":
    unittest.main()
