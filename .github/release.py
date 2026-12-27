"""Zips the addon and publishes it as a release. Run by the release button (.github/workflows/release.yml), not by hand.
Stops before anything is published if a file is missing or extra, the versions differ, the notes are for another version, or a
dungeon master's name is filled in. The same files always give the same zip, byte for byte, so it can be checked."""
import hashlib, os, re, subprocess, sys, tempfile, zipfile

FILES = ['QuestDM.toc', 'Config.lua', 'QuestDM.lua', 'Zones.lua', 'Pairs.lua', 'Matrix.lua', 'Detail.lua', 'Bindings.xml']

def say(text):
    print(text)
    if os.environ.get('GITHUB_STEP_SUMMARY'):
        with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as f: f.write(text + '\n')

def stop(text):
    say('Not published: ' + text)
    sys.exit(1)

def make_zip(folder, path):
    with zipfile.ZipFile(path, 'w', zipfile.ZIP_STORED) as z:
        for name in FILES:
            info = zipfile.ZipInfo('QuestDM/' + name, (2026, 1, 1, 0, 0, 0))
            info.create_system, info.external_attr = 3, 0o644 << 16
            with open(os.path.join(folder, name), 'rb') as f: z.writestr(info, f.read())
    with open(path, 'rb') as f: return hashlib.sha256(f.read()).hexdigest()

def gh(*args):
    return subprocess.run(['gh', *args], capture_output=True, text=True)

def main():
    repo = os.environ['GITHUB_REPOSITORY']
    if sorted(os.listdir('QuestDM')) != sorted(FILES): stop('the QuestDM folder should hold exactly these files: ' + ', '.join(FILES))
    read = lambda name: open(os.path.join('QuestDM', name), encoding='utf-8').read()
    toc = re.search(r'^## Version: (\d+\.\d+\.\d+)$', read('QuestDM.toc'), re.M)
    lua = re.search(r'VERSION, PAGE = "([\d.]+)"', read('QuestDM.lua'))
    if not toc or not lua or toc[1] != lua[1]: stop('QuestDM.toc and QuestDM.lua have different versions')
    version = toc[1]
    if not re.search(r'^QuestDM_Preset = \{ \}$', read('Config.lua'), re.M): stop('Config.lua has names filled in')
    first, _, notes = open('.github/notes.md', encoding='utf-8').read().partition('\n')
    if first.strip() != '# ' + version or not notes.strip(): stop(f'.github/notes.md is not about {version}')

    tag = 'v' + version
    work = tempfile.mkdtemp()
    path, text = os.path.join(work, 'QuestDM.zip'), os.path.join(work, 'notes.md')
    sha = make_zip('QuestDM', path)
    say(f'Quest DM {version}, zip sha256 {sha}')
    listed = gh('api', '--paginate', f'repos/{repo}/releases', '--jq', '.[] | .tag_name + " " + (.draft | tostring)')
    if listed.returncode: stop('GitHub did not answer: ' + listed.stderr.strip())
    if tag + ' false' in listed.stdout.splitlines(): return say(f'{version} is already out, so nothing was changed.')
    if tag + ' true' in listed.stdout.splitlines(): stop(f'there is an unfinished draft of {version}. Delete it on the Releases page, then run this again')
    tags = gh('api', f'repos/{repo}/git/matching-refs/tags/{tag}', '--jq', '.[].ref')   # left from a deleted release: it would point at old files
    if tags.returncode: stop('GitHub did not answer: ' + tags.stderr.strip())
    if 'refs/tags/' + tag in tags.stdout.split(): stop(f'the tag {tag} exists without a release. Delete the tag, then run this again')
    with open(text, 'w', encoding='utf-8') as f: f.write(notes.strip() + '\n')
    # gh uploads the zip to a draft first and publishes it after that, so it's never out without its zip
    made = gh('release', 'create', tag, path, '--repo', repo, '--target', os.environ['GITHUB_SHA'], '--title', 'Quest DM ' + version, '--notes-file', text, '--latest')
    if made.returncode: stop('GitHub refused it: ' + made.stderr.strip())
    seen = gh('api', f'repos/{repo}/releases/tags/{tag}', '--jq', '.assets[] | .name + " " + .digest')
    if seen.stdout.strip() != f'QuestDM.zip sha256:{sha}':
        say('Published, but the zip on the page is not the one that was made. Check it: ' + (seen.stdout.strip() or seen.stderr.strip()))
        sys.exit(1)
    say(f'Published: {made.stdout.strip()}')

if __name__ == '__main__': main()
