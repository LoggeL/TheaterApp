part of '../read_through_screen.dart';

/// Directions, speed and who has which voice.
class _ReadingSettings extends StatefulWidget {
  const _ReadingSettings({
    required this.setup,
    required this.speaker,
    required this.roles,
    required this.speaking,
  });
  final ReadingSetup setup;
  final ScriptSpeaker speaker;
  final List<SourceRole> roles;

  /// Ids of the roles that have a line.
  final Set<String> speaking;

  @override
  State<_ReadingSettings> createState() => _ReadingSettingsState();
}

class _ReadingSettingsState extends State<_ReadingSettings> {
  ReadingSetup get _setup => widget.setup;

  @override
  void initState() {
    super.initState();
    widget.speaker.addListener(_changed);
  }

  @override
  void dispose() {
    widget.speaker.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

  String _voiceName(RoleVoice voice) {
    final name = widget.speaker.voices[voice.voice].name;
    final pitch = switch (voice.pitch) {
      < .7 => 'sehr tief',
      < 1 => 'tief',
      > 1.5 => 'sehr hell',
      > 1 => 'hell',
      _ => null,
    };
    return pitch == null ? name : '$name, $pitch';
  }

  void _pick(String roleId, _VoiceChoice choice) {
    setState(() {
      if (choice.mine) {
        _setup.mine.add(roleId);
        return;
      }
      _setup.mine.remove(roleId);
      if (choice.voice case final voice?) _setup.voices[roleId] = voice;
    });
    final voice = choice.voice;
    if (voice == null) return;
    widget.speaker.speak(
      'So klinge ich.',
      voice: widget.speaker.voices[voice.voice],
      pitch: voice.pitch,
      rate: voice.rate * _setup.speed,
      onDone: (_) {},
    );
  }

  @override
  Widget build(BuildContext context) {
    final voices = widget.speaker.voices, supported = widget.speaker.supported;
    final aloud = voices.isNotEmpty && _setup.aloud;
    final roles = [
      for (final r in widget.roles)
        if (widget.speaking.contains(r.id)) r,
    ];
    final scheme = Theme.of(context).colorScheme;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    return ReaderSheetFrame(
      title: 'Leseprobe einstellen',
      child: ListView(
        shrinkWrap: true,
        padding: ReaderSheetFrame.padding,
        children: [
          RowSheet(
            leading: false,
            children: [
              SwitchRow(
                title: 'Regieanweisungen mitlesen',
                subtitle: 'Sonst stehen sie nur über der Zeile',
                value: _setup.directions,
                first: true,
                last: voices.isEmpty,
                onChanged: (value) => setState(() => _setup.directions = value),
              ),
              if (voices.isNotEmpty)
                SwitchRow(
                  title: 'Vorlesen',
                  subtitle: 'Mit Stimmen dieses Geräts, der Text bleibt hier',
                  value: _setup.aloud,
                  last: true,
                  onChanged: (value) => setState(() => _setup.aloud = value),
                ),
            ],
          ),
          if (supported && voices.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: StageSpace.m),
              child: NoticeBar(
                'Dieses Gerät hat keine eigene deutsche Stimme.',
                detail:
                    'Stimmen aus dem Internet nutzt die App nicht, damit zum '
                    'Vorlesen kein Text an fremde Server geht. „Von selbst '
                    'weiter“ läuft stumm.',
                icon: Icons.volume_off_outlined,
                tone: NoticeTone.neutral,
              ),
            ),
          const SectionHead('Tempo'),
          OneLineSegmentedButton<double>(
            segments: const [
              ButtonSegment(value: .8, label: Text('Langsam')),
              ButtonSegment(value: 1, label: Text('Normal')),
              ButtonSegment(value: 1.25, label: Text('Schnell')),
            ],
            selected: {_setup.speed},
            showSelectedIcon: false,
            onSelectionChanged: (value) =>
                setState(() => _setup.speed = value.single),
          ),
          if (roles.isNotEmpty) ...[
            SectionHead(aloud ? 'Stimmen' : 'Selbst lesen'),
            RowSheet(
              leading: false,
              children: [
                if (aloud) _row(null, 'Regieanweisungen', voices),
                for (final role in roles) _row(role.id, role.name, voices),
              ],
            ),
            const SizedBox(height: StageSpace.s),
            Text(
              'An Zeilen, die ihr selbst lest, wartet die Leseprobe auf euch.',
              style: quiet,
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(String? roleId, String name, List<SpeakerVoice> voices) {
    final id = roleId ?? ReadingSetup.narrator;
    final mine = roleId != null && _setup.mine.contains(id);
    if (!_setup.aloud || voices.isEmpty) {
      return CheckboxListTile(
        value: mine,
        title: Text(name),
        onChanged: (value) => _pick(id, _VoiceChoice(mine: value ?? false)),
      );
    }
    final now = _setup.voiceOf(id, widget.roles, voices.length);
    return PopupMenuButton<_VoiceChoice>(
      tooltip: 'Stimme für $name',
      onSelected: (choice) => _pick(id, choice),
      itemBuilder: (_) => [
        if (roleId != null)
          const PopupMenuItem(
            value: _VoiceChoice(mine: true),
            child: Text('Lese ich selbst'),
          ),
        for (final (i, voice) in voices.indexed)
          for (final (pitch, how) in const [
            (1.0, ''),
            (.75, ', tief'),
            (1.3, ', hell'),
          ])
            PopupMenuItem(
              value: _VoiceChoice(voice: RoleVoice(i, pitch: pitch)),
              child: Text('${voice.name}$how'),
            ),
      ],
      child: SheetRow(
        title: name,
        subtitle: mine ? 'Lese ich selbst' : _voiceName(now),
        trailing: const Icon(Icons.arrow_drop_down_rounded),
      ),
    );
  }
}

class _VoiceChoice {
  const _VoiceChoice({this.voice, this.mine = false});
  final RoleVoice? voice;
  final bool mine;
}
