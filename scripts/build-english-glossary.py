#!/usr/bin/env python3
"""Build the offline candidate glossary from a local CC-CEDICT v1 export."""

import argparse
import hashlib
from pathlib import Path
import re


# Candidate space is limited. Keep a complete short sense, never a truncated
# definition, a classifier, a cross-reference, or the pronunciation of a name.
ENTRY = re.compile(r"(\S+) (\S+) \[([^\]]+)\] /(.+)/")
GLOSS = re.compile(r"[A-Za-z][A-Za-z'-]*(?: [A-Za-z][A-Za-z'-]*){0,2}")
# Keep official names and idioms intact ("Great Hall of the People"). The
# looser limit only applies to the curated files, not raw dictionary notes.
TOKEN = r"[A-Za-z0-9]+(?:['-][A-Za-z0-9]+)*'?"
EDIT_GLOSS = re.compile(rf"(?=.*[A-Za-z]){TOKEN}(?: {TOKEN}){{0,5}}")
MAX_EDIT_LENGTH = 30
SKIP = re.compile(
    r"(?:also|abbr|variant|see|surname|used|classifier|radical|Kangxi|"
    r"prefix|suffix|particle|measure word|onomatopoeia|(?:old )?place name|old name|another name|"
    r"alternative|literally|Taiwan pr|dialect|modal|phonetic|same as|short for)\b",
    re.I,
)
META = re.compile(r"\b(?:sb|sth|etc|one's|oneself|somebody|something|someone)\b", re.I)
HAN = re.compile(r"[\u3400-\u9fff\U00020000-\U000323af]+")


def senses(definition):
    for part in re.split(r"[/;]", definition):
        # Drop labels such as '(bound form)' and trailing usage notes.
        # An internal parenthesis can be essential to a definition, so let
        # the full-match check skip those rather than joining fragments.
        part = re.sub(r"^(?:\([^()]*\)\s*)+", "", part.strip())
        part = re.sub(r"(?:\s+\([^()]*\))+$", "", part).rstrip("!?.")
        part = re.sub(r"^(?:to|a|an|the) ", "", part)
        if (len(part) <= 20 and GLOSS.fullmatch(part) and not SKIP.match(part)
                and not META.search(part) and not part.endswith("-")):
            yield part


def build(source):
    entries = {}
    for line in source.splitlines():
        match = ENTRY.fullmatch(line)
        if not match:
            continue
        trad, simp, reading, definition = match.groups()
        gloss = next(senses(definition), None)
        if not gloss:
            continue
        # Prefer ordinary words to proper names (苹果 can also mean Apple Inc).
        # Preserve the dictionary's sense order within the same priority.
        priority = int(reading[0].isupper())
        for word in (simp, trad):
            if HAN.fullmatch(word) and (word not in entries or priority < entries[word][0]):
                entries[word] = (priority, gloss)
    return {word: gloss for word, (_, gloss) in entries.items()}


def read_edits(path, *, allow_removals=False):
    seen = set()
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not line or line.startswith("#"):
            continue
        word, tab, gloss = line.partition("\t")
        if word in seen or not HAN.fullmatch(word):
            raise ValueError(f"{path}:{number}: duplicate or invalid headword {word!r}")
        seen.add(word)
        if not tab and allow_removals:
            yield word, None
        elif len(gloss) <= MAX_EDIT_LENGTH and EDIT_GLOSS.fullmatch(gloss):
            yield word, gloss
        else:
            raise ValueError(f"{path}:{number}: invalid short gloss for {word!r}")


def report_coverage(glossary):
    # A word can have several codes and occur in all three tables. Counting
    # rows would overweight these words and hide missing single characters.
    def report(name, words):
        if not words:
            raise ValueError(f"No Chinese headwords found in {name}")
        hits = len(words.intersection(glossary))
        print(f"{name}: {hits:,}/{len(words):,} ({hits / len(words):.1%}), missing {len(words) - hits:,}")

    dicts = Path(__file__).resolve().parent.parent / "Dicts"
    combined = set()
    for name in ("cqlb", "cqyx", "ipinyin"):
        words = set()
        with (dicts / f"{name}.dict.yaml").open(encoding="utf-8-sig") as source:
            for line in source:
                if line.strip() == "...":
                    break
            for line in source:
                word, tab, _ = line.partition("\t")
                if tab and HAN.fullmatch(word):
                    words.add(word)
        report(name, words)
        combined.update(words)
    report("combined", combined)
    report("single characters", {w for w in combined if len(w) == 1})
    report("multi-character words", {w for w in combined if len(w) > 1})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="uncompressed cedict_ts.u8")
    parser.add_argument("output", type=Path, nargs="?", default=Path("Dicts/english_gloss.tsv"))
    parser.add_argument("--coverage", action="store_true", help="report coverage of built-in Chinese headwords")
    args = parser.parse_args()
    raw = args.source.read_bytes()
    text = raw.decode("utf-8-sig")
    date = re.search(r"^#! date=(\S+)", text, re.M).group(1)
    count = int(re.search(r"^#! entries=(\d+)", text, re.M).group(1))
    if sum(bool(ENTRY.fullmatch(line)) for line in text.splitlines()) != count:
        raise ValueError("Incomplete or unsupported CC-CEDICT export")

    glossary = build(text)
    # A later dictionary release can fill an existing gap. Only explicit
    # editorial choices (including intentional omissions) may override it.
    for word, gloss in read_edits(Path(__file__).with_name("english-gloss-supplement.tsv")):
        glossary.setdefault(word, gloss)
    for word, gloss in read_edits(Path(__file__).with_name("english-gloss-overrides.tsv"), allow_removals=True):
        if gloss is None:
            glossary.pop(word, None)
        else:
            glossary[word] = gloss

    with args.output.open("w", encoding="utf-8", newline="\n") as out:
        out.write(f"""# English glosses derived from CC-CEDICT ({date}), published by MDBG.
# Credit to CC-CEDICT contributors and editors, https://cc-cedict.org/wiki/
# Based on CEDICT, copyright 1997, 1998 Paul Andrew Denisowski.
# Source https://www.mdbg.net/chinese/dictionary?page=cc-cedict
# Source SHA256 {hashlib.sha256(raw).hexdigest()}
# Adapted by cqlb contributors. Selected short senses, normalized, edited and supplemented.
# Additional short senses generated with Codex. One gloss per word, without context.
# This glossary is licensed under CC BY-SA 4.0, https://creativecommons.org/licenses/by-sa/4.0/
# Provided without warranty. Regenerate with scripts/build-english-glossary.py.
""")
        for word, gloss in sorted(glossary.items()):
            out.write(f"{word}\t{gloss}\n")
    print(f"{len(glossary)} headwords")
    if args.coverage:
        report_coverage(glossary)


if __name__ == "__main__":
    main()
