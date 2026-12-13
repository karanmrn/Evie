"""Render only the fixed synthetic corpus, never to a playback device."""
import subprocess

TRAIN = ['Samantha', 'Karen', 'Daniel', 'Tara', 'Aman', 'Kathy']
DEV = ['Moira', 'Fred']
TEST = ['Rishi', 'Tessa', 'Eddy (English (US))', 'Flo (English (US))']
PHRASES = [('target', 'Hey Evie'), ('siri', 'Siri'), ('siri', 'Hey Siri'),
           ('hard', 'Hey Eva'), ('hard', 'Hey Stevie'), ('hard', 'Hey Ivy'),
           ('hard', 'Evie'), ('hard', 'Hey easy'), ('other', 'What time is it')]


def corpus(root):
    for voice in TRAIN + DEV + TEST:
        for group, phrase in PHRASES:
            for rate in ([145, 175, 215] if group == 'target' else [175]):
                path = root / f'{voice}-{phrase}-{rate}.wav'
                yield voice, group, phrase, rate, path


def render(root):
    for voice, _, phrase, rate, path in corpus(root):
        subprocess.run(['/usr/bin/say', '-v', voice, '-r', str(rate), '-o',
                        str(path), '--data-format=LEI16@16000', phrase],
                       check=True, timeout=10)
