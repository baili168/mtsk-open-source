"""Build the public source feed from sources.json without executing source rules.

The library is maintained by hand/backup extraction; this script only validates
the source shape, keeps every public source enabled, and guards against
accidental private credentials. The operator-approved self-authored sources are
explicitly allowed to carry their own signing constants. It is the single
builder for the fixed subscription URL.
"""
import argparse
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent
SOURCES = ROOT / 'sources.json'
OUTPUT = ROOT / 'subscription.json'
GROUPS = {'小说', '漫画', '听书', '视频'}
SENSITIVE_ALLOWED = {'阅读助手', 'Y5影院', '看看鸭', 'STV文本', '松鹤阅读', '雨鹿小说'}


def build():
    feed = json.loads(SOURCES.read_bytes())
    if not isinstance(feed, dict) or not feed:
        raise ValueError('sources.json must be a non-empty alias -> source dictionary')

    for alias, row in feed.items():
        if not isinstance(row, dict):
            raise ValueError(f'{alias}: source is not an object')
        native = isinstance(row.get('sourceName'), str)
        name = row.get('sourceName') if native else row.get('bookSourceName')
        url = row.get('sourceUrl') if native else row.get('bookSourceUrl')
        if not name or not url:
            raise ValueError(f'{alias}: missing name/url')

        if native:
            if row.get('sourceType') not in ('text', 'audio', 'comic', 'file', 'video'):
                raise ValueError(f'{alias}: bad native sourceType')
            for action in ('bookDetail', 'chapterList', 'chapterContent'):
                if not row.get(action):
                    raise ValueError(f'{alias}: missing native action {action}')
            row['enable'] = 1
            if row.get('sourceGroup') not in GROUPS:
                raise ValueError(f'{alias}: invalid sourceGroup {row.get("sourceGroup")!r}')
        else:
            if row.get('mainJs') and str(row.get('mainJs')).strip():
                pass
            else:
                for rule in ('ruleBookInfo', 'ruleToc', 'ruleContent'):
                    if not row.get(rule):
                        raise ValueError(f'{alias}: missing Legado rule {rule}')
            for rule in ('ruleSearch', 'ruleExplore', 'ruleBookInfo', 'ruleToc', 'ruleContent'):
                if rule in row and not isinstance(row[rule], dict):
                    raise ValueError(f'{alias}: {rule} must be an object, not {type(row[rule]).__name__}')
            row['enabled'] = True
            if row.get('bookSourceGroup') not in GROUPS:
                raise ValueError(f'{alias}: invalid bookSourceGroup {row.get("bookSourceGroup")!r}')
        feed[alias] = row

    guard = re.compile(
        r'JY_KEY|JY_DEV|deviceId|authorization|bearer\s|cookie\s*[:=]|'
        r'(?:api[_-]?key|secret|password)["\s]*[:=]|(?:^|[^&?\w])token["\s]*[:=]',
        re.I,
    )
    for alias, row in feed.items():
        if alias in SENSITIVE_ALLOWED:
            continue
        if guard.search(json.dumps(row, ensure_ascii=False)):
            raise ValueError(f'{alias}: sensitive configuration looks present in the public library')
    text = json.dumps(feed, ensure_ascii=False, indent=2) + '\n'
    return text


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    text = build()
    if args.check:
        if OUTPUT.read_text(encoding='utf-8') != text:
            raise SystemExit('Subscription is stale')
    else:
        OUTPUT.write_text(text, encoding='utf-8', newline='\n')
    data = json.loads(text)
    print('Subscription:', len(data), 'sources')
    for alias, row in data.items():
        print(' ', row.get('bookSourceGroup') or row.get('sourceGroup'), '|', row.get('bookSourceName') or row.get('sourceName'), '|', row.get('bookSourceType') if 'bookSourceType' in row else row.get('sourceType'))
