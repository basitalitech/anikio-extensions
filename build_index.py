#!/usr/bin/env python3
import json, hashlib, os, re, sys

ROOT = os.path.dirname(os.path.abspath(__file__))
EXT_DIR = os.path.join(ROOT, 'extensions')

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(65536), b''):
            h.update(chunk)
    return h.hexdigest()

def parse_header(path):
    meta = {}
    with open(path, 'r', encoding='utf-8', errors='ignore') as f:
        for line in f:
            line = line.rstrip('\n')
            m = re.match(r'^--\s*@(\w+)\s+(.*?)\s*$', line)
            if m:
                meta[m.group(1)] = m.group(2)
            elif line.strip() and not line.strip().startswith('--'):
                break
    return meta

def main():
    exts = []
    for name in sorted(os.listdir(EXT_DIR)):
        if not name.endswith('.lua'): continue
        path = os.path.join(EXT_DIR, name)
        h = parse_header(path)
        if not h.get('id') or not h.get('name'): 
            print('skip (missing header):', name, file=sys.stderr)
            continue
        entry = {
            'id': h['id'],
            'name': h['name'],
            'lang': h.get('lang', 'all'),
            'version': int(h.get('version', '1')),
            'nsfw': h.get('nsfw', 'false').lower() == 'true',
            'file': f'extensions/{name}',
            'sha256': sha256_file(path),
            'baseUrl': h.get('baseUrl', ''),
            'api': 1,
        }
        exts.append(entry)
    index = {
        'name': 'Anikio Extensions (Yuzono Ports)',
        'minEngine': 1,
        'extensions': exts,
    }
    out = os.path.join(ROOT, 'index.json')
    with open(out, 'w', encoding='utf-8') as f:
        json.dump(index, f, ensure_ascii=False, indent=2)
        f.write('\n')
    print(f'wrote {out} with {len(exts)} extensions')

if __name__ == '__main__':
    main()
