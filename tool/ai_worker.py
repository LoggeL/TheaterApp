#!/usr/bin/env python3
"""Run the app's AI jobs with the Codex CLI on HomeBox, one after the other (deploy/homebox/theater-ai.service).

The server runs in a container without Codex and without the login. It puts a job, prompt and schema, into a
folder that both see, and finds the answer there. This program knows nothing of plays: what is asked and what the
answer means is the server's business. The text of a job never reaches the log or an error message.

  in/<id>.json      job, written by the server       out/<id>.json   answer, read and deleted by the server
  run/<id>.json     the job while it runs            cancel/<id>     the server no longer wants the answer
  alive             touched every ten seconds while jobs can be done

Everything is written under another name and then renamed. Standard library only.
"""
import fcntl, json, os, pathlib, re, shutil, signal, stat, subprocess, sys, tempfile, time

ID = re.compile(r'[a-z0-9]{16,40}')
FOLDERS = 'in', 'run', 'out', 'cancel'
EFFORTS = 'low', 'medium'
JOB_MAX, PROMPT_MAX, SCHEMA_MAX, RESULT_MAX = 4 << 20, 512 << 10, 32 << 10, 4 << 20  # Bytes.
TIME_LIMIT = 4 * 60
GRACE = 5  # Codex may be saving a renewed login when it is told to stop.
BEAT, SWEEP, FORGET = 10, 60, 15 * 60
PAUSE = 0.5
PASSED_ON = 'HOME', 'PATH', 'LANG', 'CODEX_HOME'  # No keys: with one of its own, Codex would bill it instead of using the login.
# A job is one question and one answer. Whatever else Codex can do is off.
FEATURES = ('shell_tool', 'unified_exec', 'code_mode_host', 'multi_agent', 'apps', 'plugins', 'remote_plugin', 'hooks', 'view_image', 'image_generation', 'browser_use',
            'computer_use', 'goals', 'sleep_tool', 'tool_suggest', 'skill_mcp_dependency_install', 'daemon_auto_start', 'daemon_updates')
SETTINGS = ('web_search="disabled"', 'approval_policy="never"', 'agents.enabled=false', 'skills.include_instructions=false', 'include_permissions_instructions=false',
            'include_environment_context=false', 'analytics.enabled=false')
SWITCHES = [('--disable', name) for name in FEATURES] + [('-c', setting) for setting in SETTINGS]
LIMIT = re.compile(r'usage limit|quota exceeded|out of credits|credit limit|spend (cap|limit)', re.I)
NO_SUCH_MODEL = re.compile(r'not supported|does not exist|not found|no longer available|newer version of codex', re.I)

class Refused(Exception):
    """A job that is not what it should be. Says what is wrong, never what it contains."""

def log(text):
    print(text, flush=True)

def flat(pairs):
    return [word for pair in pairs for word in pair]

def remove(path):
    if path.is_dir() and not path.is_symlink():
        shutil.rmtree(path, ignore_errors=True)
    else:
        path.unlink(missing_ok=True)

def read(path, most):
    """A regular file of at most this size. A link is not followed, a pipe does not block."""
    handle = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    try:
        info = os.fstat(handle)
        if not stat.S_ISREG(info.st_mode) or info.st_size > most:
            raise Refused('keine Datei oder zu groß')
        return os.read(handle, most)
    finally:
        os.close(handle)

def signal_group(process, number):
    try:
        os.killpg(process.pid, number)
    except (ProcessLookupError, PermissionError):  # Nobody left. macOS says it the second way.
        pass

def end(process):
    """Codex and everything it started."""
    if process.poll() is None:
        signal_group(process, signal.SIGTERM)
        try:
            process.wait(GRACE)
        except subprocess.TimeoutExpired:
            pass
    signal_group(process, signal.SIGKILL)
    process.wait()

def complaints(events):
    """What Codex gave up over: only its own error events, not what the model wrote. For comparing, never for the log."""
    events.seek(max(0, events.seek(0, os.SEEK_END) - (256 << 10)))
    found = []
    for line in events.read().splitlines():
        try:
            event = json.loads(line)
            if event['type'] in ('error', 'turn.failed'):
                found.append(str(event.get('message') or event['error']['message']))
        except (ValueError, KeyError, TypeError, AttributeError):
            pass
    return found

