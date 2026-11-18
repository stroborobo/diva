#!/usr/bin/env python3
"""Word error rate per engine for asr-bench logs.

usage: score.py REFS BASE_LOG LOG...
  REFS      one reference sentence per line (refs.txt)
  BASE_LOG  log.jsonl of a run with all engines: fixes which sentence each
            recording is, so every scored run uses the same mapping
            (recordings repeat sentences and some are retakes)
  LOG       log.jsonl files to score; final texts only

Text is normalised before comparing, so spelling variants that read the
same in chat ("1"/"one", "they're"/"they are", "um", stutters) don't
count as errors.
"""
import collections, json, re, sys

NUMBERS = "zero one two three four five six seven eight nine ten".split()
EXPAND = {"they're": "they are", "i'm": "i am", "you're": "you are", "we're": "we are",
          "don't": "do not", "it's": "it is", "let's": "let us", "i'd": "i would",
          "can't": "can not", "ya": "you", "nevermind": "never mind", "okay": "ok"}
FILLERS = {"um", "uh", "hm", "hmm", "äh", "ähm"}


def words(text):
    text = re.sub(r"[^\w' ]", " ", text.lower().replace("’", "'"))
    out = []
    for w in text.split():
        w = w.strip("'")
        if w.isdigit() and int(w) < len(NUMBERS): w = NUMBERS[int(w)]
        for part in EXPAND.get(w, w).split():
            if part in FILLERS or (out and out[-1] == part): continue  # stutters, "ha ha ha"
            out.append(part)
    return out


def errors(ref, hyp):
    r, h = words(ref), words(hyp)
    d = list(range(len(h) + 1))
    for i in range(1, len(r) + 1):
        prev, d[0] = d[:], i
        for j in range(1, len(h) + 1):
            d[j] = min(prev[j] + 1, d[j - 1] + 1, prev[j - 1] + (r[i - 1] != h[j - 1]))
    return d[-1], len(r)


def finals(path):
    found = collections.defaultdict(dict)
    for line in open(path):
        e = json.loads(line)
        if e["final"]: found[e["utterance"]][e["engine"]] = e["stable"]
    return found


def mapping(refs, base):
    """Recording -> sentence: the sentence all engines together match best;
    recordings no engine gets near (false starts) are left out."""
    out = {}
    for u, hyps in base.items():
        rate = lambda r, h: errors(r, h)[0] / max(1, errors(r, h)[1])
        best = min(refs, key=lambda r: sum(rate(r, h) for h in hyps.values()))
        if min(rate(best, h) for h in hyps.values()) <= 0.6: out[u] = best
    return out


def main(refs_path, base_path, *logs):
    refs = [l.strip() for l in open(refs_path) if l.strip()]
    sentence = mapping(refs, finals(base_path))
    for path in logs:
        total = collections.defaultdict(lambda: [0, 0])
        for u, hyps in finals(path).items():
            if u not in sentence: continue
            for engine, hyp in hyps.items():
                e, n = errors(sentence[u], hyp)
                total[engine][0] += e; total[engine][1] += n
        for engine, (e, n) in sorted(total.items()):
            print(f"{path}\t{engine}\t{100 * e / n:.1f} %")
    print(f"{len(sentence)} recordings scored", file=sys.stderr)


if __name__ == "__main__":
    if len(sys.argv) < 4: sys.exit(__doc__)
    main(*sys.argv[1:])
