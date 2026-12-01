"""Makes evened-out copies of ambience sounds: faint ones are turned up and their sharp peaks (crackles)
held down, so they can be as loud as the rest. The originals are not touched.

    python tool/even_ambience.py SOURCE_FOLDER OUTPUT_FOLDER [--all] [--skip FOLDER_NAME]...

Subfolders are done too, and the copies are put in folders of the same names.
--skip leaves out every subfolder of that name (it can be given more than once).
Only new and replaced sounds are done; --all does every one again. Needs ffmpeg. Copies are Ogg (it loops
without the gap that re-making an MP3 would add). Each file is only turned up or down by one fixed amount
and limited at the top, so the start and end still fit for looping.
"""
import json
import os
import re
import subprocess
import sys

TARGET = -20.0  # the average level aimed for, in dB below full scale (what the app aims for too)
MOST_UP, MOST_DOWN = 30.0, -12.0
TYPES = ('.mp3', '.wav', '.ogg', '.flac')
DONE = '.evened.json'  # in the output folder: which source each copy was made from


def levels(path):
    out = subprocess.run(['ffmpeg', '-hide_banner', '-nostats', '-i', path, '-af', 'volumedetect', '-f', 'null', os.devnull],
                         capture_output=True, text=True, encoding='utf-8', errors='replace').stderr
    mean = re.search(r'mean_volume:\s*(-?[\d.]+) dB', out)
    peak = re.search(r'max_volume:\s*(-?[\d.]+) dB', out)
    if not mean or not peak:
        raise RuntimeError('could not read the level')
    return float(mean.group(1)), float(peak.group(1))


def make(source, target):
    mean, _ = levels(source)
    gain = max(MOST_DOWN, min(MOST_UP, TARGET - mean))
    # The limiter keeps the peaks under -1 dB without changing the level of the rest.
    chain = f'volume={gain:.2f}dB,alimiter=limit=0.89:attack=5:release=60:level=false'
    # Made under another name first: a run stopped halfway leaves no broken copy behind.
    part = target[:-len('.ogg')] + '.part.ogg'
    try:
        subprocess.run(['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y', '-i', source, '-map', '0:a:0', '-af', chain,
                        '-ar', '44100', '-c:a', 'libvorbis', '-q:a', '5', part], check=True)
        after = levels(part)
        os.replace(part, target)
    finally:
        if os.path.exists(part):
            os.remove(part)
    return mean, gain, after


def mark(source):
    """What tells one version of a source file from another."""
    s = os.stat(source)
    return [os.path.basename(source), s.st_size, int(s.st_mtime)]


def is_done(source, target, record):
    if not os.path.exists(target):
        return False
    if record is None:
        # A copy from before the record was kept: it counts if it is the newer of the two.
        return os.path.getmtime(target) >= os.path.getmtime(source)
    return record == mark(source)


def sounds(source, out, skip=()):
    """The sound files under [source] as paths from it, folder by folder. Subfolders named in [skip] are left
    out, and so are the copies themselves, should their folder be inside it."""
    copies = os.path.normcase(os.path.abspath(out))
    skipped = {name.lower() for name in skip}
    for folder, inner, names in os.walk(source):
        inner[:] = sorted(d for d in inner if d.lower() not in skipped
                          and os.path.normcase(os.path.abspath(os.path.join(folder, d))) != copies)
        for name in sorted(names):
            if os.path.splitext(name)[1].lower() in TYPES:
                yield os.path.relpath(os.path.join(folder, name), source)


def main():
    args, skip, again = [], [], False
    given = iter(sys.argv[1:])
    for a in given:
        if a == '--all':
            again = True
        elif a == '--skip':
            name = next(given, None)
            if name is None:
                sys.exit(__doc__)
            skip.append(name)
        else:
            args.append(a)
    if len(args) != 2:
        sys.exit(__doc__)
    source, out = args
    if os.path.abspath(source) == os.path.abspath(out):
        sys.exit('Give a different folder for the copies.')
    if not os.path.isdir(source):
        sys.exit(f'There is no folder {source}')
    os.makedirs(out, exist_ok=True)
    record_file = os.path.join(out, DONE)
    try:
        with open(record_file, encoding='utf-8') as f:
            records = json.load(f)
    except (OSError, ValueError):
        records = {}

    made, skipped, failed, taken = 0, 0, [], {}
    for name in sounds(source, out, skip):
        folder, file = os.path.split(name)
        stem = os.path.splitext(file)[0]
        path = os.path.join(source, name)
        # The same path in the output; written with / so the record reads the same everywhere.
        copy = os.path.join(folder, stem.strip() + '.ogg').replace(os.sep, '/')
        if copy.lower() in taken:
            failed.append(name)
            print(f'SKIPPED {name}: it would take the same name as {taken[copy.lower()]}. Rename one of them.')
            continue
        taken[copy.lower()] = name
        target = os.path.join(out, copy)
        if not again and is_done(path, target, records.get(copy)):
            records[copy] = mark(path)
            skipped += 1
            continue
        try:
            os.makedirs(os.path.dirname(target), exist_ok=True)
            before, gain, (after, peak) = make(path, target)
            records[copy] = mark(path)
            made += 1
            print(f'{before:6.1f} -> {after:6.1f} dB average (changed {gain:+5.1f}), peak {peak:5.1f}  {copy[:-len(".ogg")]}')
        except Exception as e:  # one bad file does not stop the rest
            failed.append(name)
            print(f'FAILED {name}: {e}')
        with open(record_file, 'w', encoding='utf-8') as f:
            json.dump(records, f, indent=1, sort_keys=True)

    with open(record_file, 'w', encoding='utf-8') as f:
        json.dump(records, f, indent=1, sort_keys=True)
    print(f'Done: {made} made, {skipped} already done, {len(failed)} not made.')
    if made:
        print(f'The copies are in {os.path.abspath(out)}')
    if failed:
        sys.exit(1)


if __name__ == '__main__':
    main()
