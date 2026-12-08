# -*- coding: utf-8 -*-
"""noteheader.py icin standart kutuphane testleri (ag yok, gecici dizin)."""

import os
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPTS = os.path.dirname(HERE)
sys.path.insert(0, SCRIPTS)

import noteheader  # noqa: E402

try:
    import yaml
except ImportError:  # PyYAML kurulu degilse YAML dogrulamasi atlanir.
    yaml = None


class SkeletonTestCase(unittest.TestCase):
    ENV_KEYS = ("NOTES_SKELETON", "NOTES_SKELETON_DIR",
                "NOTES_SKELETON_DEFAULT", "NOTES_CITATION_STYLE")

    def setUp(self):
        self._old = {key: os.environ.get(key) for key in self.ENV_KEYS}
        for key in self.ENV_KEYS:
            os.environ.pop(key, None)
        self._tmp = tempfile.TemporaryDirectory(prefix="noteheader-test-")
        self.dir = self._tmp.name

    def tearDown(self):
        for key, value in self._old.items():
            if value is None:
                os.environ.pop(key, None)
            else:
                os.environ[key] = value
        self._tmp.cleanup()

    def path(self, name):
        return os.path.join(self.dir, name)

    def write(self, name, lines):
        path = self.path(name)
        with open(path, "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
        return path

    def header(self, **kwargs):
        args = dict(idno=7, title="Test", country_field="", author="test")
        args.update(kwargs)
        return noteheader.render_header(**args)

    def parsed(self, header):
        lines = header.strip().splitlines()
        self.assertEqual(lines[0], "---")
        self.assertEqual(lines[-1], "---")
        return "\n".join(lines[1:-1])


class DefaultSelectionTests(SkeletonTestCase):
    def test_standard_skeleton_for_global_note(self):
        os.environ["NOTES_SKELETON_DIR"] = os.path.join(SCRIPTS, "..",
                                                        "skeletons")
        header = self.header()
        self.assertNotIn("country:", header)
        self.assertNotIn("institude:", header)
        self.assertIn("toc-title:", header)
        self.assertIn("lofTitle:", header)

    def test_country_skeleton_for_country_note(self):
        os.environ["NOTES_SKELETON_DIR"] = os.path.join(SCRIPTS, "..",
                                                        "skeletons")
        header = self.header(country_field="npl")
        self.assertIn("country: npl", header)
        self.assertIn("institude:", header)

    def test_missing_skeleton_uses_builtin(self):
        os.environ["NOTES_SKELETON"] = self.path("does-not-exist.yaml")
        header = self.header(country_field="npl")
        self.assertIn("country: npl", header)
        self.assertIn('toc-title: "İçindekiler"', header)


class StaticTemplateTests(SkeletonTestCase):
    def test_custom_static_value_wins(self):
        path = self.write("box.yaml", [
            "---", "id:", "author:", "title:", "date:", "modify:",
            "n_type:", "keywords:", "bibliography:",
            'citation-style: "{{plugin_dir}}/ieee-with-url.csl"',
            'toc-title: "Özel İçindekiler"', "---",
        ])
        os.environ["NOTES_SKELETON"] = path
        header = self.header()
        self.assertIn('toc-title: "Özel İçindekiler"', header)
        self.assertIn(os.path.join(noteheader.PLUGIN_DIR,
                                   "ieee-with-url.csl"), header)

    def test_empty_citation_style_uses_env(self):
        path = self.write("box.yaml", [
            "---", "id:", "author:", "title:", "date:", "modify:",
            "n_type:", "keywords:", "bibliography:",
            "citation-style:", "---",
        ])
        os.environ["NOTES_SKELETON"] = path
        os.environ["NOTES_CITATION_STYLE"] = "/tmp/custom.csl"
        header = self.header()
        self.assertIn("citation-style: /tmp/custom.csl", header)

    def test_quoted_empty_citation_style_uses_env(self):
        path = self.write("box.yaml", [
            "---", "id:", "author:", "title:", "date:", "modify:",
            "n_type:", "keywords:", "bibliography:",
            'citation-style: ""', "---",
        ])
        os.environ["NOTES_SKELETON"] = path
        os.environ["NOTES_CITATION_STYLE"] = "/tmp/custom.csl"
        header = self.header()
        self.assertIn("citation-style: /tmp/custom.csl", header)

    def test_non_empty_citation_style_beats_env(self):
        path = self.write("box.yaml", [
            "---", "id:", "author:", "title:", "date:", "modify:",
            "n_type:", "keywords:", "bibliography:",
            'citation-style: "skeleton.csl"', "---",
        ])
        os.environ["NOTES_SKELETON"] = path
        os.environ["NOTES_CITATION_STYLE"] = "/tmp/custom.csl"
        header = self.header(citation_style="/tmp/explicit.csl")
        self.assertIn("citation-style: \"skeleton.csl\"", header)
        self.assertNotIn("/tmp/custom.csl", header)


class DynamicFieldTests(SkeletonTestCase):
    def test_country_is_inserted_when_template_omits_it(self):
        path = self.write("standard.yaml", [
            "---", "id:", "author:", "title:", "date:", "modify:",
            "n_type:", "keywords:", "bibliography:", "citation-style:",
            "---",
        ])
        os.environ["NOTES_SKELETON"] = path
        header = self.header(country_field="npl")
        self.assertIn("country: npl", header)
        # country, n_type'den once gelmeli.
        self.assertLess(header.index("country:"), header.index("n_type:"))

    def test_empty_country_is_not_appended(self):
        path = self.write("standard.yaml", [
            "---", "id:", "author:", "title:", "date:", "modify:",
            "n_type:", "keywords:", "bibliography:", "citation-style:",
            "---",
        ])
        os.environ["NOTES_SKELETON"] = path
        header = self.header()
        self.assertNotIn("country:", header)

    def test_extra_fields_follow_n_type(self):
        header = self.header(country_field="npl", n_type="obn tubitak",
                             extra_fields=(("tubitak_key", "abc"),))
        self.assertIn("n_type: obn tubitak\ntubitak_key: abc", header)

    def test_empty_values_are_bare_keys(self):
        header = self.header(country_field="npl", keywords=None, bibfile=None)
        self.assertIn("\nkeywords:\n", header)
        self.assertIn("\nbibliography:\n", header)


class YamlTests(SkeletonTestCase):
    @unittest.skipIf(yaml is None, "PyYAML yok")
    def test_header_is_valid_yaml(self):
        header = self.header(country_field="npl", n_type="obn tubitak",
                             keywords="a, b", bibfile="bibfiles/7.bib")
        info = yaml.safe_load(self.parsed(header))
        self.assertEqual(info["id"], 7)
        self.assertEqual(info["title"], "Test")
        self.assertEqual(info["country"], "npl")
        self.assertEqual(info["n_type"], "obn tubitak")
        self.assertEqual(info["bibliography"], "bibfiles/7.bib")

    def test_title_is_quoted_only_when_needed(self):
        header = self.header(title="Soru: Cevap")
        self.assertIn('title: "Soru: Cevap"', header)
        self.assertEqual(noteheader.yaml_title("Sade Başlık"), "Sade Başlık")


if __name__ == "__main__":
    unittest.main()
