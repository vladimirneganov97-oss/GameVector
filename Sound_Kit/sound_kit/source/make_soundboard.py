#!/usr/bin/env python3
"""Генерирует soundboard.html (прослушка всего набора в браузере) рядом с папкой audio/."""
import json, sys, html, os
root = sys.argv[1] if len(sys.argv) > 1 else '.'
m = json.load(open(os.path.join(root, 'audio', 'sound_manifest.json')))
S = m['sounds']
buses = ['UI', 'Combat', 'Siege', 'World', 'Ambience', 'Course', 'Stinger', 'Music']
title = {'UI': 'Интерфейс', 'Combat': 'Бой', 'Siege': 'Осада', 'World': 'Мир и жители', 'Ambience': 'Фон', 'Course': 'Курс Красного Солнышка', 'Stinger': 'Рога и колокола', 'Music': 'Музыка'}
rows = []
for b in buses:
    items = [(n, v) for n, v in S.items() if v['bus'] == b]
    if not items:
        continue
    rows.append(f'<h2 id="{b}">{title[b]} <span>{len(items)}</span></h2><div class="grid">')
    for n, v in items:
        st = v['stats'][0]
        files = ''.join(f'<button class="p" data-src="audio/{html.escape(f)}" title="{html.escape(f)}">▶{(" " + str(i + 1)) if len(v["files"]) > 1 else ""}</button>' for i, f in enumerate(v['files']))
        tag = ' <i>цикл</i>' if v['loop'] else ''
        rows.append(f'<div class="row" data-k="{html.escape(n + " " + v["use"] + " " + v["textures"]).lower()}"><div class="b">{files}</div><div class="t"><b>{html.escape(n)}</b>{tag}<br><span>{html.escape(v["use"])}</span><br><small>{html.escape(v["textures"])} · {st["dur"]} с</small></div></div>')
    rows.append('</div>')
nav = ''.join(f'<a href="#{b}">{title[b]}</a>' for b in buses)
page = f'''<!doctype html><html lang="ru"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Звуки Красного Солнышка — прослушка</title><style>
:root{{--bg:#f6f0e2;--fg:#2a1e17;--card:#fffaf0;--ac:#b3261e;--mut:#7a6a58;--ln:#d9c9a8}}
@media (prefers-color-scheme:dark){{:root{{--bg:#1d1612;--fg:#f0e4cc;--card:#2a2019;--ac:#e0a83a;--mut:#a39581;--ln:#4a3b2d}}}}
body{{margin:0;background:var(--bg);color:var(--fg);font:15px/1.4 system-ui,sans-serif;padding:16px;max-width:1100px;margin:auto}}
h1{{margin:0 0 4px}}h2{{margin:28px 0 8px;border-bottom:2px solid var(--ln);padding-bottom:4px}}h2 span{{color:var(--mut);font-size:.7em}}
nav{{display:flex;flex-wrap:wrap;gap:8px;margin:12px 0}}nav a{{color:var(--ac);text-decoration:none;border:1px solid var(--ln);padding:4px 10px;border-radius:14px}}
input{{width:100%;box-sizing:border-box;padding:10px;border:1px solid var(--ln);border-radius:8px;background:var(--card);color:var(--fg);font:inherit}}
.grid{{display:grid;grid-template-columns:repeat(auto-fill,minmax(310px,1fr));gap:8px}}
.row{{display:flex;gap:10px;background:var(--card);border:1px solid var(--ln);border-radius:8px;padding:8px}}
.b{{display:flex;flex-direction:column;gap:4px}}.p{{background:var(--ac);color:#fff;border:0;border-radius:6px;padding:6px 10px;cursor:pointer;min-width:44px}}
.p.on{{outline:3px solid var(--fg)}}.t span{{color:var(--mut)}}.t small{{color:var(--mut)}}i{{color:var(--ac);font-size:.8em}}
.stop{{position:sticky;top:8px;float:right}}.stop button{{background:var(--fg);color:var(--bg);border:0;border-radius:8px;padding:8px 12px;cursor:pointer}}
</style></head><body>
<div class="stop"><button id="stop">■ стоп</button></div>
<h1>Звуки «Красного Солнышка»</h1><p>{len(S)} звуков, {sum(len(v["files"]) for v in S.values())} файлов. Откройте этот файл из распакованной папки (рядом должна лежать <code>audio/</code>).</p>
<input id="q" placeholder="Поиск: меч, печенег, A3, icon/gold, колокол…"><nav>{nav}</nav>{"".join(rows)}
<script>
const a=new Audio();let cur=null;
document.addEventListener('click',e=>{{const b=e.target.closest('.p');if(!b)return;
 if(cur)cur.classList.remove('on');a.pause();a.src=b.dataset.src;a.currentTime=0;a.loop=!!b.closest('.row').querySelector('i');a.play();b.classList.add('on');cur=b;}});
a.onended=()=>{{if(cur)cur.classList.remove('on')}};
document.getElementById('stop').onclick=()=>{{a.pause();if(cur)cur.classList.remove('on')}};
document.getElementById('q').oninput=e=>{{const v=e.target.value.toLowerCase();document.querySelectorAll('.row').forEach(r=>r.style.display=r.dataset.k.includes(v)?'':'none')}};
</script></body></html>'''
open(os.path.join(root, 'soundboard.html'), 'w', encoding='utf-8').write(page)
print('soundboard.html', len(page) // 1024, 'КБ')
