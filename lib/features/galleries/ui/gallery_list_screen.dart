import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/breakpoints.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../me/ui/widgets/page_list.dart';
import 'gallery_editor_screen.dart';
import 'gallery_screen.dart';
import 'widgets/gallery_picture.dart';

class GalleryListScreen extends StatefulWidget {
  const GalleryListScreen({super.key, required this.controller});
  final AppController controller;
  @override
  State<GalleryListScreen> createState() => _GalleryListScreenState();
}

class _GalleryListScreenState extends State<GalleryListScreen> {
  // Null in the demo: galleries live on the theatre's server only.
  Future<JsonMap>? _data;
  late final _covers = PictureQueue(widget.controller);

  bool get _admin =>
      widget.controller.user?.isAdmin == true && !widget.controller.isDemo;

  @override
  void initState() {
    super.initState();
    if (!widget.controller.isDemo) _data = _fetch();
  }

  Future<JsonMap> _fetch() => widget.controller.remote('/galleries');

  Future<void> _refresh() async {
    if (!widget.controller.hasAccess || widget.controller.isDemo) return;
    final result = await _fetch();
    if (mounted && widget.controller.hasAccess) {
      setState(() {
        _data = Future.value(result);
      });
    }
  }

  /// Pull to refresh keeps the albums visible and reports a failure.
  Future<void> _pullToRefresh() async {
    try {
      await _refresh();
    } catch (e) {
      if (mounted) showProblem(context, e);
    }
  }

  /// Refreshes quietly after returning from an album or the editor.
  Future<void> _quietRefresh() async {
    try {
      await _refresh();
    } catch (_) {}
  }

  Future<void> _edit([JsonMap? gallery]) async {
    final changed = await openPage<bool>(
      context,
      GalleryEditor(controller: widget.controller, gallery: gallery),
    );
    if (changed == true && mounted) await _quietRefresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Galerien')),
    floatingActionButton: _admin
        ? FloatingActionButton.extended(
            onPressed: () => _edit(),
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: const Text('Album anlegen'),
          )
        : null,
    body: _data == null
        ? const Center(
            child: SingleChildScrollView(
              child: EmptyState(
                icon: Icons.photo_library_outlined,
                title: 'Galerien nur mit Theaterkonto',
                message:
                    'Die Fotoalben liegen auf dem Server deines Theaters. In der Demo gibt es keine Bilder.',
              ),
            ),
          )
        : FutureBuilder<JsonMap>(
            future: _data,
            builder: (context, state) {
              final galleries = state.hasData
                  ? jsonList(state.data!['galleries']).map(jsonMap).toList()
                  : const <JsonMap>[];
              return PageSlivers(
                maxWidth: Breakpoints.wideWidth,
                onRefresh: state.hasData ? _pullToRefresh : null,
                slivers: (margin) => [
                  if (galleries.isEmpty)
                    SliverPadding(
                      padding: margin,
                      sliver: SliverToBoxAdapter(child: _placeholder(state)),
                    )
                  else
                    SliverPadding(
                      padding: margin,
                      sliver: _albums(context, galleries),
                    ),
                  // Room for the button that adds an album.
                  if (_admin)
                    const SliverToBoxAdapter(child: SizedBox(height: 72)),
                ],
              );
            },
          ),
  );

  Widget _placeholder(AsyncSnapshot<JsonMap> state) => state.hasData
      ? EmptyState(
          icon: Icons.photo_library_outlined,
          title: 'Noch keine Alben',
          message: _admin
              ? 'Lege ein Album an, um Bilder mit dem Ensemble zu teilen.'
              : 'Hier erscheinen die freigegebenen Alben.',
        )
      : state.hasError
      ? LoadError(
          title: 'Alben nicht geladen',
          message: userMessage(state.error!),
          onRetry: () => setState(() {
            _data = _fetch();
          }),
        )
      : const LoadingRows();

  /// Rows of albums, so that every album is as tall as its texts need and
  /// only those in view load their cover.
  Widget _albums(BuildContext context, List<JsonMap> galleries) =>
      SliverLayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.crossAxisExtent;
          final columns = StageText.isLarge(context)
              ? (width / 380).floor().clamp(1, 3)
              : (width / 230).floor().clamp(2, 4);
          final tile = (width - StageSpace.m * (columns - 1)) / columns;
          return SliverList.builder(
            itemCount: (galleries.length / columns).ceil(),
            itemBuilder: (context, row) => Padding(
              padding: const EdgeInsets.only(bottom: StageSpace.m),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: StageSpace.m,
                children: [
                  for (final gallery
                      in galleries.skip(row * columns).take(columns))
                    SizedBox(width: tile, child: _album(gallery, tile)),
                ],
              ),
            ),
          );
        },
      );

  Widget _album(JsonMap gallery, double width) => _Album(
    controller: widget.controller,
    covers: _covers,
    gallery: gallery,
    width: width,
    onTap: () async {
      await openPage(
        context,
        GalleryScreen(controller: widget.controller, gallery: gallery),
      );
      if (mounted) await _quietRefresh();
    },
  );
}

/// An album like a mounted print: the cover on a sheet with its name below.
class _Album extends StatelessWidget {
  const _Album({
    required this.controller,
    required this.covers,
    required this.gallery,
    required this.width,
    required this.onTap,
  });
  final AppController controller;
  final PictureQueue covers;
  final JsonMap gallery;
  final double width;
  final VoidCallback onTap;

  static final _yearPattern = RegExp(r'\b(19|20)\d{2}\b');

  /// The year of the play, unless the title names one.
  String? get _year {
    if (_yearPattern.hasMatch(textValue(gallery['title']))) return null;
    for (final production in controller.productions) {
      if (production.id == gallery['productionId']) {
        return production.seasonDate?.year.toString();
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // The server names the full-screen version of the cover.
    final cover = textValue(gallery['coverPath']).split('?').first;
    return Material(
      color: theme.cardTheme.color ?? scheme.surface,
      borderRadius: StageRadius.sheetAll,
      child: InkWell(
        borderRadius: StageRadius.sheetAll,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(StageSpace.s),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 4 / 3,
                child: cover.isEmpty
                    ? ColoredBox(
                        color: scheme.surfaceContainerHighest,
                        child: const Icon(
                          Icons.photo_library_outlined,
                          size: 40,
                        ),
                      )
                    : GalleryPicture(
                        controller: controller,
                        queue: covers,
                        path: cover,
                        decodeWidth:
                            (width * MediaQuery.devicePixelRatioOf(context))
                                .round()
                                .clamp(180, 640),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  StageSpace.xs,
                  StageSpace.s,
                  StageSpace.xs,
                  StageSpace.xs,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      textValue(gallery['title']),
                      style: StageText.rowStrong.copyWith(
                        color: scheme.onSurface,
                      ),
                    ),
                    Text(
                      [
                        ?_year,
                        Fmt.count(
                          intValue(gallery['count']),
                          'Aufnahme',
                          'Aufnahmen',
                        ),
                      ].join(' · '),
                      style: StageText.note.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (gallery['published'] == false)
                      const Padding(
                        padding: EdgeInsets.only(top: StageSpace.xs),
                        child: StatePill(
                          'Nicht freigegeben',
                          color: StageTheme.violet,
                          icon: Icons.visibility_off_outlined,
                        ),
                      ),
                    if (gallery['sourceError'] != null)
                      Text(
                        'Fotoquelle zurzeit nicht erreichbar',
                        style: StageText.note.copyWith(color: scheme.error),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
