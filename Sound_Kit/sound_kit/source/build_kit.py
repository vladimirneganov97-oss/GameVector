#!/usr/bin/env python3
"""Сборка звукового набора: python3 build_kit.py <папка_вывода>
Рендерит все звуки, выравнивает громкость, пишет WAV/OGG и sound_manifest.json."""
import sys, os, json, time, subprocess
import numpy as np
from scipy.io import wavfile
sys.path.insert(0, os.path.dirname(__file__))
from sk.dsp import SR
from sk import manifest as M

OUT = sys.argv[1] if len(sys.argv) > 1 else 'audio'
BUS_DIR = {'UI': 'ui', 'Combat': 'combat', 'Siege': 'siege', 'World': 'world', 'Ambience': 'ambience', 'Course': 'course', 'Stinger': 'stingers', 'Music': 'music'}
PEAK = 0.89


def active_rms(x):
    m = x if x.ndim == 1 else x.mean(axis=1)
    thr = np.max(np.abs(m)) * 10 ** (-40 / 20)
    a = m[np.abs(m) > thr]
    return float(np.sqrt(np.mean(a ** 2))) if len(a) else 1e-9


def trim_tail(x, db=-55):
    m = np.abs(x if x.ndim == 1 else x.max(axis=1))
    thr = m.max() * 10 ** (db / 20)
    idx = np.nonzero(m > thr)[0]
    end = min(len(x), idx[-1] + int(0.05 * SR)) if len(idx) else len(x)
    return x[:end]


def bake(x, target_db):
    pk = np.max(np.abs(x)) + 1e-9
    g = min(PEAK / pk, 10 ** (target_db / 20) / active_rms(x))
    return x * g


def write(path, x, fmt):
    pcm = (np.clip(x, -1, 1) * 32767).astype(np.int16)
    if fmt == 'wav':
        wavfile.write(path, SR, pcm)
    else:
        tmp = path + '.tmp.wav'
        wavfile.write(tmp, SR, pcm)
        subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-i', tmp, '-c:a', 'libvorbis', '-q:a', '4', path], check=True)
        os.remove(tmp)


def main():
    t0 = time.time()
    entries = M.SFX + M.AMBIENCE + M.COURSE + M.MUSIC
    out_manifest = {'meta': {'sample_rate': SR, 'peak': PEAK, 'buses': sorted(BUS_DIR), 'note': 'rms_db — целевая громкость, уже вшита в файл; volume_db в игре держать 0'}, 'sounds': {}}
    for name, fn, bus, nvar, rms_db, loop, tex, use in entries:
        d = os.path.join(OUT, BUS_DIR[bus] if bus != 'Ambience' or name.startswith('amb_') else 'ambience')
        if name.startswith('mus_') or name.startswith('sting_'):
            d = os.path.join(OUT, 'music')
        os.makedirs(d, exist_ok=True)
        files = []
        stats = []
        for k in range(nvar):
            try:
                x = fn(k)
            except TypeError:
                x = fn()
            if not loop and not name.startswith('mus_'):
                x = trim_tail(x)
            x = x - np.mean(x, axis=0)  # убрать DC
            x = bake(x, rms_db)
            fmt = 'ogg' if (loop or name.startswith('mus_') or name.startswith('sting_') or len(x) > 6 * SR) else 'wav'
            fn_name = f'{name}_{k}.{fmt}' if nvar > 1 else f'{name}.{fmt}'
            path = os.path.join(d, fn_name)
            write(path, x, fmt)
            files.append(os.path.relpath(path, OUT).replace(os.sep, '/'))
            mono = x if x.ndim == 1 else x.mean(axis=1)
            stats.append({'dur': round(len(x) / SR, 2), 'peak_db': round(20 * np.log10(np.max(np.abs(x)) + 1e-9), 1),
                          'rms_db': round(20 * np.log10(active_rms(x)), 1), 'loop_click': round(float(abs(mono[0] - mono[-1])), 4) if loop else None,
                          'channels': 1 if x.ndim == 1 else 2})
        out_manifest['sounds'][name] = {'files': files, 'bus': bus, 'loop': loop, 'textures': tex, 'use': use, 'stats': stats}
        print(f'{name:28s} {nvar}x  {stats[0]["dur"]:6.2f}s  peak {stats[0]["peak_db"]:6.1f}  rms {stats[0]["rms_db"]:6.1f}')
    out_manifest['frame_events'] = {'units': M.FRAME_EVENTS, 'civilians': M.CIVILIAN_FRAME_EVENTS,
                                    'footstep_groups': {'footstep': 'footstep_grass | footstep_stone | footstep_wood по типу клетки под юнитом'}}
    out_manifest['fx_events'] = M.FX_EVENTS
    out_manifest['projectile_events'] = M.PROJECTILE_EVENTS
    out_manifest['siege_engine_events'] = M.SIEGE_ENGINE_EVENTS
    out_manifest['structure_events'] = M.STRUCTURE_EVENTS
    out_manifest['prop_loops'] = M.PROP_LOOPS
    out_manifest['icon_ui'] = M.ICON_UI
    out_manifest['course_bindings'] = M.COURSE_BINDINGS
    json.dump(out_manifest, open(os.path.join(OUT, 'sound_manifest.json'), 'w'), ensure_ascii=False, indent=1)
    print('готово', len(entries), 'звуков за', round(time.time() - t0, 1), 'с')


main()
