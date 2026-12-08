# -*- coding: utf-8 -*-
"""notebox.py icin standart kutuphane testleri (ag yok, gecici kutu).

Calistirma:
    plugin/scripts/venv/bin/python3 -m unittest discover \
        -s plugin/scripts/tests -v

Testler NOTES_DIR/NOTES_BIB_DIR'i gecici bir dizine yonlendirir; gercek
not kutusuna dokunmaz.
"""

import os
import sys
import tempfile
import unittest
import contextlib
import io

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPTS = os.path.dirname(HERE)
sys.path.insert(0, SCRIPTS)

import notebox  # noqa: E402

try:
    import yaml
except ImportError:  # PyYAML kurulu degilse YAML dogrulamasi atlanir.
    yaml = None


class BoxTestCase(unittest.TestCase):
    def setUp(self):
        self._old = {k: os.environ.get(k)
                     for k in ("NOTES_DIR", "NOTES_BIB_DIR")}
        self._tmp = tempfile.TemporaryDirectory(prefix="notebox-test-")
        self.box = self._tmp.name
        os.environ["NOTES_DIR"] = self.box
        os.environ["NOTES_BIB_DIR"] = os.path.join(self.box, "bibfiles")

    def tearDown(self):
        for key, value in self._old.items():
            if value is None:
                os.environ.pop(key, None)
            else:
                os.environ[key] = value
        self._tmp.cleanup()

    # ------------------------------------------------------------- yardimcilar
    def path(self, name):
        return os.path.join(self.box, name)

    def write(self, name, text):
        path = self.path(name)
        os.makedirs(os.path.dirname(path) or self.box, exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
        return path

    def read(self, name):
        with open(self.path(name), encoding="utf-8") as f:
            return f.read()

    def quiet(self):
        """notebox fonksiyonlarinin stdout ciktisini yut."""
        return contextlib.redirect_stdout(io.StringIO())

    def note(self, idno, title, country="tur", n_type="obn tubitak",
             body="gövde", date="01/01/25"):
        header = notebox.build_header(idno, title, country, date,
                                      n_type=n_type, author="test")
        return self.write(f"{idno}.md", header + "\n" + body + "\n")


class YamlTitleTests(BoxTestCase):
    def test_safe_titles_are_not_quoted(self):
        for title in ("Bulgaristan Siyasi İlişkiler", "Rapor 2025",
                      "Türkiye'nin Ekonomisi", "A/B C-D"):
            self.assertEqual(notebox.yaml_title(title), title)

    def test_risky_titles_are_quoted(self):
        for title in ("Avustralya: Ticaret", "Başlık # etiket", "- başlık",
                      "true", "123", "a\"b", "a\\b", "  boşluklu  "):
            quoted = notebox.yaml_title(title)
            self.assertTrue(quoted.startswith('"') and quoted.endswith('"'),
                            msg=f"{title!r} -> {quoted!r}")

    def test_quoting_is_idempotent(self):
        for title in ("Avustralya: Ticaret", "true", 'zaten "tırnaklı"',
                      '"zaten tırnaklı"'):
            once = notebox.yaml_title(title)
            self.assertEqual(notebox.yaml_title(once), once)

    def test_header_roundtrip_preserves_title(self):
        titles = [
            "Bulgaristan Siyasi İlişkiler",
            "Avustralya İkili Ticari ve Ekonomik İlişkiler:",
            "Başlık # etiket",
            "Soru: Cevap",
            'Tırnak "içinde"',
            "true",
            "123",
            "- başlık",
            "  boşluklu  ",
            "a\\b",
            "Yüzde %20",
            "@at",
            "'tek tırnak'",
        ]
        for i, title in enumerate(titles):
            path = self.path(f"t{i}.md")
            with open(path, "w", encoding="utf-8") as f:
                f.write(notebox.build_header(100 + i, title, "tur",
                                             author="test"))
            self.assertEqual(notebox.parse_front_matter(path)["title"],
                             title, msg=title)

    @unittest.skipIf(yaml is None, "PyYAML yok")
    def test_header_is_valid_yaml(self):
        title = "Avustralya İkili Ticari ve Ekonomik İlişkiler:"
        header = notebox.build_header(1, title, "tur", author="test")
        lines = header.strip().splitlines()
        self.assertEqual(lines[0], "---")
        self.assertEqual(lines[-1], "---")
        info = yaml.safe_load("\n".join(lines[1:-1]))
        self.assertEqual(info["title"], title)
        self.assertEqual(info["n_type"], "note")


class WriteNoteTests(BoxTestCase):
    def test_write_note_creates_bib_and_citation_tail(self):
        path = self.path("123.md")
        key = notebox.write_note(
            path, "123", "Test: Başlık", "Gövde metni", "tur",
            "https://example.invalid/x", "Türkiye", "TUR",
            date="01/01/25", author="test", n_type="obn tubitak")
        text = self.read("123.md")
        self.assertIn(f"@{key}", text)
        self.assertIn("bibliography: bibfiles/123.bib", text)
        self.assertTrue(os.path.exists(self.path("bibfiles/123.bib")))
        with open(self.path("bibfiles/123.bib"), encoding="utf-8") as f:
            self.assertIn(f"@misc{{{key},", f.read())
        self.assertEqual(notebox.parse_front_matter(path)["title"],
                         "Test: Başlık")

    def test_rewrite_keeps_backreferences(self):
        path = self.path("123.md")
        notebox.write_note(path, "123", "Başlık", "Eski gövde", "tur",
                           "", "Türkiye", "TUR", date="01/01/25",
                           author="test")
        with open(path, "a", encoding="utf-8") as f:
            f.write("\n#BackReferences\n- [[42]]\n")
        notebox.write_note(path, "123", "Başlık", "Yeni gövde", "tur",
                           "", "Türkiye", "TUR", date="01/01/25",
                           author="test")
        text = self.read("123.md")
        self.assertIn("Yeni gövde", text)
        self.assertNotIn("Eski gövde", text)
        self.assertEqual(text.count("#BackReferences"), 1)
        self.assertIn("- [[42]]", text)

    def test_split_backrefs(self):
        before, after = notebox.split_backrefs(
            "a\nb\n  #BackReferences\n- x\n")
        self.assertEqual(before, ["a", "b"])
        self.assertEqual(after, ["  #BackReferences", "- x"])

    def test_write_note_file_appends_tail(self):
        path = self.write("n.md", "eski\n\n#BackReferences\n- [[1]]\n")
        notebox.write_note_file(path, "yeni\n")
        self.assertEqual(self.read("n.md"),
                         "yeni\n\n#BackReferences\n- [[1]]\n")


class HubUpsertTests(BoxTestCase):
    def test_link_under_is_idempotent_and_preserves_manual(self):
        before = ["# Elle", "- [Manuel](manuel.md)", "",
                  "# Raporlar", "- [Eski](eski.md)"]
        once = notebox._upsert_link_under(list(before), "Raporlar",
                                          "Yeni", "123.md")
        twice = notebox._upsert_link_under(list(once), "Raporlar",
                                           "Yeni", "123.md")
        self.assertEqual(once, twice)
        self.assertIn("- [Manuel](manuel.md)", once)
        self.assertIn("- [Eski](eski.md)", once)
        self.assertEqual(once.count("- [Yeni](123.md)"), 1)

        renamed = notebox._upsert_link_under(list(once), "Raporlar",
                                             "Yeni Ad", "123.md")
        self.assertIn("- [Yeni Ad](123.md)", renamed)
        self.assertNotIn("- [Yeni](123.md)", renamed)

    def test_subsection_is_idempotent(self):
        before = ["# Raporlar", "", "## Ticaret", "- [Eski](eski.md)", "",
                  "## Diğer", "- [D](d.md)"]
        once = notebox._upsert_subsection(list(before), "Raporlar",
                                          "Ticaret", "Yeni", "yeni.md")
        twice = notebox._upsert_subsection(list(once), "Raporlar",
                                           "Ticaret", "Yeni", "yeni.md")
        self.assertEqual(once, twice)
        self.assertLess(once.index("## Ticaret"),
                        once.index("- [Yeni](yeni.md)"))
        self.assertLess(once.index("- [Yeni](yeni.md)"),
                        once.index("## Diğer"))
        self.assertIn("- [Eski](eski.md)", once)
        self.assertIn("- [D](d.md)", once)

    def test_subsection_is_created_when_missing(self):
        before = ["# Raporlar", "", "## Ticaret", "- [Eski](eski.md)"]
        out = notebox._upsert_subsection(list(before), "Raporlar",
                                         "Liderler", "Yeni", "yeni.md")
        self.assertIn("## Liderler", out)
        self.assertIn("- [Yeni](yeni.md)", out)
        self.assertIn("- [Eski](eski.md)", out)

    def test_update_hub_keeps_id_date_and_manual_content(self):
        header = notebox.build_header(111, notebox.OBN_HUB_TITLE, "",
                                      "01/01/25", n_type="hub obn genel",
                                      author="test")
        self.write("obn-hub.md",
                   header + "\n# Elle\n- [Manuel](manuel.md)\n")
        self.note(222, "Türkiye Raporları", n_type="obn dizin ticaret")
        hub = self.path("obn-hub.md")
        args = ("obn-hub.md", notebox.OBN_HUB_TITLE, "Türkiye Raporları",
                self.path("222.md"))
        with self.quiet():
            notebox.update_hub(*args, n_type="hub obn genel")
            first = self.read("obn-hub.md")
            notebox.update_hub(*args, n_type="hub obn genel")
        second = self.read("obn-hub.md")
        self.assertEqual(first, second)
        info = notebox.parse_front_matter(hub)
        self.assertEqual(info["id"], "111")
        self.assertEqual(info["date"], "01/01/25")
        self.assertTrue(info["modify"])
        self.assertIn("- [Manuel](manuel.md)", second)
        self.assertEqual(second.count("(222.md)"), 1)


class FindCountryTests(BoxTestCase):
    def test_dedupe_by_title_keeps_newest_id(self):
        old = self.note(100, "Türkiye Ticaret")
        new = self.note(200, "Türkiye Ticaret")
        self.note(300, "Fransa Ticaret", country="fra")
        self.note(400, "Türkiye Liderler", n_type="obn leaders")
        found, duplicates = notebox.find_country_files(
            "tur", "Türkiye", ("obn tubitak",))
        self.assertEqual(len(found), 1)
        entry = next(iter(found.values()))
        self.assertEqual(entry["id"], "200")
        self.assertEqual(entry["path"], new)
        self.assertEqual(duplicates, {old})

    def test_title_fallback_when_country_empty(self):
        path = self.note(500, "Türkiye Ekonomik Görünüm", country="")
        found, duplicates = notebox.find_country_files(
            "tur", "Türkiye", ("obn tubitak",))
        self.assertEqual(len(found), 1)
        self.assertEqual(next(iter(found.values()))["path"], path)
        self.assertFalse(duplicates)

    def test_country_field_must_match(self):
        self.note(600, "Türkiye Ticaret", country="fra")
        found, _ = notebox.find_country_files(
            "tur", "Türkiye", ("obn tubitak",))
        self.assertEqual(found, {})


class DeleteTests(BoxTestCase):
    def test_delete_country_obn_keeps_wbdata_and_manual_hub(self):
        self.note(201, "Türkiye Gösterge", n_type="obn indicatorReport")
        self.note(202, "Türkiye Gösterge Raporları",
                  n_type="obn dizin gosterge")
        self.note(203, "Türkiye OBN", n_type="hub obn tur",
                  body="# Otomatik Bilgi Notları\n\n"
                       "## World Bank Gösterge Raporu\n- [x](202.md)")
        self.note(204, "Türkiye", n_type="hub tur",
                  body="# Otomatik Bilgi Notları\n- [Türkiye OBN](203.md)")
        hub_header = notebox.build_header(205, notebox.OBN_HUB_TITLE, "",
                                          "01/01/25",
                                          n_type="hub obn genel",
                                          author="test")
        self.write("obn-hub.md",
                   hub_header + "\n- [Türkiye OBN](203.md)\n")
        cache = self.path("data/tur/wbdata/a.json")
        self.write("data/tur/wbdata/a.json", "{}")

        with self.quiet():
            notebox.delete_country_obn("TUR", country_field="tur",
                                       display="Türkiye")

        for gone in ("201.md", "202.md", "203.md"):
            self.assertFalse(os.path.exists(self.path(gone)), gone)
        self.assertTrue(os.path.exists(self.path("204.md")))
        hub = self.read("204.md")
        self.assertNotIn("(203.md)", hub)
        # obn-hub'ta baska link kalmadigi icin dosya silinir.
        self.assertFalse(os.path.exists(self.path("obn-hub.md")))
        self.assertTrue(os.path.exists(cache))

        with self.quiet():
            notebox.delete_country_obn("TUR", country_field="tur",
                                       display="Türkiye", delete_data=True)
        self.assertFalse(os.path.exists(cache))
        self.assertFalse(os.path.exists(self.path("data/tur/wbdata")))

    def test_remove_wb_cache_keeps_other_country_files(self):
        keep = self.write("data/tur/Raporlar/rapor.md", "x")
        self.write("data/tur/wbdata/a.json", "{}")
        with self.quiet():
            removed, files, _size = notebox.remove_wb_cache("TUR",
                                                            "tur", self.box)
        self.assertTrue(removed)
        self.assertEqual(files, 1)
        self.assertTrue(os.path.exists(keep))
        self.assertFalse(os.path.exists(self.path("data/tur/wbdata")))


class EnvTests(BoxTestCase):
    def test_notes_dir_and_bib_dir_follow_env(self):
        self.assertEqual(notebox.notes_dir(), self.box)
        self.assertEqual(notebox.bib_dir(),
                         os.path.join(self.box, "bibfiles"))
        custom = os.path.join(self.box, "bibs2")
        os.environ["NOTES_BIB_DIR"] = custom
        self.assertEqual(notebox.bib_dir(), custom)

    def test_defaults_to_cwd_when_unset(self):
        os.environ.pop("NOTES_DIR", None)
        os.environ.pop("NOTES_BIB_DIR", None)
        self.assertEqual(notebox.notes_dir(), os.getcwd())
        self.assertEqual(notebox.bib_dir(),
                         os.path.join(os.getcwd(), "bibfiles"))


if __name__ == "__main__":
    unittest.main()
