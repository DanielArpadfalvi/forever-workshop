# Writes descriptions/pack-<id>.md for every pack in scripts/packs.json from the addons' own descriptions.
import json, os, re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
packs = json.load(open(os.path.join(ROOT, 'scripts', 'packs.json'), encoding='utf-8'))['packs']


def section(md, head):
    m = re.search(r'^## ' + head + r'\s*\n(.*?)(?=^## |\Z)', md, re.S | re.M)
    return m.group(1).strip() if m else ''


for p in packs:
    out = [f"# {p['title']}", '', f"**{p['summary']}**", '',
           'Every module is its own addon folder inside this one download, so you choose what runs: switch any of them on or off in the AddOns list on the character screen. '
           'Each one also has its own `off` command to pause it on a character, and none of them posts anything to chat on its own.', '',
           '## In this pack', '']
    out += [f"- **{a}**" for a in p['addons']]
    out.append('')
    for a in p['addons']:
        md = open(os.path.join(ROOT, 'descriptions', a + '.md'), encoding='utf-8').read()
        title = md.splitlines()[0].lstrip('# ').strip()
        body = md.split('\n', 1)[1].strip()
        lead = body.split('\n\n', 1)[0].strip()
        cmds = section(md, 'Commands')
        out += [f"## {title}", '', lead, '']
        if cmds:
            out += [f"Commands: {cmds}", '']
    out += ['## Good to know',
            '- Built for WoW: Forever. Everything stays on your own computer.',
            '- Free and open source (MIT). Every module is also documented on https://forever-workshop.pages.dev', '']
    path = os.path.join(ROOT, 'descriptions', f"pack-{p['id']}.md")
    open(path, 'w', encoding='utf-8', newline='\n').write('\n'.join(out))
    print(path, len('\n'.join(out)))
