#!/usr/bin/env python3
"""Build the temporary-English candidate hints from a local ECDICT checkout."""

import argparse
import csv
import hashlib
from pathlib import Path
import re


ROOT = Path(__file__).resolve().parents[1]
HAN = re.compile(r"[\u3400-\u9fff]{1,8}")
LABEL = re.compile(r"^(?:[a-z]+\.\s*|\[[^]]+\]\s*|【[^】]+】\s*)+", re.I)
NOTE = re.compile(r"[（(][^()（）]*[）)]")
META = re.compile(r"人名|姓氏|复数形式|第三人称|现在分词|过去式|过去分词|比较级|最高级|缩写词|^见下|^同上")


def short_sense(translation):
    # Escaped newlines separate parts of speech. Remove trailing explanations
    # before splitting senses so commas inside notes don't create new glosses.
    for line in translation.replace(r"\r", "").split(r"\n"):
        line = LABEL.sub("", line.strip())
        line = NOTE.sub("()", line)
        for part in re.split(r"[,;，；、]", line):
            sense = part.strip().removesuffix("()").strip()
            if HAN.fullmatch(sense) and not META.search(sense):
                return sense
    return None


def load_senses(source, words):
    senses, lemmas = {}, {}
    with source.open(encoding="utf-8-sig", newline="") as stream:
        rows = csv.reader(stream)
        header = next(rows)
        word, translation, exchange = map(header.index, ("word", "translation", "exchange"))
        for row in rows:
            if not row:
                continue
            key = row[word].lower()
            if key not in words:
                continue
            # Initials are mostly ambiguous technical abbreviations. Use
            # reviewed senses for very short words instead of guessing.
            if len(key) < 3 or (len(key) == 3 and row[word].isupper()):
                continue
            text = row[translation]
            base = None
            for field in row[exchange].split("/"):
                kind, _, value = field.partition(":")
                if kind == "0":
                    base = value.lower()
                    lemmas[key] = base
                elif kind in {"s", "3", "p", "d", "i"} and value.lower() in words:
                    lemmas.setdefault(value.lower(), key)
            # Some plurals such as "cars" are listed under an unrelated
            # abbreviation. In that case prefer the explicit singular link.
            if base and text.startswith("abbr."):
                continue
            gloss = short_sense(text)
            if gloss:
                senses[key] = gloss
    return senses, lemmas


def build(source, output):
    # Only index actual completion text. The key code may also select a
    # different spelling (e.g. "a" can produce "á").
    with (ROOT / "Dicts/english.dict.yaml").open(encoding="utf-8-sig") as stream:
        candidates = {line.partition("\t")[0] for line in stream if "\t" in line}
    words = {word.lower() for word in candidates}
    senses, lemmas = load_senses(source, words)
    overrides = ROOT / "scripts/chinese-gloss-overrides.tsv"
    edits = {}
    for line in overrides.read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("#"):
            continue
        key, _, gloss = line.partition("\t")
        if key not in candidates or key in edits or (gloss and not HAN.fullmatch(gloss)):
            raise ValueError(f"Invalid or duplicate override: {line}")
        edits[key] = gloss
    senses.update(edits)
    # Do not guess stems by stripping suffixes. A missing form can inherit
    # a known base, but must never replace a standalone sense or suppression.
    inherited = {key: senses[base] for key, base in lemmas.items()
                 if len(key) >= 3 and key not in senses and senses.get(base)}
    senses.update(inherited)

    license_text = source.with_name("LICENSE").read_text(encoding="utf-8").strip()
    if not license_text.startswith("MIT License") or "Copyright" not in license_text:
        raise ValueError("Check the ECDICT license before updating the shipped glossary")
    digest = hashlib.sha256(source.read_bytes()).hexdigest()
    with output.open("w", encoding="utf-8", newline="\n") as stream:
        print("# Chinese hints for temporary English, selected and edited by cqlb", file=stream)
        print("# Source: https://github.com/skywind3000/ECDICT (ecdict.csv)", file=stream)
        print(f"# SHA256: {digest}", file=stream)
        for line in license_text.splitlines():
            print(("# " + line).rstrip(), file=stream)
        for key in sorted(senses, key=str.encode):
            if senses[key]:
                print(key, senses[key], sep="\t", file=stream)
    covered = sum(bool(senses.get(key)) for key in words)
    print(f"{covered:,}/{len(words):,} distinct case-folded candidates ({covered/len(words):.1%})")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="ecdict.csv with the upstream LICENSE beside it")
    parser.add_argument("--output", type=Path, default=ROOT / "Dicts/chinese_gloss.tsv")
    args = parser.parse_args()
    build(args.source, args.output)
