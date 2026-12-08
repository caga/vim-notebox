# -*- coding: utf-8 -*-
"""Not YAML basliklarini skeleton dosyalarindan uretir.

Baslik icerigi (toc-title, lotTitle, citation-style gibi alanlar) artik
kodda degil, `plugin/skeletons/*.yaml` dosyalarinda tutulur.  Bu modul yalnizca
skeleton'i okur, dinamik degerleri yerlestirir ve eksik zorunlu alanlari
tamamlar.

Skeleton secimi:
    $NOTES_SKELETON          acik dosya yolu (vim tarafindan kutuya gore)
    $NOTES_SKELETON_DEFAULT  varsayilan dosya adi
    ulke alani doluysa       country-note.yaml
    aksi halde               standard-note.yaml

Skeleton bulunamazsa gomulu kopya kullanilir; boylece betikler eksik kurulumda
da calismaya devam eder.
"""

import datetime as dt
import os
import re

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PLUGIN_DIR = os.path.dirname(SCRIPT_DIR)
DEFAULT_SKELETON_DIR = os.path.join(PLUGIN_DIR, "skeletons")
STANDARD_SKELETON = "standard-note.yaml"
COUNTRY_SKELETON = "country-note.yaml"
DEFAULT_CITATION_STYLE = os.path.join(PLUGIN_DIR, "ieee-with-url.csl")

# Skeleton dosyalariyla ayni icerik: skeleton dizini yoksa kullanilir.
STANDARD_TEMPLATE = [
    "id:",
    "author:",
    "title:",
    "date:",
    "modify:",
    "n_type:",
    "keywords:",
    "bibliography: bibfiles/notes.bib",
    'citation-style: "{{plugin_dir}}/ieee-with-url.csl"',
    'toc-title: "İçindekiler"',
    'tableTitle: "Tablo"',
    'lotTitle: "Tablolar"',
    'lofTitle: "Şekiller"',
    'reference-section-title: "Kaynakça"',
    'figureTitle: "Şekil"',
    "colorlinks: true",
]

COUNTRY_TEMPLATE = [
    "id:",
    "author:",
    "title:",
    "date:",
    "modify:",
    "country:",
    "institude:",
    "n_type:",
    "keywords:",
    "bibliography: bibfiles/notes.bib",
    'citation-style: "{{plugin_dir}}/ieee-with-url.csl"',
    'toc-title: "İçindekiler"',
    'tableTitle: "Tablo"',
    'lotTitle: "Tablolar"',
    'lofTitle: "Şekiller"',
    'reference-section-title: "Kaynakça"',
    'figureTitle: "Şekil"',
    "colorlinks: true",
]

# Eksik dinamik alanlarin yerlestirilecegi sira.
CANONICAL_ORDER = [
    "id", "author", "title", "date", "modify", "country", "institude",
    "n_type", "__extra__", "keywords", "bibliography", "citation-style",
    "toc-title", "tableTitle", "lotTitle", "lofTitle",
    "reference-section-title", "figureTitle", "colorlinks",
]
_ORDER_INDEX = {key: i for i, key in enumerate(CANONICAL_ORDER)}

_KEY_RE = re.compile(r"^([A-Za-z0-9_][A-Za-z0-9_-]*):(.*)$")
_YAML_SPECIAL_START = "-?:,[]{}#&*!|>'\"%@`"
_YAML_WORDS = {"true", "false", "null", "~", "yes", "no", "on", "off"}


# --------------------------------------------------------------- YAML skaler

def _yaml_needs_quote(s):
    """Duz YAML skaleri olarak guvenle yazilamayacak degerler."""
    if s != s.strip():
        return True
    if s[:1] in _YAML_SPECIAL_START:
        # '-' yalnizca tek basina veya boslukla gelirse belirsizdir.
        if s[:1] != "-" or len(s) == 1 or s[1] == " ":
            return True
    if ": " in s or " #" in s or s.endswith(":"):
        return True
    if '"' in s or "\\" in s:
        return True
    if s.lower() in _YAML_WORDS:
        return True
    try:
        float(s.replace(",", ""))
        return True
    except ValueError:
        return False


def yaml_title(title):
    """Bir basligi YAML skaleri olarak guvenli hale getirir.

    Yalnizca gerektiginde tirnaklanir; daha once tirnaklanmis bir deger aynen
    korunur (cagiranlar eski aliskanlikla yaml_title() uygulamis olabilir).
    """
    s = title or ""
    if len(s) >= 2 and s[0] == '"' and s[-1] == '"':
        return s
    if not _yaml_needs_quote(s):
        return s
    safe = s.replace("\\", "\\\\").replace('"', '\\"')
    return f'"{safe}"'


# --------------------------------------------------------------- skeleton

def skeleton_dir():
    """Skeleton dizini: $NOTES_SKELETON_DIR veya <plugin>/skeletons."""
    raw = os.environ.get("NOTES_SKELETON_DIR") or DEFAULT_SKELETON_DIR
    return os.path.abspath(os.path.expanduser(raw))


def _resolve_value(value):
    """Skeleton adini (dosya adi veya yol) tam yola cevirir."""
    value = os.path.expanduser((value or "").strip())
    if not value:
        return ""
    if os.path.isabs(value) or os.sep in value or "/" in value:
        return value
    return os.path.join(skeleton_dir(), value)


