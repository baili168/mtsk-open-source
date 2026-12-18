"""Build the public Red Ink feed from an explicit allowlist, without executing source rules."""
import argparse
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parent
OUTPUT = ROOT / 'subscription.json'


def read(name):
    return json.loads((ROOT / name).read_bytes())


def build():
    feed = {}
    sites = set()

    def add(alias, row, site, kind, group, *, native=False, disable=False):
        key = 'source' if native else 'bookSource'
        if alias in feed or site in sites or row.get(key + 'Url') != site or row.get(key + 'Type') != kind:
            raise ValueError(f'Unexpected source identity or duplicate: {alias}')
        if not native and not (row.get('mainJs') or '').strip() and alias != row.get('bookSourceName'):
            raise ValueError(f'Unexpected Legado name: {alias}')
        if native:
            actions = ('bookDetail', 'chapterList', 'chapterContent')
            if not all(row.get(a) for a in actions):
                raise ValueError(f'Incomplete native source: {alias}')
        elif (row.get('mainJs') or '').strip():
            # JS source: the whole rule bundle is mainJs; there are no rule* actions.
            pass
        else:
            actions = ('ruleBookInfo', 'ruleToc', 'ruleContent')
            if not all(row.get(a) for a in actions):
                raise ValueError(f'Incomplete source: {alias}')
        item = dict(row)
        item[key + 'Group'] = group
        if disable:
            item['enable' if native else 'enabled'] = 0 if native else False
        feed[alias] = item
        sites.add(site)

    # A dictionary preserves native envelope keys, including 小原's original alias.
    xiaoyuan = '小原文学网（原生）'
    add(xiaoyuan, read('min-yuan-native.json')[xiaoyuan], 'https://www.min-yuan.com', 'text', '看书', native=True)
    trial = []
    for path, alias, site, kind, group in [
        ('novel/sudugu520.json', '速读谷520', 'https://www.sudugu520.com', 0, '看书'),
        ('novel/sudugu.json', '速读谷', 'https://www.sudugu.cc', 0, '看书'),
        ('comic/mkzhan.json', '漫客栈', 'https://www.mkzhan.com', 2, '看漫画'),
    ]:
        row, = read('candidates/' + path)
        trial.append(row)
        add(alias, row, site, kind, group, disable=True)
    if trial != read('candidates/redjian-trial.json'):
        raise ValueError('Trial bundle and individual rules differ')

    news, = [s for s in read('video-sources.json') if s.get('bookSourceName') == '八一视频']
    add('八一视频', news, 'http://tv.81.cn', 4, '看视频／新闻纪实')
    add('奇优影院', read('qiyou-video.json')['奇优影院'], 'https://www.qivod.com', 'video', '看视频／影视观察', native=True, disable=True)
    feed['奇优影院']['sourceComment'] = '影视观察源，历史样本曾出现疑似博彩推广。默认关闭，按需启用。'
    add('泥视频原生', read('nivod-native.json')['泥视频原生'], 'https://www.nivod.cc', 'video', '看视频／试用', native=True)
    feed['泥视频原生']['enable'] = 1
    add('韩小圈', read('hanxiaoquan.json')['韩小圈'], 'https://www.jennyhow.com', 'video', '看视频／试用', native=True)
    feed['韩小圈']['enable'] = 1
    add('独播库', read('duboku.json'), 'https://api.dbokutv.com', 4, '看视频／试用')
    add('哈密瓜动漫', read('hmgdm.json'), 'https://hmgdm.com', 4, '看视频／试用')
    add('威视TV', read('weishi.json'), 'https://weishitv.xyz', 4, '看视频／试用')
    add('555影视', read('555.json'), 'https://555dy3.com', 4, '看视频／试用')
    add('河马短剧（5集/无搜索）', read('hemma.json'), 'https://www.kuaikaw.cn', 4, '看视频／试用')
    text = json.dumps(feed, ensure_ascii=False, indent=2) + '\n'
    if re.search(r'JY_KEY|JY_DEV|deviceId|authorization|bearer\s|cookie\s*[:=]|(?:api[_-]?key|secret|password)["\s]*[:=]|(?:^|[^&?\w])token["\s]*[:=]|Y5影院|全网高清影视', text, re.I):
        raise ValueError('Sensitive configuration or excluded record in feed')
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
    print('Subscription:', ', '.join(json.loads(text)))
