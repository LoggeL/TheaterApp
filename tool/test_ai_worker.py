"""Tests for the AI jobs on HomeBox: a small program stands in for Codex and does what the prompt's first word says."""
import importlib.util
import json
import os
import pathlib
import re
import signal
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from contextlib import redirect_stdout
from io import StringIO
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('ai_worker', pathlib.Path(__file__).with_name('ai_worker.py'))
ai_worker = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ai_worker)

ROOT = pathlib.Path(__file__).resolve().parents[1]
A, B, C = 'a' * 16, 'b' * 20, 'c' * 40
SECRET = 'Quittenlaterne'  # In every prompt and answer, never in the log.
CODEX = '''#!{python}
import json, os, pathlib, signal, subprocess, sys, time
here, args = pathlib.Path(__file__).parent, sys.argv[1:]
if args[:2] == ['features', 'list']:
    unknown = (here / 'unknown').read_text().split() if (here / 'unknown').exists() else []
    sys.exit(any(name in args for name in unknown))
prompt = sys.stdin.read(); mode = prompt.split()[0]
option = lambda name: pathlib.Path(args[args.index(name) + 1])
out, say = option('-o'), lambda **event: print(json.dumps(event), flush=True)
seen = dict(args=args, env=dict(os.environ), prompt=prompt, schema=json.loads(option('--output-schema').read_text()), cwd=os.getcwd(), files=os.listdir())
with open(here / 'seen', 'a') as f: f.write(json.dumps(seen) + '\\n')
print(prompt, file=sys.stderr)
say(type='item.completed', item=dict(type='agent_message', text='usage limit ' + prompt))
gone = (here / 'gone').read_text() if (here / 'gone').exists() else None
if gone and '-m' in args and args[args.index('-m') + 1] == gone:
    message = f"The '{{gone}}' model is not supported when using Codex with a ChatGPT account."
    say(type='error', message=message); say(type='turn.failed', error=dict(message=message)); sys.exit(1)
if mode == 'ok': out.write_text(json.dumps(dict(echo=prompt)))
if mode == 'unsinn': out.write_text('kein JSON ' + prompt)
if mode == 'riesig': out.write_text(json.dumps('x' * 5000000))
if mode == 'link': out.symlink_to(here / 'seen')
if mode in ('fehler', 'kontingent'):
    message = 'You\\u2019ve hit your usage limit. Try again later.' if mode == 'kontingent' else 'unexpected status 500: ' + prompt
    say(type='error', message=message); say(type='turn.failed', error=dict(message=message)); sys.exit(1)
if mode in ('haengt', 'stur'):
    if mode == 'stur': signal.signal(signal.SIGTERM, signal.SIG_IGN)
    child = subprocess.Popen(['sleep', '60'])
    (here / 'pids.tmp').write_text(f'{{os.getpid()}} {{child.pid}}'); os.rename(here / 'pids.tmp', here / 'pids')
    time.sleep(60)
'''

def until(condition, seconds=10):
    end = time.monotonic() + seconds
    while not condition():
        if time.monotonic() > end: raise AssertionError('Too slow.')
        time.sleep(0.01)

def gone(pid):
    state = subprocess.run(['ps', '-o', 'stat=', '-p', str(pid)], stdout=subprocess.PIPE, text=True).stdout.strip()
    return not state or state.startswith('Z')