def resolve_skeleton(skeleton=None, country=None):
    """Kullanilacak skeleton dosyasinin tam yolunu dondurur."""
    for raw in (skeleton, os.environ.get("NOTES_SKELETON"),
                os.environ.get("NOTES_SKELETON_DEFAULT")):
        if raw:
            return _resolve_value(raw)
    name = COUNTRY_SKELETON if (country or "").strip() else STANDARD_SKELETON
    return _resolve_value(name)


def _expand_placeholders(line):
    return (line.replace("{{plugin_dir}}", PLUGIN_DIR)
                .replace("{{scripts_dir}}", SCRIPT_DIR))


def _strip_delimiters(lines):
    if lines and lines[0].strip() == "---":
        lines = lines[1:]
    if lines and lines[-1].strip() == "---":
        lines = lines[:-1]
    return lines


def load_template(path):
    """Skeleton dosyasini (outer --- olmadan) satirlar halinde okur."""
    try:
        with open(path, encoding="utf-8") as f:
            lines = f.read().splitlines()
    except OSError:
        base = os.path.basename(path or "").lower()
        template = COUNTRY_TEMPLATE if "country" in base else STANDARD_TEMPLATE
        lines = list(template)
    return _strip_delimiters(lines)


# --------------------------------------------------------------- render

def _format_kv(key, value):
    if value is None:
        return f"{key}:"
    text = str(value)
    if text == "":
        return f"{key}:"
    return f"{key}: {text}"


def _citation_fallback(citation_style=None):
    """citation-style bos/eksikse kullanilacak deger."""
    if citation_style:
        return citation_style
    env = (os.environ.get("NOTES_CITATION_STYLE") or "").strip()
    if env:
        return env
    return DEFAULT_CITATION_STYLE


def _insert_index(out, key):
    index = _ORDER_INDEX.get(key, len(CANONICAL_ORDER))
    for i, (entry_key, _text) in enumerate(out):
        if entry_key and _ORDER_INDEX.get(entry_key, -1) > index:
            return i
    return len(out)


def _insert_entry(out, key, text):
    out.insert(_insert_index(out, key), [key, text])


def _insert_n_type(out, text, extra_fields):
    index = _insert_index(out, "n_type")
    out.insert(index, ["n_type", text])
    pos = index + 1
    for key, value in extra_fields or ():
        out.insert(pos, [None, _format_kv(key, value)])
        pos += 1


def render_header(idno, title, country_field="", date=None, modify=None,
                  *, n_type="note", keywords=None, bibfile=None, author=None,
                  date_fmt="%d/%m/%y", citation_style=None,
                  institude="", extra_fields=None, lof_title=False,
                  compact_empty=False, skeleton=None):
    """Skeleton'dan tam YAML basligini uretir.

    `compact_empty` geriye donuk uyumluluk icin kabul edilir; bos degerler
    artik her zaman `key:` biciminde yazilir.
    """
    path = resolve_skeleton(skeleton, country_field)
    template = load_template(path)
    date = date or dt.datetime.now().strftime(date_fmt)
    values = {
        "id": idno,
        "author": author or "",
        "title": yaml_title(title),
        "date": date,
        "modify": modify or "",
        "country": country_field or "",
        "institude": institude or "",
        "n_type": n_type,
        "keywords": keywords or "",
        "bibliography": bibfile or "",
    }
    citation = _citation_fallback(citation_style)
    extra_fields = list(extra_fields or ())
    out = []
    seen = set()
    extras_done = False

    def add(key, text):
        out.append([key, text])

    def add_n_type(text):
        nonlocal extras_done
        _insert_n_type(out, text, extra_fields)
        extras_done = True

    for raw_line in template:
        line = _expand_placeholders(raw_line)
        match = _KEY_RE.match(line)
        if not match:
            add(None, line)
            continue
        key = match.group(1)
        if key == "citation-style":
            raw = match.group(2).strip()
            plain = raw
            if len(plain) >= 2 and plain[0] == plain[-1] \
                    and plain[0] in ('"', "'"):
                plain = plain[1:-1]
            if plain:
                add(key, line)
            else:
                add(key, _format_kv(key, citation))
            seen.add(key)
            continue
        if key in values:
            text = _format_kv(key, values[key])
            if key == "n_type":
                add_n_type(text)
            else:
                add(key, text)
            seen.add(key)
            continue
        add(key, line)
        seen.add(key)

    for key in CANONICAL_ORDER:
        if key == "__extra__":
            if extra_fields and not extras_done:
                index = _insert_index(out, "n_type")
                out.insert(index, ["n_type", _format_kv("n_type", values["n_type"])])
                pos = index + 1
                for extra_key, extra_value in extra_fields:
                    out.insert(pos, [None, _format_kv(extra_key, extra_value)])
                    pos += 1
                seen.add("n_type")
                extras_done = True
            continue
        if key in seen:
            continue
        if key == "citation-style":
            _insert_entry(out, key, _format_kv(key, citation))
            seen.add(key)
            continue
        if key not in values:
            continue
        value = values[key]
        if value == "" and key in ("country", "institude", "keywords",
                                   "bibliography"):
            continue
        if key == "n_type":
            add_n_type(_format_kv(key, value))
        else:
            _insert_entry(out, key, _format_kv(key, value))
        seen.add(key)

    if lof_title and "lofTitle" not in seen:
        _insert_entry(out, "lofTitle", _format_kv("lofTitle", '"Şekiller"'))

    body = "\n".join(text for _key, text in out)
    return f"---\n{body}\n---\n"


def render_header_lines(*args, **kwargs):
    """render_header() sonucunu outer --- satirlari olmadan dondurur."""
    lines = render_header(*args, **kwargs).splitlines()
    return lines[1:-1] if lines else []
