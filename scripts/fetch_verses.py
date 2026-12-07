"""Fetch NIV text for a curated list of references from Bible Gateway's print view and
write Apps/Still/Model/verses.json. Run once; the JSON is committed.

NIV allows quoting up to 500 verses without written permission (non-commercial, personal use);
this list stays well under that.
"""
import html
import json
import re
import sys
import time
import urllib.parse
import urllib.request

REFS = """
Joshua 1:9
Psalm 1:1-2
Psalm 16:8
Psalm 16:11
Psalm 19:14
Psalm 23:1-3
Psalm 27:1
Psalm 27:14
Psalm 34:8
Psalm 34:18
Psalm 37:4
Psalm 37:5
Psalm 46:1
Psalm 46:10
Psalm 55:22
Psalm 62:1-2
Psalm 73:26
Psalm 90:12
Psalm 91:1-2
Psalm 103:2-4
Psalm 118:24
Psalm 119:105
Psalm 119:37
Psalm 121:1-2
Psalm 127:2
Psalm 139:14
Psalm 143:8
Proverbs 3:5-6
Proverbs 4:23
Proverbs 4:25-26
Proverbs 13:4
Proverbs 14:23
Proverbs 16:3
Proverbs 16:9
Proverbs 21:5
Proverbs 22:29
Proverbs 27:17
Ecclesiastes 3:1
Ecclesiastes 9:10
Isaiah 26:3
Isaiah 30:15
Isaiah 40:29
Isaiah 40:31
Isaiah 41:10
Isaiah 43:2
Isaiah 43:18-19
Isaiah 55:8-9
Jeremiah 29:11
Jeremiah 29:13
Lamentations 3:22-23
Micah 6:8
Zephaniah 3:17
Habakkuk 2:2-3
Matthew 5:14-16
Matthew 6:6
Matthew 6:21
Matthew 6:33
Matthew 6:34
Matthew 11:28-30
Matthew 7:7
Mark 1:35
Mark 10:27
Luke 1:37
Luke 5:16
Luke 10:41-42
Luke 16:10
John 1:5
John 8:12
John 10:10
John 14:27
John 15:5
John 16:33
Romans 5:3-4
Romans 8:28
Romans 8:38-39
Romans 12:2
Romans 12:11-12
Romans 15:13
1 Corinthians 9:24
1 Corinthians 10:13
1 Corinthians 10:31
1 Corinthians 13:4-5
1 Corinthians 15:58
1 Corinthians 16:13-14
2 Corinthians 4:16-18
2 Corinthians 5:7
2 Corinthians 5:17
2 Corinthians 12:9
Galatians 5:22-23
Galatians 6:9
Ephesians 2:10
Ephesians 3:20
Ephesians 4:29
Ephesians 4:32
Ephesians 5:15-16
Philippians 1:6
Philippians 3:13-14
Philippians 4:6-7
Philippians 4:8
Philippians 4:11-12
Philippians 4:13
Colossians 3:2
Colossians 3:17
Colossians 3:23
1 Thessalonians 5:16-18
2 Timothy 1:7
2 Timothy 2:15
Hebrews 10:24-25
Hebrews 11:1
Hebrews 12:1-2
Hebrews 13:5
James 1:2-4
James 1:5
James 1:19
James 4:8
James 4:14
1 Peter 5:6-7
1 Peter 5:10
1 John 1:9
1 John 4:18
Revelation 21:4
Deuteronomy 31:8
Numbers 6:24-26
1 Samuel 16:7
2 Chronicles 7:14
Nehemiah 8:10
Psalm 4:8
Psalm 18:2
Psalm 32:8
Psalm 51:10
Psalm 86:11
Psalm 100:4-5
Psalm 145:18
Psalm 147:3
Proverbs 15:1
Proverbs 17:22
Proverbs 19:21
Isaiah 12:2
Isaiah 54:10
Matthew 5:9
Matthew 22:37-39
Luke 6:31
John 13:34-35
Romans 8:1
Romans 10:9
Romans 12:21
1 Corinthians 2:9
Galatians 2:20
Ephesians 6:10
Colossians 3:12
Titus 3:5
Hebrews 4:16
1 Timothy 4:12
2 Thessalonians 3:13
"""

BOOK_ABBR = None  # Bible Gateway uses its own short codes in class names; we parse by order instead.


def fetch(refs):
    q = ";".join(refs)
    url = "https://www.biblegateway.com/passage/?" + urllib.parse.urlencode(
        {"search": q, "version": "NIV", "interface": "print"})
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return r.read().decode("utf-8")


def _unused_clean(fragment):
    # Remove verse numbers, chapter numbers, footnotes and cross references.
    fragment = re.sub(r"<sup class=['\"](?:versenum|crossreference|footnote)['\"][^>]*>.*?</sup>", "", fragment, flags=re.S)
    fragment = re.sub(r"<span class=\"chapternum\">.*?</span>", "", fragment, flags=re.S)
    fragment = re.sub(r"<br\s*/?>", " ", fragment)
    fragment = re.sub(r"<[^>]+>", "", fragment)
    text = html.unescape(fragment)
    return re.sub(r"\s+", " ", text).strip()


def parse(page):
    # Each passage lives in its own <div class="passage-text"> block, in request order.
    blocks = re.split(r"<div class=[\"']passage-text[\"']>", page)[1:]
    out = []
    for b in blocks:
        for stop in ('class="full-chap-link"', '<div class="footnotes', '<div class="crossrefs', "<div class='il-text'"):
            k = b.find(stop)
            if k != -1:
                b = b[:k]
        b = re.sub(r"<h[1-6][^>]*>.*?</h[1-6]>", " ", b, flags=re.S)
        b = re.sub(r"<sup[^>]*>.*?</sup>", "", b, flags=re.S)
        b = re.sub(r'<span class="chapternum">.*?</span>', "", b, flags=re.S)
        b = re.sub(r"<br\s*/?>", " ", b)
        b = re.sub(r"</p>", " ", b)
        b = re.sub(r"<[^>]+>", "", b)
        text = html.unescape(b).replace("\u00a0", " ")
        text = re.sub(r"\s+", " ", text).strip()
        text = re.sub(r"\s+([,.;:!?\u2019\u201d])", r"\1", text)
        out.append(text)
    return out


def main(dest):
    refs = [r.strip() for r in REFS.strip().splitlines() if r.strip()]
    verses = []
    for i in range(0, len(refs), 12):
        chunk = refs[i:i + 12]
        page = fetch(chunk)
        texts = parse(page)
        if len(texts) != len(chunk):
            print(f"warning: chunk {i} got {len(texts)} passages for {len(chunk)} refs", file=sys.stderr)
        for ref, text in zip(chunk, texts):
            if text:
                verses.append({"ref": ref.replace("-", "–"), "text": text})
        time.sleep(1.5)
    with open(dest, "w", encoding="utf-8", newline="\n") as f:
        json.dump(verses, f, ensure_ascii=False, indent=1)
    print(f"{len(verses)} verses -> {dest}")


if __name__ == "__main__":
    main(sys.argv[1])