class Case(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(); self.addCleanup(temp.cleanup)
        self.base = pathlib.Path(temp.name); self.ai = self.base / 'ai'; self.codex = self.base / 'codex'
        self.tmp = self.base / 'tmp'; self.tmp.mkdir()
        patcher = patch.object(tempfile, 'tempdir', str(self.tmp)); patcher.start(); self.addCleanup(patcher.stop)
        self.codex.write_text(CODEX.format(python=sys.executable)); self.codex.chmod(0o700)
        for name, value in dict(PAUSE=0.01, GRACE=0.3, TIME_LIMIT=20).items(): self.set(name, value)
        umask = os.umask(0o077); self.addCleanup(os.umask, umask)
        self.log = StringIO()

    def set(self, name, value):
        patcher = patch.object(ai_worker, name, value); patcher.start(); self.addCleanup(patcher.stop)

    def worker(self, model=None):
        worker = ai_worker.Worker(self.ai, str(self.codex), model); worker.prepare()
        self.addCleanup(lambda: os.close(worker.lock) if worker.lock else None)
        return worker

    def put(self, id=A, mode='ok', kind='in', **changes):
        job = {'v': 1, 'id': id, 'prompt': f'{mode} Die {SECRET} brennt.\nÄÖÜ ß', 'schema': {'type': 'object', 'title': SECRET}, 'effort': 'low', 'at': 1, **changes}
        path = self.ai / kind / f'{id}.json'
        path.write_text(json.dumps(job)); return path

    def run_jobs(self, worker):
        """What serve() does until nothing is waiting."""
        with redirect_stdout(self.log):
            worker.cancels()
            while worker.ids('in'): worker.work(worker.ids('in')[0]); worker.cancels()

    def out(self, id=A):
        path = self.ai / 'out' / f'{id}.json'
        return json.loads(path.read_text()) if path.exists() else None

    def files(self): return sorted(str(p.relative_to(self.ai)) for p in self.ai.rglob('*') if p.parent != self.ai)
    def seen(self): return [json.loads(line) for line in (self.base / 'seen').read_text().splitlines()] if (self.base / 'seen').exists() else []

    def failed(self, id=A, reason='failed'):
        self.assertEqual(self.out(id), {'v': 1, 'id': id, 'ok': False, 'reason': reason})
        self.assertEqual(self.files(), [f'out/{id}.json']); (self.ai / 'out' / f'{id}.json').unlink()

    def tearDown(self): self.assertNotIn(SECRET, self.log.getvalue())

class JobTests(Case):
    def test_answers_a_job(self):
        worker = self.worker(); self.put(effort='medium')
        with patch.dict(os.environ, {'OPENAI_API_KEY': 'schluessel', 'CODEX_HOME': '/codex'}): self.run_jobs(worker)
        prompt = f'ok Die {SECRET} brennt.\nÄÖÜ ß'
        self.assertEqual(self.out(), {'v': 1, 'id': A, 'ok': True, 'result': {'echo': prompt}})
        self.assertEqual(self.files(), [f'out/{A}.json'])
        self.assertEqual((self.ai / 'out' / f'{A}.json').stat().st_mode & 0o777, 0o600)
        self.assertEqual({p.stat().st_mode & 0o777 for p in [self.ai, *self.ai.iterdir()] if p.is_dir()}, {0o700})
        self.assertRegex(self.log.getvalue(), f'^Bereit.\nAuftrag {A}: fertig nach \\d s\n$')
        seen, = self.seen()
        self.assertEqual((seen['prompt'], seen['schema'], seen['files']), (prompt, {'type': 'object', 'title': SECRET}, []))
        self.assertNotIn(SECRET, ' '.join(seen['args'])); self.assertFalse(pathlib.Path(seen['cwd']).exists())
        self.assertNotIn('OPENAI_API_KEY', seen['env']); self.assertEqual(seen['env']['CODEX_HOME'], '/codex')
        args = seen['args']
        self.assertEqual((args[0], args[-1], args[args.index('-s') + 1]), ('exec', '-', 'read-only'))
        for option in ['--ephemeral', '--ignore-user-config', '--ignore-rules', '--skip-git-repo-check', 'model_reasoning_effort="medium"', 'web_search="disabled"']: self.assertIn(option, args)
        for feature in ['shell_tool', 'unified_exec']: self.assertEqual(args[args.index(feature) - 1], '--disable')

    def test_one_after_the_other_oldest_first(self):
        worker = self.worker()
        for i, id in enumerate([C, A, B]): os.utime(self.put(id, prompt=f'ok {id}'), (time.time() - 60 + i,) * 2)
        self.run_jobs(worker)
        self.assertEqual([seen['prompt'] for seen in self.seen()], [f'ok {id}' for id in [C, A, B]])
        self.assertTrue(all(self.out(id)['ok'] for id in [A, B, C]))

    def test_what_goes_wrong_in_codex_is_failed(self):
        worker = self.worker()
        for mode in ['fehler', 'unsinn', 'still', 'link', 'riesig']:
            with self.subTest(mode): self.put(mode=mode); self.run_jobs(worker); self.failed()
        self.codex.unlink(); self.put(); self.run_jobs(worker); self.failed()
        self.assertIn('(FileNotFoundError)', self.log.getvalue())

    def test_a_used_up_allowance_is_told_apart(self):
        worker = self.worker(); self.put(mode='kontingent'); self.run_jobs(worker); self.failed(reason='limit')

    def models(self): return [seen['args'][seen['args'].index('-m') + 1] if '-m' in seen['args'] else None for seen in self.seen()]

    def test_a_model_that_is_gone_is_replaced_by_the_default_once(self):
        worker = self.worker('modell-x'); self.put(); self.run_jobs(worker)
        self.assertTrue(self.out()['ok']); self.assertEqual(self.models(), ['modell-x']); self.assertNotIn('lehnt', self.log.getvalue())
        (self.base / 'gone').write_text('modell-x'); self.put(B); self.run_jobs(worker)
        self.assertEqual(self.out(B)['result'], {'echo': f'ok Die {SECRET} brennt.\nÄÖÜ ß'}); self.assertEqual(self.models()[1:], ['modell-x', None])
        self.assertEqual(self.log.getvalue().count(f'Auftrag {B}: Codex lehnt das Modell modell-x ab, noch einmal mit seiner Vorgabe\n'), 1)
        # The second attempt is the last one, whatever comes of it.
        for i, (mode, reason) in enumerate([('fehler', 'failed'), ('kontingent', 'limit')], 2):
            self.put(C, mode=mode); self.run_jobs(worker); self.assertEqual(self.out(C)['reason'], reason); self.assertEqual(self.models()[2 * i - 1:], ['modell-x', None])

    def test_other_errors_do_not_change_the_model(self):
        worker = self.worker('modell-x')
        for mode, reason in [('fehler', 'failed'), ('kontingent', 'limit'), ('unsinn', 'failed')]: self.put(mode=mode, prompt=f'{mode} {SECRET} not found, not supported'); self.run_jobs(worker); self.failed(reason=reason)
        self.assertEqual(self.models(), ['modell-x'] * 3)

    def test_after_the_time_limit_nothing_of_it_is_left(self):
        self.set('TIME_LIMIT', 1); worker = self.worker()
        for mode in ['haengt', 'stur']:
            with self.subTest(mode):
                self.put(mode=mode); self.run_jobs(worker); self.failed(reason='timeout')
                pids = (self.base / 'pids').read_text().split(); (self.base / 'pids').unlink()
                self.assertEqual(len(pids), 2); until(lambda: all(map(gone, pids)))
        self.assertEqual(list(self.tmp.iterdir()), [])

    def test_a_full_disk_costs_the_answer_and_not_the_worker(self):
        worker = self.worker(); self.put(); self.put(B)
        with patch.object(ai_worker.json, 'dump', side_effect=OSError(28, 'No space left on device')): self.run_jobs(worker)
        self.assertIn('Antwort nicht geschrieben (No space left on device)', self.log.getvalue())
        self.assertEqual([name for name in self.files() if not name.endswith('.tmp')], [])

    def test_switches_an_update_has_removed_are_left_out(self):
        worker = self.worker(); (self.base / 'unknown').write_text('goals agents.enabled=false')
        self.put(); self.put(B); self.run_jobs(worker)
        for seen in self.seen():
            self.assertNotIn('goals', seen['args']); self.assertNotIn('agents.enabled=false', seen['args']); self.assertIn('shell_tool', seen['args'])
        self.assertEqual(self.log.getvalue().count('kennt nicht: goals, agents.enabled=false\n'), 1)
        # If the question itself fails, all of them stay: rather no answer than tools nobody wanted.
        (self.base / 'unknown').write_text('list'); self.put(C); self.run_jobs(worker)
        self.assertIn('goals', self.seen()[-1]['args'])

class InputTests(Case):
    def test_broken_jobs_never_reach_codex(self):
        worker = self.worker(); deep = '[' * 100000
        broken = {'other id': dict(id=B), 'version': dict(v=2), 'no prompt': dict(prompt=None), 'empty': dict(prompt=''), 'long': dict(prompt=SECRET * 100000), 'half a character': dict(prompt=SECRET + '\ud800'),
                  'schema': dict(schema=SECRET), 'long schema': dict(schema={SECRET: 'x' * 40000}), 'effort': dict(effort='high'), 'list as effort': dict(effort=['low']), 'option as effort': dict(effort='low" -c x="')}
        for name, change in broken.items():
            with self.subTest(name): os.rename(self.put(**{'id': A, **change}), self.ai / 'in' / f'{A}.json'); self.run_jobs(worker); self.failed()
        for name, data in {'no JSON': f'{{{SECRET}'.encode(), 'no UTF-8': b'"\xff"', 'empty': b'', 'list': b'[1]', 'deep': deep.encode(), 'huge': b' ' * (5 << 20)}.items():
            with self.subTest(name): (self.ai / 'in' / f'{A}.json').write_bytes(data); self.run_jobs(worker); self.failed()
        self.assertEqual(self.seen(), [])

    def test_links_folders_and_pipes_are_refused(self):
        worker = self.worker(); target = self.base / 'ziel.json'; os.rename(self.put(), target); path = self.ai / 'in' / f'{A}.json'
        for make in [lambda: path.symlink_to(target), lambda: path.symlink_to(self.base / 'nirgends'), lambda: (path / 'voll').mkdir(parents=True), lambda: os.mkfifo(path)]:
            make(); self.run_jobs(worker); self.failed()
        self.assertTrue(target.exists()); self.assertEqual(self.seen(), [])

    def test_other_names_are_left_alone(self):
        worker = self.worker(); names = [f'{A}.tmp', 'kurz.json', f'{B.upper()}.json', f'{"a" * 41}.json', f'{A}.json.json', A, f'..{A}.json']
        for name in names: (self.ai / 'in' / name).write_text('x')
        self.run_jobs(worker)
        self.assertEqual(self.files(), sorted(f'in/{name}' for name in names))

    def test_a_link_in_place_of_a_folder_stops_it(self):
        self.ai.mkdir(); (self.base / 'fremd').mkdir(); (self.ai / 'out').symlink_to(self.base / 'fremd')
        with self.assertRaisesRegex(RuntimeError, 'Link'): ai_worker.Worker(self.ai, str(self.codex)).prepare()

    def test_only_one_at_a_time(self):
        self.worker()
        with self.assertRaisesRegex(RuntimeError, 'läuft schon'): ai_worker.Worker(self.ai, str(self.codex)).prepare()

class CancelTests(Case):
    def test_a_waiting_or_answered_job_goes(self):
        worker = self.worker(); self.put(); self.put(B, kind='out')
        for id in [A, B, C]: (self.ai / 'cancel' / id).touch()
        (self.ai / 'cancel' / 'fremd').touch(); self.run_jobs(worker)
        self.assertEqual((self.files(), self.seen()), (['cancel/fremd'], []))

    def test_a_running_job_ends_without_an_answer(self):
        worker = self.worker(); self.put(mode='haengt'); self.put(B)
        thread = threading.Thread(target=self.run_jobs, args=[worker]); thread.start()
        until((self.base / 'pids').exists); self.assertEqual(self.files(), [f'in/{B}.json', f'run/{A}.json'])
        (self.ai / 'cancel' / A).touch(); thread.join(10)
        until(lambda: all(map(gone, (self.base / 'pids').read_text().split())))
        self.assertEqual(self.files(), [f'out/{B}.json']); self.assertIn(f'{A}: abgebrochen', self.log.getvalue())

class HouseTests(Case):
    def test_shows_that_it_is_there_also_during_a_run(self):
        self.set('BEAT', 0); worker = self.worker(); alive = self.ai / 'alive'; self.put(mode='haengt')
        thread = threading.Thread(target=self.run_jobs, args=[worker]); thread.start(); until((self.base / 'pids').exists)
        until(alive.exists); os.utime(alive, (0, 0)); until(lambda: alive.stat().st_mtime > time.time() - 10)
        (self.ai / 'cancel' / A).touch(); thread.join(10)
        # Without Codex no job can be done, and the server must know.
        with redirect_stdout(self.log):
            self.codex.rename(self.base / 'weg'); worker.beat(); self.assertFalse(alive.exists())
            (self.base / 'weg').rename(self.codex); worker.beat(); self.assertTrue(alive.exists())
        self.assertRegex(self.log.getvalue(), 'Bereit.\n(.*\n)*Codex fehlt: .*\nBereit.\n$')

    def test_clears_away_after_fifteen_minutes(self):
        worker = self.worker(); old, young = time.time() - 16 * 60, time.time() - 14 * 60
        for kind in ai_worker.FOLDERS:
            for name, at in [(f'{A}.json', old), (f'{B}.tmp', old), (C, young)]: (self.ai / kind / name).write_text('x'); os.utime(self.ai / kind / name, (at, at))
        (self.ai / 'in' / 'link').symlink_to(self.base / 'codex'); os.utime(self.ai / 'in' / 'link', (old, old), follow_symlinks=False)
        with redirect_stdout(self.log): worker.beat()
        self.assertEqual(self.files(), sorted(f'{kind}/{C}' for kind in ai_worker.FOLDERS)); self.assertTrue(self.codex.exists())

    def test_a_job_that_waited_long_is_not_cleared_away_while_it_runs(self):
        worker = self.worker(); path = self.put(mode='haengt'); os.utime(path, (time.time() - 14 * 60,) * 2)
        thread = threading.Thread(target=self.run_jobs, args=[worker]); thread.start(); until((self.base / 'pids').exists)
        self.assertGreater((self.ai / 'run' / f'{A}.json').stat().st_mtime, time.time() - 60)
        (self.ai / 'cancel' / A).touch(); thread.join(10)

    def test_the_unit_fits_the_script(self):
        unit = (ROOT / 'deploy/homebox/theater-ai.service').read_text()
        remote = json.loads((ROOT / 'config/dokploy.json').read_text())['remotePath'].split('/', 3)[3]
        self.assertIn(f'Environment=THEATER_AI_DIR=%h/{remote}/data/ai\n', unit); self.assertIn(f'BindPaths=%h/.codex %h/{remote}/data/ai\n', unit)
        script = re.search(r'ExecStart=/usr/bin/python3 (\S+/ai_worker\.py)\n', unit)[1]; self.assertIn(f'BindReadOnlyPaths={script}\n', unit)
        for line in ['ProtectHome=tmpfs', 'ProtectSystem=strict', 'PrivateTmp=yes', 'NoNewPrivileges=yes', 'Restart=always']: self.assertIn(f'\n{line}\n', unit)
        self.assertRegex(unit, r'\nEnvironment=THEATER_AI_MODEL=[a-z0-9.-]+\n')
        self.assertNotRegex(unit, r'releases|\d+\.\d+\.\d+'); self.assertNotIn('/home/', unit)
        self.assertGreater(int(re.search(r'TimeoutStopSec=(\d+)', unit)[1]), 2 * 5)

class ProcessTests(Case):
    """The program as systemd runs it."""
    def start(self, **env):
        env = {'PATH': os.environ['PATH'], 'THEATER_AI_DIR': str(self.ai), 'THEATER_AI_CODEX': str(self.codex), 'THEATER_AI_MODEL': 'modell-x', 'TMPDIR': str(self.tmp), **env}
        process = subprocess.Popen([sys.executable, ai_worker.__file__], env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        self.addCleanup(process.stdout.close); self.addCleanup(process.wait); self.addCleanup(process.kill)
        return process

    def finish(self, process):
        output = process.communicate(timeout=10)[0]; self.log.write(output); return process.returncode, output

    def test_ends_cleanly_in_the_middle_of_a_run(self):
        process = self.start(); until((self.ai / 'alive').exists); self.put(mode='haengt'); self.put(B); until((self.base / 'pids').exists)
        process.send_signal(signal.SIGTERM); code, output = self.finish(process)
        self.assertEqual(code, 0); self.assertTrue(output.endswith('Beendet.\n'))
        until(lambda: all(map(gone, (self.base / 'pids').read_text().split())))
        self.assertFalse((self.ai / 'alive').exists()); self.assertEqual(self.out()['reason'], 'failed')
        # The next one does what is still waiting.
        process = self.start(); until(lambda: self.out(B)); process.terminate()
        self.assertEqual(self.finish(process)[0], 0); self.assertTrue(self.out(B)['ok']); self.assertIn('modell-x', self.seen()[-1]['args'])

    def test_answers_what_a_crash_left_behind(self):
        process = self.start(); until((self.ai / 'alive').exists); self.put(mode='haengt'); until((self.base / 'pids').exists)
        process.kill(); self.finish(process); self.assertEqual(self.files(), [f'run/{A}.json'])
        for pid in (self.base / 'pids').read_text().split(): os.kill(int(pid), signal.SIGKILL)  # systemd does that.
        self.put(B, kind='run'); (self.ai / 'out' / f'{B}.json').write_text('{"fertig": 1}'); (self.ai / 'run' / 'rest.tmp').touch()
        process = self.start(); until(lambda: self.out()); until(lambda: not os.listdir(self.ai / 'run')); process.terminate()
        self.assertIn(f'{A}: beim letzten Mal unterbrochen', self.finish(process)[1])
        self.assertEqual(self.out(B), {'fertig': 1}); (self.ai / 'out' / f'{B}.json').unlink(); self.failed()
        self.assertEqual(len(self.seen()), 1)

    def test_says_what_is_missing(self):
        self.assertEqual(self.finish(self.start(THEATER_AI_CODEX='')), (1, 'Einstellungen fehlen: THEATER_AI_CODEX\n'))
        code, output = self.finish(self.start(THEATER_AI_DIR=str(self.base / 'fehlt/ai')))
        self.assertEqual(code, 1); self.assertIn('fehlt/ai', output); self.assertNotIn('Traceback', output)

if __name__ == '__main__':
    unittest.main()
