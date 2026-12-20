"""Capture or compare first-frame summaries without sending input or changing windows."""
import argparse
import hashlib
import json
import math
from pathlib import Path
import subprocess


STAGES = ('eventToReady', 'readyToHandlerEnd', 'handlerEndToTick', 'tickToWrite', 'eventToWrite')


def validate(data):
    if not data.get('savedSinceLaunch') or not data.get('savedAt'):
        raise ValueError('No current sample. Wait two seconds after the last arrow.')
    frames = data['navigation']['firstFrameMs']
    for kind in ('idle', 'retarget'):
        group = frames[kind]
        count = group['eventToWrite']['count']
        for stage in STAGES:
            row = group[stage]
            if row['count'] != count or not 0 <= count <= 256:
                raise ValueError('Inconsistent sample counts: ' + kind)
            if count and not (0 <= row['median'] <= row['p95'] and math.isfinite(row['p95'])):
                raise ValueError('Invalid latency: ' + stage)
    if not any(frames[k]['eventToWrite']['count'] for k in ('idle', 'retarget')):
        raise ValueError('No animated position writes.')
    return frames


def capture(binary, output, arrows):
    def read(*args):
        return json.loads(subprocess.check_output([binary, *args], timeout=8))

    status = read('--debug', 'status')
    data = read('--debug', 'performance')
    validate(data)
    if arrows is not None and data['navigation']['handlerMs']['count'] != arrows:
        raise ValueError('Unexpected arrow count. Check the session and the save time.')
    appearance = read('appearance', 'show')
    if not status['managerPID'] or read('--debug', 'status')['managerPID'] != status['managerPID']:
        raise ValueError('The manager stopped or changed during capture.')
    data['settings'] = {k: appearance[k] for k in ('mode', 'style', 'speed')}
    data['cliSHA256'] = hashlib.sha256(binary.read_bytes()).hexdigest()
    with output.open('x') as file:
        json.dump(data, file, indent=2, sort_keys=True)
        file.write('\n')
    return data


def report(data, other=None):
    first = validate(data)
    second = validate(other) if other else None
    if other and data.get('settings') != other.get('settings'):
        raise ValueError('Motion settings differ.')
    print('Milliseconds: n / median / p95' + (' | candidate | delta median / p95' if other else ''))
    for kind in ('idle', 'retarget'):
        print(kind)
        for stage in STAGES:
            a = first[kind][stage]
            b = second[kind][stage] if second else None
            def fmt(row):
                return '{count:3.0f} {median:7.2f} {p95:7.2f}'.format(**row) if row['count'] else '  0       -       -'
            line = f'{stage:20} {fmt(a)}'
            if b:
                line += ' | ' + fmt(b)
                if a['count'] and b['count']:
                    line += ' | ' + ' '.join(f'{b[k] - a[k]:+7.2f}' for k in ('median', 'p95'))
            print(line)
    for label, data_set in [('baseline' if other else 'capture', data), ('candidate', other)]:
        if data_set and 'bridgeSubmissions' in data_set['navigation']:
            nav = data_set['navigation']
            print(f"{label} bridge: {nav['bridgeSubmissions']} submitted, {nav['bridgeBusy']} busy")


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='action', required=True)
    save = commands.add_parser('capture')
    save.add_argument('binary', type=Path)
    save.add_argument('output', type=Path)
    save.add_argument('--arrows', type=int, help='Expected cumulative count (maximum 256)')
    show = commands.add_parser('report')
    show.add_argument('baseline', type=Path)
    show.add_argument('candidate', type=Path, nargs='?')
    args = parser.parse_args()
    try:
        if args.action == 'capture':
            report(capture(args.binary, args.output, args.arrows))
        else:
            report(json.loads(args.baseline.read_text()),
                   json.loads(args.candidate.read_text()) if args.candidate else None)
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError) as error:
        parser.error(str(error))