class Worker:
    def __init__(self, folder, codex, model=None):
        self.folder, self.codex, self.model = pathlib.Path(folder), codex, model
        self.stopping, self.ready, self.unknown = False, None, []
        self.beaten = self.swept = float('-inf')

    def path(self, kind, id):
        return self.folder / kind / (id if kind == 'cancel' else f'{id}.json')

    def ids(self, kind):
        """The jobs in a folder, oldest first. Other names, such as unfinished files, are none of them."""
        found = []
        for entry in os.scandir(self.folder / kind):
            id = entry.name if kind == 'cancel' else entry.name[:-5]
            if ID.fullmatch(id) and self.path(kind, id).name == entry.name:
                try:
                    found.append((entry.stat(follow_symlinks=False).st_mtime_ns, id))
                except FileNotFoundError:
                    pass
        return [id for _, id in sorted(found)]

    def prepare(self):
        self.folder.mkdir(mode=0o700, exist_ok=True)
        for path in [self.folder / name for name in FOLDERS]:
            path.mkdir(mode=0o700, exist_ok=True)
            if path.is_symlink():
                raise RuntimeError(f'Ist ein Link statt eines Ordners: {path}')
        # A second worker would take the first one's job for a leftover. The lock ends with the process.
        self.lock = os.open(self.folder, os.O_RDONLY)
        try:
            fcntl.flock(self.lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise RuntimeError('Für diesen Ordner läuft schon ein Dienst.') from None

    def leftovers(self):
        """What a crash or a power cut left in run/. Nobody works on it any more, and the server is waiting."""
        for id in self.ids('run'):
            if not os.path.lexists(self.path('out', id)):
                self.answer(id, {'ok': False, 'reason': 'failed'})
                log(f'Auftrag {id}: beim letzten Mal unterbrochen')
        for path in (self.folder / 'run').iterdir():
            remove(path)

    def answer(self, id, answer):
        final = self.path('out', id)
        temp = final.with_name(f'{id}.tmp')
        try:
            remove(temp)
            with open(temp, 'x') as f:
                json.dump({'v': 1, 'id': id, **answer}, f, ensure_ascii=False)
            os.rename(temp, final)
        except OSError as error:  # A full disk. The server gives up on the job by itself.
            log(f'Auftrag {id}: Antwort nicht geschrieben ({error.strerror})')

    def beat(self):
        """Often, also during a run: every few seconds the sign of life, every minute the clearing away."""
        now = time.monotonic()
        if now - self.beaten >= BEAT:
            self.beaten, ready, alive = now, os.access(self.codex, os.X_OK), self.folder / 'alive'
            if ready != self.ready:
                log('Bereit.' if ready else f'Codex fehlt: {self.codex}')
            self.ready = ready
            if ready:
                handle = os.open(alive, os.O_WRONLY | os.O_CREAT | os.O_NOFOLLOW, 0o600)
                os.utime(handle)
                os.close(handle)
            else:
                remove(alive)
        if now - self.swept >= SWEEP:
            self.swept = now
            for path in [path for name in FOLDERS for path in (self.folder / name).iterdir()]:
                try:
                    if time.time() - path.lstat().st_mtime > FORGET:
                        remove(path)
                except FileNotFoundError:  # The server clears away as well.
                    pass

    def cancels(self):
        """Everything of a cancelled job goes, the mark last."""
        for id in self.ids('cancel'):
            for kind in FOLDERS:
                remove(self.path(kind, id))

    def load(self, id):
        try:
            job = json.loads(read(self.path('run', id), JOB_MAX))
        except (ValueError, RecursionError):
            raise Refused('nicht lesbar') from None
        if not isinstance(job, dict) or job.get('v') != 1 or job.get('id') != id:
            raise Refused('Fassung oder Kennung stimmt nicht')
        prompt, schema = job.get('prompt'), job.get('schema')
        if not isinstance(prompt, str) or not isinstance(schema, dict) or job.get('effort') not in EFFORTS:
            raise Refused('Angaben fehlen oder sind falsch')
        try:
            prompt, schema = prompt.encode(), json.dumps(schema).encode()
        except ValueError:  # Half a character.
            raise Refused('kein gültiger Text') from None
        if not 0 < len(prompt) <= PROMPT_MAX or len(schema) > SCHEMA_MAX:
            raise Refused('leer oder zu groß')
        return prompt, schema, job['effort']

    def switches(self, env):
        """SWITCHES without those that this version of Codex does not know: one unknown name ends every run, and Codex gets updated."""
        def known(pairs):
            return not subprocess.run([self.codex, 'features', 'list', *flat(pairs)], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=env, timeout=10).returncode
        unknown = [] if known(SWITCHES) or not known([]) else [pair for pair in SWITCHES if not known([pair])]
        if unknown != self.unknown:
            log('Diese Codex-Fassung kennt nicht: ' + (', '.join(name for _, name in unknown) or 'nichts, alle Schalter gelten wieder'))
        self.unknown = unknown
        return flat(pair for pair in SWITCHES if pair not in unknown)

    def watch(self, process, id, deadline):
        """Waits for Codex. Says why it was ended early, or nothing."""
        ended = None
        try:
            while process.poll() is None and not ended:
                ended = 'cancel' if os.path.lexists(self.path('cancel', id)) else 'failed' if self.stopping else 'timeout' if time.monotonic() > deadline else None
                if not ended:
                    self.beat()
                    time.sleep(PAUSE)
        finally:
            end(process)
        return ended

    def ask(self, id, prompt, schema, effort):
        """Asks Codex. Returns the answer, or None if nobody wants it any more."""
        with tempfile.TemporaryDirectory(prefix='theater-ai-') as temp, tempfile.TemporaryFile() as question:
            temp = pathlib.Path(temp)
            work, home, form, result = temp / 'leer', temp / 'home', temp / 'schema.json', temp / 'antwort.json'
            work.mkdir()
            home.mkdir()
            form.write_bytes(schema)
            question.write(prompt)
            env = {name: os.environ[name] for name in PASSED_ON if name in os.environ}
            command = [self.codex, 'exec', '-s', 'read-only', '--ephemeral', '--ignore-user-config', '--ignore-rules', '--skip-git-repo-check', '--json', '--color', 'never', '-C', str(work),
                       *self.switches({**env, 'CODEX_HOME': str(home)}), '-c', f'model_reasoning_effort="{effort}"', '--output-schema', str(form), '-o', str(result)]
            deadline = time.monotonic() + TIME_LIMIT
            for model in [self.model, None] if self.model else [None]:
                question.seek(0)
                with tempfile.TemporaryFile() as events:
                    process = subprocess.Popen([*command, *(['-m', model] if model else []), '-'], stdin=question, stdout=events, stderr=subprocess.DEVNULL, cwd=work, env=env, start_new_session=True)
                    ended = self.watch(process, id, deadline)
                    if ended == 'cancel':
                        return None
                    if ended:
                        return {'ok': False, 'reason': ended}
                    if not process.returncode:
                        return {'ok': True, 'result': json.loads(read(result, RESULT_MAX))}
                    errors = complaints(events)
                if any(map(LIMIT.search, errors)):
                    return {'ok': False, 'reason': 'limit'}
                if not model or not any(model in error and NO_SUCH_MODEL.search(error) for error in errors):
                    break
                log(f'Auftrag {id}: Codex lehnt das Modell {model} ab, noch einmal mit seiner Vorgabe')
            return {'ok': False, 'reason': 'failed'}

    def work(self, id):
        run, start = self.path('run', id), time.monotonic()
        try:
            os.rename(self.path('in', id), run)
            os.utime(run, follow_symlinks=False)  # Its fifteen minutes begin again, or it might be cleared away during the run.
        except FileNotFoundError:  # Taken back.
            return
        why = ''
        try:
            answer = self.ask(id, *self.load(id))
        except Refused as error:
            answer, why = {'ok': False, 'reason': 'failed'}, f' ({error})'
        except (OSError, ValueError, RecursionError, subprocess.SubprocessError) as error:
            answer, why = {'ok': False, 'reason': 'failed'}, f' ({type(error).__name__})'  # Its message might quote the answer.
        if answer:
            self.answer(id, answer)
        remove(run)
        log(f"Auftrag {id}: {'abgebrochen' if not answer else 'fertig' if answer['ok'] else answer['reason']}{why} nach {time.monotonic() - start:.0f} s")

    def serve(self):
        self.prepare()
        self.leftovers()
        while not self.stopping:
            self.beat()
            self.cancels()
            waiting = self.ids('in')
            if waiting:
                self.work(waiting[0])
            else:
                time.sleep(PAUSE)
        remove(self.folder / 'alive')  # The server need not wait for it to grow old.
        log('Beendet.')

    def stop(self, *_):
        self.stopping = True

def main():
    os.umask(0o077)
    try:
        missing = [name for name in ('THEATER_AI_DIR', 'THEATER_AI_CODEX') if not os.environ.get(name)]
        if missing:
            raise RuntimeError('Einstellungen fehlen: ' + ', '.join(missing))
        worker = Worker(os.environ['THEATER_AI_DIR'], os.environ['THEATER_AI_CODEX'], os.environ.get('THEATER_AI_MODEL'))
        for number in (signal.SIGTERM, signal.SIGINT):
            signal.signal(number, worker.stop)
        worker.serve()
        return 0
    except (OSError, RuntimeError) as error:  # systemd starts it again.
        print(error, file=sys.stderr, flush=True)
        return 1

if __name__ == '__main__':
    sys.exit(main())
